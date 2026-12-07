# The VM template every node is cloned from, built from the same Image Factory schematic and
# Talos version as the installer image (image.tf). Changing talos_extensions, the schematic or
# talos_version downloads a new disk image and rebuilds the template, so new nodes boot with the
# right extensions instead of whatever the template happened to be made from.
#
# Existing nodes ignore template changes (see lifecycle in vms.tf): roll them with `make upgrade`.

locals {
  template_image_name = "talos-${var.talos_version}-${substr(local.schematic_id, 0, 8)}-${var.talos_platform}-amd64.qcow2"
  template_image_url  = "https://${var.talos_factory_host}/image/${local.schematic_id}/${var.talos_version}/${var.talos_platform}-amd64.qcow2"
}

resource "proxmox_download_file" "talos" {
  node_name    = var.template_node
  datastore_id = var.template_image_datastore
  content_type = "import"
  url          = local.template_image_url
  file_name    = local.template_image_name
}

resource "proxmox_virtual_environment_vm" "template" {
  name      = "talos-template-${var.talos_version}-${substr(local.schematic_id, 0, 8)}"
  node_name = var.template_node
  vm_id     = var.template_id
  template  = true
  started   = false
  tags      = ["talos", "template", var.cluster_name]

  description = "Talos ${var.talos_version}, schematic ${local.schematic_id}. Managed by proxmox-talos Terraform."

  agent {
    enabled = true
    trim    = true
  }

  cpu {
    cores = 2
    type  = "host"
  }

  memory {
    dedicated = 4096
  }

  scsi_hardware = "virtio-scsi-single"

  # On shared storage, so full clones land on any host.
  disk {
    datastore_id = var.vm_datastore
    interface    = "scsi0"
    import_from  = proxmox_download_file.talos.id
    size         = var.template_disk_size
    discard      = "on"
    ssd          = true
    iothread     = true
  }

  boot_order = ["scsi0"]

  network_device {
    bridge = var.network_bridge
    model  = "virtio"
  }

  serial_device {}

  vga {
    type = "serial0"
  }

  operating_system {
    type = "l26"
  }

  # nocloud platform: an empty cloud-init drive with DHCP, as on the hand-built template.
  initialization {
    datastore_id = var.vm_datastore
    ip_config {
      ipv4 {
        address = "dhcp"
      }
    }
  }

  lifecycle {
    # import_from only applies at creation, so rebuild the template when the image changes.
    replace_triggered_by = [proxmox_download_file.talos]
  }
}
