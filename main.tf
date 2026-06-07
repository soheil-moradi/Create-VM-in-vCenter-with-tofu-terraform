# =============================================================================
# main.tf — OpenTofu / Terraform vSphere VM Deployment
# Supports: multi-VM, per-VM infra overrides, dual disks, hotplug, host pinning
# Security: SSL verification on by default, sensitive vars marked, lifecycle guard
# =============================================================================

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    vsphere = {
      source  = "opentofu/vsphere"
      version = "~> 2.12"
    }
  }
}

# -----------------------------------------------------------------------------
# Provider
# -----------------------------------------------------------------------------
provider "vsphere" {
  user                 = var.vsphere_user
  password             = var.vsphere_password
  vsphere_server       = var.vsphere_server
  allow_unverified_ssl = var.vsphere_allow_unverified_ssl
}

# -----------------------------------------------------------------------------
# Data sources — one per unique value (resolved via for_each)
# Datacenter
# -----------------------------------------------------------------------------
data "vsphere_datacenter" "dc" {
  for_each = toset([
    for vm in var.virtual_machines : coalesce(vm.vsphere_datacenter, var.vsphere_datacenter)
  ])
  name = each.key
}

# Compute cluster — per VM (allows placing VMs in different clusters)
data "vsphere_compute_cluster" "cluster" {
  for_each      = var.virtual_machines
  name          = coalesce(each.value.vsphere_cluster, var.vsphere_cluster)
  datacenter_id = data.vsphere_datacenter.dc[coalesce(each.value.vsphere_datacenter, var.vsphere_datacenter)].id
}

# Host — per VM (optional pinning to a specific ESXi host)
data "vsphere_host" "host" {
  for_each = {
    for k, v in var.virtual_machines : k => v
    if(v.target_host != null && v.target_host != "") || (var.vsphere_default_host != null && var.vsphere_default_host != "")
  }
  name = coalesce(
    each.value.target_host != "" ? each.value.target_host : null,
    var.vsphere_default_host != "" ? var.vsphere_default_host : null
  )
  datacenter_id = data.vsphere_datacenter.dc[coalesce(each.value.vsphere_datacenter, var.vsphere_datacenter)].id
}

# Datastore — per VM
data "vsphere_datastore" "datastore" {
  for_each      = var.virtual_machines
  name          = coalesce(each.value.target_datastore, var.vsphere_datastore)
  datacenter_id = data.vsphere_datacenter.dc[coalesce(each.value.vsphere_datacenter, var.vsphere_datacenter)].id
}

# Network — per VM
data "vsphere_network" "network" {
  for_each      = var.virtual_machines
  name          = coalesce(each.value.network_adapter, var.vsphere_network)
  datacenter_id = data.vsphere_datacenter.dc[coalesce(each.value.vsphere_datacenter, var.vsphere_datacenter)].id
}

# Template — per VM (allows different templates per VM)
data "vsphere_virtual_machine" "template" {
  for_each      = var.virtual_machines
  name          = coalesce(each.value.template, var.vsphere_template)
  datacenter_id = data.vsphere_datacenter.dc[coalesce(each.value.vsphere_datacenter, var.vsphere_datacenter)].id
}

# -----------------------------------------------------------------------------
# Virtual Machine Resources
# -----------------------------------------------------------------------------
resource "vsphere_virtual_machine" "vm" {
  for_each = var.virtual_machines

  # ── Identity & placement ──────────────────────────────────────────────────
  name             = coalesce(each.value.vm_name, each.key)
  folder           = each.value.vsphere_vm_folder != null ? each.value.vsphere_vm_folder : var.vsphere_vm_folder
  resource_pool_id = data.vsphere_compute_cluster.cluster[each.key].resource_pool_id
  datastore_id     = data.vsphere_datastore.datastore[each.key].id

  # Pin to a specific ESXi host when provided, otherwise let DRS decide
  host_system_id = contains(keys(data.vsphere_host.host), each.key) ? data.vsphere_host.host[each.key].id : null

  # ── Guest identity ────────────────────────────────────────────────────────
  guest_id  = data.vsphere_virtual_machine.template[each.key].guest_id
  scsi_type = data.vsphere_virtual_machine.template[each.key].scsi_type

  # ── CPU ───────────────────────────────────────────────────────────────────
  num_cpus             = each.value.cpu
  num_cores_per_socket = each.value.cores_per_socket
  cpu_hot_add_enabled  = each.value.cpu_hotplug

  # ── Memory ────────────────────────────────────────────────────────────────
  memory                 = each.value.ram
  memory_hot_add_enabled = each.value.ram_hotplug

  # ── Timeouts ──────────────────────────────────────────────────────────────
  wait_for_guest_net_timeout = var.wait_for_guest_net_timeout

  # ── Network interface ─────────────────────────────────────────────────────
  network_interface {
    network_id   = data.vsphere_network.network[each.key].id
    adapter_type = try(
      data.vsphere_virtual_machine.template[each.key].network_interface_types[0],
      "vmxnet3"
    )
  }

  # ── Disk 0 (OS disk — always inherited from template, never modified) ─────
  disk {
    label            = "disk0"
    unit_number      = 0
    size             = data.vsphere_virtual_machine.template[each.key].disks[0].size
    eagerly_scrub    = data.vsphere_virtual_machine.template[each.key].disks[0].eagerly_scrub
    thin_provisioned = data.vsphere_virtual_machine.template[each.key].disks[0].thin_provisioned
    keep_on_remove   = true  # Never delete the OS disk on destroy
  }

  # ── Disk 1 (optional data disk) ───────────────────────────────────────────
  dynamic "disk" {
    for_each = each.value.disk2_size_gb != null ? [each.value.disk2_size_gb] : []
    content {
      label            = "disk1"
      unit_number      = 1
      size             = disk.value
      eagerly_scrub    = each.value.disk2_storage_type_eager
      thin_provisioned = each.value.disk2_storage_type_thin
    }
  }

  # ── Disk 2 (optional third disk) ─────────────────────────────────────────
  dynamic "disk" {
    for_each = each.value.disk3_size_gb != null ? [each.value.disk3_size_gb] : []
    content {
      label            = "disk2"
      unit_number      = 2
      size             = disk.value
      eagerly_scrub    = each.value.disk3_storage_type_eager
      thin_provisioned = each.value.disk3_storage_type_thin
    }
  }

  # ── Clone & guest customization ───────────────────────────────────────────
  clone {
    template_uuid = data.vsphere_virtual_machine.template[each.key].id
    timeout       = var.clone_timeout

    customize {
      timeout = var.customization_timeout

      linux_options {
        host_name = coalesce(each.value.hostname, each.key)
        domain    = each.value.domain
      }

      network_interface {
        ipv4_address = each.value.ip_address
        ipv4_netmask = each.value.netmask
      }

      ipv4_gateway    = each.value.gateway
      dns_server_list = each.value.dns_servers
      dns_suffix_list = length(each.value.dns_suffixes) > 0 ? each.value.dns_suffixes : null
    }
  }

  # ── Lifecycle protection ──────────────────────────────────────────────────
  # Uncomment in production to prevent accidental VM destruction.
  # lifecycle {
  #   prevent_destroy = true
  # }
}
