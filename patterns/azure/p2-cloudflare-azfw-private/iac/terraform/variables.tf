variable "resource_group_name" {
  description = "Existing resource group for the Pattern P2 lab."
  type        = string
  default     = "rg-bt-p2-lab"
}

variable "location" {
  description = "Azure region for the Pattern P2 lab resources."
  type        = string
  default     = "eastus"
}

variable "vnet_name" {
  type    = string
  default = "vnet-bt-p2-lab"
}

variable "log_analytics_name" {
  type    = string
  default = "law-bt-p2-lab"
}

variable "ip_group_name" {
  type    = string
  default = "ipg-cloudflare-ipv4"
}

variable "firewall_policy_name" {
  type    = string
  default = "afwp-bt-p2-lab"
}

variable "firewall_name" {
  type    = string
  default = "afw-bt-p2-lab"
}

variable "firewall_data_pip_name" {
  type    = string
  default = "pip-azfw-data"
}

variable "firewall_mgmt_pip_name" {
  type    = string
  default = "pip-azfw-mgmt"
}

variable "app_service_plan_name" {
  type    = string
  default = "asp-bt-p2-lab"
}

variable "web_app_name" {
  description = "Live lab web app name, including the deployed suffix."
  type        = string
  default     = "app-bt-p2-lab-mvzv"
}

variable "private_endpoint_name" {
  type    = string
  default = "pe-app-bt-p2-lab"
}

variable "private_dns_zone_name" {
  type    = string
  default = "privatelink.azurewebsites.net"
}

variable "cloudflare_ipv4_prefixes" {
  description = "Cloudflare published IPv4 prefixes used by ipg-cloudflare-ipv4."
  type        = list(string)
  default = [
    "173.245.48.0/20",
    "103.21.244.0/22",
    "103.22.200.0/22",
    "103.31.4.0/22",
    "141.101.64.0/18",
    "108.162.192.0/18",
    "190.93.240.0/20",
    "188.114.96.0/20",
    "197.234.240.0/22",
    "198.41.128.0/17",
    "162.158.0.0/15",
    "104.16.0.0/13",
    "104.24.0.0/14",
    "172.64.0.0/13",
    "131.0.72.0/22",
  ]
}
