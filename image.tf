# Talos Image Factory schematic + installer image.
#
# Either pass an existing schematic ID via talos_schematic_id, or leave it null and
# a schematic is generated from talos_extensions. The resulting installer image is
# pinned into every node's machine config (machine.install.image) and is what
# `make upgrade` rolls the nodes onto.

resource "talos_image_factory_schematic" "this" {
  count = var.talos_schematic_id == null ? 1 : 0

  schematic = yamlencode({
    customization = {
      systemExtensions = {
        officialExtensions = var.talos_extensions
      }
    }
  })
}

locals {
  schematic_id    = coalesce(var.talos_schematic_id, one(talos_image_factory_schematic.this[*].id))
  installer_image = "${var.talos_factory_host}/${var.talos_platform}-installer/${local.schematic_id}:${var.talos_version}"

  # Talos >= 1.14 moved install settings out of v1alpha1 `machine.install` into a
  # separate UnattendedInstallConfig document; setting both is rejected. This patch
  # merges into the generated document, setting the installer image and install disk.
  machine_install_patch = yamlencode({
    apiVersion = "v1alpha1"
    kind       = "UnattendedInstallConfig"
    installer = {
      image = local.installer_image
    }
    # The Terraform provider (unlike `talosctl gen config`) leaves this empty, and
    # Talos requires it.
    provisioning = {
      diskSelector = {
        match = var.install_disk_selector
      }
    }
  })
}
