locals {
  # Node IP as reported by qemu-guest-agent. Only consider the interface whose MAC
  # matches the VM's NIC: Talos also puts 169.254.x on lo (KubePrism/host DNS) and
  # the control-plane VIP on eth0, and neither is a usable per-node address.
  node_ips = {
    for k, vm in proxmox_virtual_environment_vm.talos :
    k => [
      for ip in flatten([
        for i, mac in vm.mac_addresses : vm.ipv4_addresses[i]
        if upper(mac) == upper(vm.network_device[0].mac_address)
      ]) : ip
      if !startswith(ip, "127.") && !startswith(ip, "169.254.") && ip != var.controlplane_vip
    ][0]
  }

  cp_ips     = [for k, v in local.nodes : local.node_ips[k] if v.role == "controlplane"]
  worker_ips = [for k, v in local.nodes : local.node_ips[k] if v.role == "worker"]

  cluster_endpoint = "https://${var.controlplane_vip}:6443"

  # Floating VIP shared by the control planes; node IPs themselves stay on DHCP.
  controlplane_vip_patch = yamlencode({
    machine = {
      certSANs = [var.controlplane_vip]
      network = {
        interfaces = [{
          deviceSelector = { physical = true }
          dhcp           = true
          vip            = { ip = var.controlplane_vip }
        }]
      }
    }
  })

  # Talos v1.14.7 multi-document patches to remove Flannel and disable kube-proxy
  cilium_controlplane_patches = [
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeFlannelCNIConfig"
      "$patch"   = "delete"
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeProxyConfig"
      enabled    = false
    })
  ]

  # Pod and service CIDRs to match kube-olympians (Cilium ipv4NativeRoutingCIDR, Traefik and
  # Pocket ID trusted proxies) instead of the Talos defaults (10.244.0.0/16, 10.96.0.0/12).
  # Applied to both machine types: workers render the same document. These can't change on a
  # running cluster (node podCIDRs and service IPs such as CoreDNS's are fixed), so changing
  # them means a rebuild.
  cluster_network_patch = yamlencode({
    apiVersion     = "v1alpha1"
    kind           = "KubeNetworkConfig"
    podSubnets     = var.pod_subnets
    serviceSubnets = var.service_subnets
  })

  # Workers only: let unprivileged processes create user namespaces. Talos sets the limit to 0
  # (hardening), but gVisor's runsc needs them to build its sandbox, so kagent's agents (Agent
  # Substrate, gitops components/kagent) fail with "no space left on device" without it.
  # 11255 is the value Talos's user-namespace docs use. Applies live, no reboot.
  worker_userns_patch = yamlencode({
    machine = {
      sysctls = {
        "user.max_user_namespaces" = "11255"
      }
    }
  })
}

resource "talos_machine_secrets" "this" {
  talos_version = var.talos_version

  # Never regenerate cluster PKI just because talos_version was bumped for an upgrade.
  lifecycle {
    ignore_changes = [talos_version]
  }
}

data "talos_machine_configuration" "controlplane" {
  cluster_name       = var.cluster_name
  machine_type       = "controlplane"
  cluster_endpoint   = local.cluster_endpoint
  talos_version      = var.talos_version
  kubernetes_version = var.kubernetes_version
  machine_secrets    = talos_machine_secrets.this.machine_secrets
  config_patches     = concat(local.cilium_controlplane_patches, [local.machine_install_patch, local.controlplane_vip_patch, local.cluster_network_patch])
}

data "talos_machine_configuration" "worker" {
  cluster_name       = var.cluster_name
  machine_type       = "worker"
  cluster_endpoint   = local.cluster_endpoint
  talos_version      = var.talos_version
  kubernetes_version = var.kubernetes_version
  machine_secrets    = talos_machine_secrets.this.machine_secrets
  config_patches     = [local.machine_install_patch, local.cluster_network_patch, local.worker_userns_patch]
}

resource "talos_machine_configuration_apply" "nodes" {
  for_each                    = local.nodes
  client_configuration        = talos_machine_secrets.this.client_configuration
  machine_configuration_input = each.value.role == "controlplane" ? data.talos_machine_configuration.controlplane.machine_configuration : data.talos_machine_configuration.worker.machine_configuration
  node                        = local.node_ips[each.key]
}

resource "talos_machine_bootstrap" "this" {
  depends_on           = [talos_machine_configuration_apply.nodes]
  client_configuration = talos_machine_secrets.this.client_configuration
  node                 = local.cp_ips[0]
}

resource "talos_cluster_kubeconfig" "this" {
  depends_on           = [talos_machine_bootstrap.this]
  client_configuration = talos_machine_secrets.this.client_configuration
  node                 = local.cp_ips[0]
}

data "talos_client_configuration" "this" {
  cluster_name         = var.cluster_name
  client_configuration = talos_machine_secrets.this.client_configuration
  endpoints            = local.cp_ips
  nodes                = values(local.node_ips)
}

