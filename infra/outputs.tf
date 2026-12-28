output "resource_group_name" {
  description = "Existing Resource Group name."
  value       = data.azurerm_resource_group.rg.name
}

output "resource_group_id" {
  description = "Existing Resource Group resource ID."
  value       = data.azurerm_resource_group.rg.id
}

output "virtual_network_id" {
  description = "RoomWise Virtual Network resource ID."
  value       = azurerm_virtual_network.vnet.id
}

output "subnet_id" {
  description = "RoomWise subnet resource ID."
  value       = azurerm_subnet.subnet.id
}

output "nsg_name" {
  description = "RoomWise Network Security Group name."
  value       = azurerm_network_security_group.nsg.name
}

output "nsg_id" {
  description = "RoomWise Network Security Group resource ID."
  value       = azurerm_network_security_group.nsg.id
}

output "vm_public_ip" {
  description = "Public IP address assigned to the RoomWise VM."
  value       = azurerm_public_ip.pip.ip_address
}

output "public_ip_resource_id" {
  description = "Standard Static Public IP resource ID."
  value       = azurerm_public_ip.pip.id
}

output "nic_id" {
  description = "RoomWise Network Interface resource ID."
  value       = azurerm_network_interface.nic.id
}

output "vm_name" {
  description = "RoomWise Linux VM name."
  value       = azurerm_linux_virtual_machine.vm.name
}

output "vm_resource_id" {
  description = "Azure VM resource ID for trainer pipeline authorization."
  value       = azurerm_linux_virtual_machine.vm.id
}

output "managed_identity_resource_id" {
  description = "Trainer-provided managed identity resource ID, or pending marker before deployment readiness."
  value       = var.managed_identity_id
}
