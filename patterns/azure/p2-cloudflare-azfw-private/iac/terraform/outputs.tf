output "firewall_data_public_ip" {
  description = "Public IP of the Azure Firewall data path. The live lab address is 20.84.54.238."
  value       = azurerm_public_ip.firewall_data.ip_address
}

output "web_app_name" {
  value = azurerm_linux_web_app.app.name
}

output "web_app_default_hostname" {
  value = azurerm_linux_web_app.app.default_hostname
}

output "private_endpoint_name" {
  value = azurerm_private_endpoint.app.name
}

output "log_analytics_workspace_name" {
  value = azurerm_log_analytics_workspace.law.name
}
