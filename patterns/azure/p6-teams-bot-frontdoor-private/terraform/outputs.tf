output "front_door_endpoint_host_name" {
  description = "Public host name of the Front Door endpoint. Expect HTTP 200 on GET / only after the Private Link connection is approved."
  value       = azurerm_cdn_frontdoor_endpoint.p6.host_name
}

output "bot_messaging_endpoint" {
  description = "Messaging endpoint configured on the Azure Bot: the Front Door endpoint plus /api/messages."
  value       = azurerm_bot_service_azure_bot.p6.endpoint
}

output "web_app_default_host_name" {
  description = "Default host name of the Web App. Expect HTTP 403 Ip Forbidden while public network access is disabled."
  value       = azurerm_linux_web_app.p6.default_hostname
}

output "bot_managed_identity_client_id" {
  description = "Client ID of the user-assigned managed identity used as the bot Microsoft App identity."
  value       = azurerm_user_assigned_identity.bot.client_id
}

output "firewall_private_ip" {
  description = "Private IP of the hub Azure Firewall (next hop of the spoke default route)."
  value       = azurerm_firewall.hub.ip_configuration[0].private_ip_address
}

output "post_deploy_step" {
  description = "Manual step required after terraform apply."
  value       = "Approve the pending Front Door private endpoint connection on the Web App (Networking > Private endpoints), then confirm public network access is disabled."
}
