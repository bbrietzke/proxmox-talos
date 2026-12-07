locals {
  # Generated node names: cp-01..cp-NN, worker-01..worker-NN.
  # worker_count is the highest worker number ever used; retired_workers removes some of them
  # without renumbering the rest (replacing nodes: raise worker_count, drain, then retire).
  cp_names         = [for i in range(var.controlplane_count) : format("cp-%02d", i + 1)]
  all_worker_names = [for i in range(var.worker_count) : format("worker-%02d", i + 1)]
  worker_names     = [for n in local.all_worker_names : n if !contains(var.retired_workers, n)]

  nodes = merge(
    { for n in local.cp_names : n => { role = "controlplane", cores = var.controlplane_cores, memory = var.controlplane_memory } },
    { for n in local.worker_names : n => { role = "worker", cores = var.worker_cores, memory = var.worker_memory } },
  )

  # Proxmox VM names: <cluster_name>-<cp|worker>-<random hex suffix>. The map keys
  # above (cp-01, worker-01, ...) stay as stable internal identifiers so the suffix
  # never changes for an existing node.
  vm_names = {
    for k, v in local.nodes :
    k => "${var.cluster_name}-${v.role == "controlplane" ? "cp" : "worker"}-${random_id.node[k].hex}"
  }

  # Round-robin placement: control planes first (cp-01 -> proxmox_nodes[0], cp-02 ->
  # [1], ...), then workers continue from where the control planes left off, so
  # control planes land on distinct hosts and the total VM count stays balanced.
  # The order includes retired workers, so retiring one never moves (live-migrates) the
  # others; node_host_overrides pins a node to a host instead.
  node_order = concat(local.cp_names, local.all_worker_names)

  node_hosts = {
    for i, k in local.node_order :
    k => lookup(var.node_host_overrides, k, var.proxmox_nodes[i % length(var.proxmox_nodes)])
    if contains(keys(local.nodes), k)
  }
}

resource "random_id" "node" {
  for_each    = local.nodes
  byte_length = 3 # 6 hex chars
}

resource "proxmox_virtual_environment_vm" "talos" {
  for_each  = local.nodes
  name      = local.vm_names[each.key]
  node_name = local.node_hosts[each.key]

  # If a node's host assignment changes, live-migrate it instead of destroying it.
  migrate = true

  # Start with the Proxmox host. Control planes boot first (order 1) and get a head
  # start before workers (order 2); on host shutdown the order is reversed.
  on_boot = var.on_boot

  startup {
    order      = each.value.role == "controlplane" ? 1 : 2
    up_delay   = each.value.role == "controlplane" ? var.controlplane_startup_delay : 0
    down_delay = var.shutdown_delay
  }

  clone {
    vm_id        = proxmox_virtual_environment_vm.template.vm_id
    node_name    = proxmox_virtual_environment_vm.template.node_name
    datastore_id = var.vm_datastore
    full         = true
  }

  agent {
    enabled = true
    trim    = true
  }

  cpu {
    cores = each.value.cores
    type  = "host"
  }

  memory {
    dedicated = each.value.memory
  }

  network_device {
    bridge = var.network_bridge
    model  = "virtio"
  }

  lifecycle {
    # The template is rebuilt whenever the image changes; that must never replace running
    # nodes. Existing nodes move to a new image with `make upgrade`.
    ignore_changes = [clone]
  }

  # Optional: assign static IPs via cloud-init (template uses the nocloud image)
  # initialization {
  #   datastore_id = var.vm_datastore
  #   ip_config {
  #     ipv4 {
  #       address = "192.168.1.50/24"
  #       gateway = "192.168.1.1"
  #     }
  #   }
  # }
}
