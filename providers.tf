terraform {
  # State lives in RustFS (rust00, behind HAProxy at s3.faultycloud.world), not on this laptop.
  # Credentials come from the `homelab` AWS profile; the endpoint here overrides the profile's.
  backend "s3" {
    bucket  = "terraform-state"
    key     = "proxmox-talos/terraform.tfstate"
    region  = "us-east-1" # required by Terraform, ignored by RustFS
    profile = "homelab"

    endpoints = {
      s3 = "https://s3.faultycloud.world"
    }

    skip_credentials_validation = true
    skip_region_validation      = true
    skip_metadata_api_check     = true
    skip_requesting_account_id  = true
    use_path_style              = true
    use_lockfile                = true # native S3 lock object (<key>.tflock)
  }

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



