variable "resource_group_name" {
  description = "Resource group for the Pattern P6 deployment."
  type        = string
  default     = "rg-bt-p6-demo"
}

variable "location" {
  description = "Region for regional resources. Must support Availability Zones (Front Door Private Link requirement)."
  type        = string
  default     = "westus2"
}

variable "hub_vnet_name" {
  description = "Hub virtual network name."
  type        = string
  default     = "vnet-bt-p6-hub"
}

variable "spoke_vnet_name" {
  description = "Spoke virtual network name."
  type        = string
  default     = "vnet-bt-p6-spoke"
}

variable "web_app_name" {
  description = "Globally unique Web App name."
  type        = string
  default     = "app-bt-p6-demo"
}

variable "front_door_profile_name" {
  description = "Azure Front Door Premium profile name."
  type        = string
  default     = "afd-bt-p6-demo"
}

variable "front_door_endpoint_name" {
  description = "Globally unique Front Door endpoint name."
  type        = string
  default     = "ep-bt-p6-demo"
}

variable "waf_policy_name" {
  description = "Front Door WAF policy name (letters and numbers only)."
  type        = string
  default     = "wafbtp6demo"
}

variable "bot_name" {
  description = "Azure Bot Service name."
  type        = string
  default     = "bot-bt-p6-demo"
}

variable "bot_display_name" {
  description = "Azure Bot display name."
  type        = string
  default     = "BastionTrust P6 Bot"
}

variable "bot_identity_name" {
  description = "User-assigned managed identity used as the bot Microsoft App identity (no client secret)."
  type        = string
  default     = "id-bt-p6-bot"
}

variable "bot_sku" {
  description = "Azure Bot pricing tier. The live lab used F0."
  type        = string
  default     = "F0"

  validation {
    condition     = contains(["F0", "S1"], var.bot_sku)
    error_message = "bot_sku must be F0 or S1."
  }
}

variable "node_version" {
  description = "Node.js runtime version for the Linux Web App. The December 27, 2026 IT Helpdesk Bot redeploy used 22-lts."
  type        = string
  default     = "22-lts"
}

variable "app_service_plan_sku" {
  description = "App Service plan SKU. The December 27, 2026 IT Helpdesk Bot redeploy used P0v3 Linux. The December 26 network stub used B1."
  type        = string
  default     = "P0v3"
}

variable "egress_allowed_fqdns" {
  description = "TCP 443 FQDNs the bot integration subnet may reach through Azure Firewall. Add the bot's own dependencies explicitly."
  type        = list(string)
  default     = ["login.microsoftonline.com", "login.botframework.com", "*.botframework.com", "*.trafficmanager.net", "*.microsoftonline.com", "sts.windows.net", "login.live.com", "*.azurewebsites.net"]
}

variable "tags" {
  description = "Tags applied to resources."
  type        = map(string)
  default = {
    pattern = "bastiontrust-p6"
  }
}
