output "front_door_endpoint_host_name" {
  description = "Public host name of the Front Door endpoint. Expect HTTP 200 on GET / only after the Private Link connection is approved."
  value       = azurerm_cdn_frontdoor_endpoint.p1.host_name
}

output "web_app_default_host_name" {
  description = "Default host name of the Web App. Expect HTTP 403 Ip Forbidden while public network access is disabled."
  value       = azurerm_linux_web_app.p1.default_hostname
}

output "firewall_private_ip" {
  description = "Private IP of the hub Azure Firewall (next hop of the spoke default route)."
  value       = azurerm_firewall.hub.ip_configuration[0].private_ip_address
}

output "web_app_managed_identity_principal_id" {
  description = "Principal ID of the Web App system-assigned managed identity."
  value       = azurerm_linux_web_app.p1.identity[0].principal_id
}

output "post_deploy_step" {
  description = "Manual step required after terraform apply."
  value       = "Approve the pending Front Door private endpoint connection on the Web App (Networking > Private endpoints), then confirm public network access is disabled."
}
