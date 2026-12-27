variable "resource_group_name" {
  description = "Resource group for the Pattern P1 deployment."
  type        = string
  default     = "rg-bt-p1-demo"
}

variable "location" {
  description = "Region for regional resources. Must support Availability Zones (Front Door Private Link requirement)."
  type        = string
  default     = "westus2"
}

variable "hub_vnet_name" {
  description = "Hub virtual network name."
  type        = string
  default     = "vnet-bt-hub"
}

variable "spoke_vnet_name" {
  description = "Spoke virtual network name."
  type        = string
  default     = "vnet-bt-spoke"
}

variable "web_app_name" {
  description = "Globally unique Web App name."
  type        = string
  default     = "app-bt-p1-demo"
}

variable "key_vault_name" {
  description = "Globally unique Key Vault name (3-24 characters)."
  type        = string
  default     = "kv-bt-p1-demo"
}

variable "front_door_profile_name" {
  description = "Azure Front Door Premium profile name."
  type        = string
  default     = "afd-bt-p1-demo"
}

variable "front_door_endpoint_name" {
  description = "Globally unique Front Door endpoint name."
  type        = string
  default     = "ep-bt-p1-demo"
}

variable "waf_policy_name" {
  description = "Front Door WAF policy name (letters and numbers only)."
  type        = string
  default     = "wafbtp1demo"
}

variable "python_version" {
  description = "Python runtime version for the Linux Web App."
  type        = string
  default     = "3.11"
}

variable "egress_allowed_fqdns" {
  description = "FQDNs the App Service integration subnet may reach over HTTP/S through Azure Firewall."
  type        = list(string)
  default     = ["*.azurewebsites.net", "learn.microsoft.com"]
}

variable "assign_key_vault_role" {
  description = "Grant the Web App managed identity the Key Vault Secrets User role."
  type        = bool
  default     = true
}

variable "tags" {
  description = "Tags applied to resources."
  type        = map(string)
  default = {
    pattern = "bastiontrust-p1"
  }
}
