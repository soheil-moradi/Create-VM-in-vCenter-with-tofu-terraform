# =============================================================================
# outputs.tf — Useful information printed after tofu apply
# =============================================================================

output "vm_names" {
  description = "Names of all deployed VMs."
  value       = { for k, vm in vsphere_virtual_machine.vm : k => vm.name }
}

output "vm_ip_addresses" {
  description = "IPv4 addresses of all deployed VMs."
  value       = { for k, vm in vsphere_virtual_machine.vm : k => vm.default_ip_address }
}

output "vm_ids" {
  description = "vSphere managed object IDs (MOIDs) of all deployed VMs."
  value       = { for k, vm in vsphere_virtual_machine.vm : k => vm.id }
}

output "vm_uuids" {
  description = "UUIDs of all deployed VMs."
  value       = { for k, vm in vsphere_virtual_machine.vm : k => vm.uuid }
}
