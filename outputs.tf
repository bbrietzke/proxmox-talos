output "talosconfig" {
  value     = data.talos_client_configuration.this.talos_config
  sensitive = true
}

output "kubeconfig" {
  value     = talos_cluster_kubeconfig.this.kubeconfig_raw
  sensitive = true
}

output "node_ips" {
  description = "Node IPs keyed by Proxmox VM name."
  value       = { for k, ip in local.node_ips : local.vm_names[k] => ip }
}


output "node_hosts" {
  description = "Proxmox host each Talos node was placed on."
  value       = { for k, h in local.node_hosts : local.vm_names[k] => h }
}

output "controlplane_ips" {
  value = local.cp_ips
}

output "worker_ips" {
  value = local.worker_ips
}

output "schematic_id" {
  value = local.schematic_id
}

output "talos_version" {
  value = var.talos_version
}

output "installer_image" {
  value = local.installer_image
}

output "cluster_endpoint" {
  description = "Kubernetes API endpoint (control-plane VIP)."
  value       = local.cluster_endpoint
}

output "cluster_name" {
  value = var.cluster_name
}
