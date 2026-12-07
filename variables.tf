# --- Proxmox ---------------------------------------------------------------

variable "endpoint" {
  description = "Proxmox API endpoint."
  type        = string
  default     = "https://192.168.3.11:8006"
}

variable "proxmox_api_token" {
  description = "Proxmox API token (user@realm!tokenid=secret). Set in values.tfvars or TF_VAR_proxmox_api_token."
  type        = string
  sensitive   = true
}

variable "proxmox_nodes" {
  description = "Proxmox hosts to spread Talos VMs across (round-robin, control planes first, then workers)."
  type        = list(string)
  default     = ["pve0", "pve1", "pve2"]

  validation {
    condition     = length(var.proxmox_nodes) > 0
    error_message = "proxmox_nodes must contain at least one host."
  }
}

variable "template_id" {
  description = "VM ID of the Talos template Terraform builds (template.tf) and clones nodes from."
  type        = number
  default     = 999999991
}

variable "template_node" {
  description = "Proxmox host the template lives on (and downloads its image to)."
  type        = string
  default     = "pve0"
}

variable "template_image_datastore" {
  description = "Datastore on template_node with the `import` content type, for the downloaded Talos disk image."
  type        = string
  default     = "local"
}

variable "template_disk_size" {
  description = "Template boot disk size (GB); clones inherit it, and Talos's EPHEMERAL partition fills it."
  type        = number
  default     = 64
}

variable "vm_datastore" {
  description = "Datastore for cloned VM disks. Must be shared storage to clone across hosts."
  type        = string
  default     = "pool-ssd"
}

variable "network_bridge" {
  description = "Bridge to attach VM NICs to."
  type        = string
  default     = "vmbr0"
}

variable "on_boot" {
  description = "Start the Talos VMs automatically when their Proxmox host boots."
  type        = bool
  default     = true
}

variable "controlplane_startup_delay" {
  description = "Seconds Proxmox waits after starting a control-plane VM before starting the next VM in the boot order."
  type        = number
  default     = 30
}

variable "shutdown_delay" {
  description = "Seconds Proxmox allows each VM to shut down cleanly on host shutdown before moving on."
  type        = number
  default     = 60
}

# --- Cluster ---------------------------------------------------------------

variable "cluster_name" {
  type    = string
  default = "talos-proxmox"
}

variable "controlplane_vip" {
  description = <<-EOT
    Shared virtual IP for the Kubernetes API (cluster endpoint). Talos floats it
    between control-plane nodes, so it must be an unused address on the nodes'
    L2 subnet and outside the DHCP pool.
  EOT
  type        = string
  default     = "192.168.3.49"

  validation {
    condition     = can(cidrhost("${var.controlplane_vip}/32", 0))
    error_message = "controlplane_vip must be a valid IPv4 address."
  }
}

variable "controlplane_count" {
  description = "Number of control-plane nodes (use an odd number for etcd quorum: 1, 3, 5)."
  type        = number
  default     = 1

  validation {
    condition     = var.controlplane_count >= 1 && floor(var.controlplane_count) == var.controlplane_count
    error_message = "controlplane_count must be a whole number >= 1."
  }
}

variable "controlplane_cores" {
  description = "vCPU cores per control-plane node."
  type        = number
  default     = 2
}

variable "controlplane_memory" {
  description = "Memory (MiB) per control-plane node."
  type        = number
  default     = 8192
}

variable "worker_count" {
  description = "Number of worker nodes (0 is allowed; control planes are then schedulable only if you allow it in Talos)."
  type        = number
  default     = 2

  validation {
    condition     = var.worker_count >= 0 && floor(var.worker_count) == var.worker_count
    error_message = "worker_count must be a whole number >= 0."
  }
}

variable "retired_workers" {
  description = <<-EOT
    Worker keys (worker-NN) to remove: their VMs are destroyed and the remaining workers keep
    their numbers, names and hosts. To replace workers, raise worker_count, drain the old nodes,
    then list them here.
  EOT
  type        = list(string)
  default     = []
}

variable "node_host_overrides" {
  description = "Pin nodes to Proxmox hosts by key (cp-NN / worker-NN), overriding round-robin placement."
  type        = map(string)
  default     = {}
}

variable "worker_cores" {
  description = "vCPU cores per worker node."
  type        = number
  default     = 4
}

variable "worker_memory" {
  description = "Memory (MiB) per worker node."
  type        = number
  default     = 16384
}

variable "pod_subnets" {
  description = <<-EOT
    Pod CIDR(s). kube-controller-manager gives each node a /24 of it, so a /20 fits 16 nodes
    (Terraform nodes plus Karpenter's burst nodes). Must match kube-olympians' Cilium
    ipv4NativeRoutingCIDR and the trusted-proxy ranges there.
  EOT
  type        = list(string)
  default     = ["10.254.0.0/20"]
}

variable "service_subnets" {
  description = "Service CIDR(s). CoreDNS gets the .10 address (172.16.0.10)."
  type        = list(string)
  default     = ["172.16.0.0/23"]
}

# --- Talos image / upgrades -------------------------------------------------

variable "talos_version" {
  description = "Talos version to install/upgrade to (e.g. v1.14.7)."
  type        = string
  default     = "v1.14.7"
}

variable "kubernetes_version" {
  description = <<-EOT
    Kubernetes version in the generated machine configs (e.g. 1.37.2). Null uses the Talos
    release's default. Keep it at what `make upgrade-k8s` last set, or new nodes join older.
  EOT
  type        = string
  default     = null
}

variable "talos_schematic_id" {
  description = "Image Factory schematic ID. If null, one is generated from talos_extensions."
  type        = string
  default     = null
}

variable "talos_extensions" {
  description = "Official system extensions baked into the generated schematic (ignored if talos_schematic_id is set)."
  type        = list(string)
  default     = ["siderolabs/qemu-guest-agent"]
}

variable "talos_platform" {
  description = "Image Factory platform for the installer image (nocloud matches a cloud-init template)."
  type        = string
  default     = "nocloud"
}

variable "install_disk_selector" {
  description = "CEL expression selecting the Talos install disk (template's scsi0 is /dev/sda)."
  type        = string
  default     = "disk.dev_path == \"/dev/sda\""
}

variable "talos_factory_host" {
  description = "Image Factory registry host."
  type        = string
  default     = "factory.talos.dev"
}
