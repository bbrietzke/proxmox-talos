terraform {
  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "~> 0.124.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
    talos = {
      source  = "siderolabs/talos"
      version = "~> 0.12.0"
    }
  }
}

provider "proxmox" {
  endpoint  = var.endpoint
  insecure  = true
  api_token = var.proxmox_api_token
}

provider "talos" {}



