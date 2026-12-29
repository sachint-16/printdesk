output "vm_name" {
  description = "Name of the deployed virtual machine."
  value       = azurerm_linux_virtual_machine.main.name
}

output "vm_resource_id" {
  description = "Azure resource ID of the deployed virtual machine."
  value       = azurerm_linux_virtual_machine.main.id
}

output "vm_public_ip" {
  description = "Static public IP address assigned to the virtual machine."
  value       = azurerm_public_ip.main.ip_address
}

output "vm_private_ip" {
  description = "Private IP address assigned to the virtual machine NIC."
  value       = azurerm_network_interface.main.private_ip_address
}

output "resource_group_name" {
  description = "Name of the existing resource group containing the virtual machine."
  value       = data.azurerm_resource_group.existing.name
}

output "managed_identity_resource_id" {
  description = "Resource ID of the existing user-assigned managed identity attached to the VM."
  value       = var.managed_identity_id
}