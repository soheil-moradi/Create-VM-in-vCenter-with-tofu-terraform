# =============================================================================
# variables.tf — OpenTofu / Terraform vSphere VM Deployment
# =============================================================================

# -----------------------------------------------------------------------------
# Secrets — always set via secrets.auto.tfvars or TF_VAR_* env vars
# -----------------------------------------------------------------------------
variable "vsphere_user" {
  description = "vSphere username. Set in secrets.auto.tfvars or TF_VAR_vsphere_user."
  type        = string
  sensitive   = true
  nullable    = false
}

variable "vsphere_password" {
  description = "vSphere password. Set in secrets.auto.tfvars or TF_VAR_vsphere_password."
  type        = string
  sensitive   = true
  nullable    = false
}

variable "vsphere_server" {
  description = "vCenter hostname or IP. Set in secrets.auto.tfvars or TF_VAR_vsphere_server."
  type        = string
  nullable    = false
}

variable "vsphere_allow_unverified_ssl" {
  description = "Skip SSL certificate verification. Keep false in production; use true only in temporary labs with self-signed certs."
  type        = bool
  default     = false
}

# -----------------------------------------------------------------------------
# Global infrastructure defaults
# Individual VMs can override these values.
# -----------------------------------------------------------------------------
variable "vsphere_datacenter" {
  description = "Default vSphere datacenter name."
  type        = string
  nullable    = false
}

variable "vsphere_cluster" {
  description = "Default vSphere compute cluster name."
  type        = string
  nullable    = false
}

variable "vsphere_datastore" {
  description = "Default vSphere datastore name."
  type        = string
  nullable    = false
}

variable "vsphere_network" {
  description = "Default vSphere port group / network name."
  type        = string
  nullable    = false
}

variable "vsphere_template" {
  description = "Default VM template name used for cloning."
  type        = string
  nullable    = false
}

variable "vsphere_vm_folder" {
  description = "Default vSphere folder path for created VMs. Example: 'vm/Production/Linux'. Use null for root."
  type        = string
  default     = null
}

variable "vsphere_default_host" {
  description = "Default ESXi host for VM placement. Leave null to let DRS/vSphere choose automatically."
  type        = string
  default     = null

  validation {
    condition     = var.vsphere_default_host == null || length(trimspace(var.vsphere_default_host)) > 0
    error_message = "vsphere_default_host must be null or a non-empty string — use null, not an empty string, to disable host pinning."
  }
}

# -----------------------------------------------------------------------------
# Global timeout settings
# -----------------------------------------------------------------------------
variable "clone_timeout" {
  description = "Clone operation timeout in minutes."
  type        = number
  default     = 30
}

variable "customization_timeout" {
  description = "Guest OS customization timeout in minutes."
  type        = number
  default     = 20
}

variable "wait_for_guest_net_timeout" {
  description = "Minutes to wait for guest networking after boot. Set to 0 to skip waiting."
  type        = number
  default     = 5
}

# -----------------------------------------------------------------------------
# Virtual machine definitions
# -----------------------------------------------------------------------------
variable "virtual_machines" {
  description = <<-EOT
    Map of virtual machines to create.
    - RAM is in MB (e.g. 4096 = 4 GB).
    - Netmask is a CIDR prefix length (e.g. 24).
    - Disk sizes are in GB.
    - Per-VM infra fields (vsphere_datacenter, vsphere_cluster, etc.) override the global defaults.
  EOT

  type = map(object({

    # ── Per-VM infra overrides (all optional — fall back to global vars) ──
    vsphere_datacenter = optional(string)
    vsphere_cluster    = optional(string)
    target_host        = optional(string) # Pin to a specific ESXi host; null = let DRS decide
    target_datastore   = optional(string)
    network_adapter    = optional(string,"VM Network")
    template           = optional(string)
    vsphere_vm_folder  = optional(string)

    # ── Identity ─────────────────────────────────────────────────────────
    vm_name  = optional(string) # Falls back to map key if omitted
    hostname = optional(string) # Falls back to map key if omitted
    domain   = optional(string, "local")

    # ── Networking ────────────────────────────────────────────────────────
    ip_address   = string
    netmask      = optional(number, 24)
    gateway      = string
    dns_servers  = list(string)
    dns_suffixes = optional(list(string), [])

    # ── CPU ───────────────────────────────────────────────────────────────
    cpu              = optional(number, 2)
    cores_per_socket = optional(number, 1)
    cpu_hotplug      = optional(bool, true)

    # ── Memory ────────────────────────────────────────────────────────────
    ram         = optional(number, 2048)
    ram_hotplug = optional(bool, true)

    # Disk 0 (OS disk) is fully inherited from the template — not configurable here.

    # ── Disk 1 (optional data disk) ──────────────────────────────────────
    disk2_size_gb            = optional(number)  # null = no second disk
    disk2_storage_type_thin  = optional(bool, true)
    disk2_storage_type_eager = optional(bool, false)

    # ── Disk 2 (optional third disk) ─────────────────────────────────────
    disk3_size_gb            = optional(number)  # null = no third disk
    disk3_storage_type_thin  = optional(bool, true)
    disk3_storage_type_eager = optional(bool, false)
  }))

  # ── Validations ───────────────────────────────────────────────────────────
  validation {
    condition     = length(var.virtual_machines) > 0
    error_message = "At least one VM must be defined."
  }

  validation {
    condition = alltrue([
      for _, vm in var.virtual_machines : vm.cpu >= 1 && vm.cpu <= 128
    ])
    error_message = "cpu must be between 1 and 128 for each VM."
  }

  validation {
    condition = alltrue([
      for _, vm in var.virtual_machines : vm.cores_per_socket >= 1 && vm.cores_per_socket <= vm.cpu
    ])
    error_message = "cores_per_socket must be >= 1 and <= cpu for each VM."
  }

  validation {
    condition = alltrue([
      for _, vm in var.virtual_machines : vm.ram >= 512
    ])
    error_message = "ram must be at least 512 MB for each VM."
  }

  validation {
    condition = alltrue([
      for _, vm in var.virtual_machines : vm.netmask >= 1 && vm.netmask <= 32
    ])
    error_message = "netmask must be a valid CIDR prefix length (1–32) for each VM."
  }

  validation {
    condition = alltrue([
      for _, vm in var.virtual_machines :
        can(regex("^(\\d{1,3}\\.){3}\\d{1,3}$", vm.ip_address)) &&
        can(cidrhost("${vm.ip_address}/${vm.netmask}", 0))
    ])
    error_message = "ip_address must be a plain IPv4 host address (e.g. 192.168.1.10), not CIDR notation, and must form a valid combination with netmask."
  }

  validation {
    condition = alltrue([
      for _, vm in var.virtual_machines : vm.disk2_size_gb == null || vm.disk2_size_gb >= 1
    ])
    error_message = "disk2_size_gb must be null (no disk) or at least 1 GB."
  }

  validation {
    condition = alltrue([
      for _, vm in var.virtual_machines : vm.disk3_size_gb == null || vm.disk3_size_gb >= 1
    ])
    error_message = "disk3_size_gb must be null (no disk) or at least 1 GB."
  }

  validation {
    condition = alltrue([
      for _, vm in var.virtual_machines : !(vm.disk2_storage_type_thin && vm.disk2_storage_type_eager)
    ])
    error_message = "disk2 cannot be both thin_provisioned and eagerly_scrub — eager zeroing is only for thick disks."
  }

  validation {
    condition = alltrue([
      for _, vm in var.virtual_machines : !(vm.disk3_storage_type_thin && vm.disk3_storage_type_eager)
    ])
    error_message = "disk3 cannot be both thin_provisioned and eagerly_scrub — eager zeroing is only for thick disks."
  }
}
