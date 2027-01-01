# BastionTrust AI Pattern A1 - Private AI App - Terraform
# Reflects the deployed private/locked-down state (West US 3).
# DEFAULT model resource = MICROSOFT FOUNDRY (kind AIServices, project_management_enabled, project proj-a1).
# Set model_kind = "classic" to deploy the classic Azure OpenAI resource (kind OpenAI) instead.
# Firewall is STANDARD + DNS proxy. The Azure DNS security policy (dnspol-bt-a1) has no azurerm resource;
# create it with rebuild.sh (az dns-resolver policy ...) or Bicep.
# LAB-ONLY attack tooling (/internal/exec, LAB_EXEC_TOKEN, COLLECTOR_URL, lab_stealer.py) is deliberately
# NOT declared here. Production fronts the app with a WAF (Front Door / App Gateway) + access restrictions.
# Requires azurerm >= 4.x for project_management_enabled and azurerm_cognitive_account_project (validated with 5.16).
# App code deploy + MI-token-cache behaviour handled by rebuild.sh, not Terraform.
# Usage: terraform init && terraform apply
terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 4.30"
    }
  }
}
provider "azurerm" {
  features {}
}

variable "location" {
  default = "westus3"
}
variable "sfx" {
  default = "demo01"
}
variable "model_kind" {
  default = "foundry"
  validation {
    condition     = contains(["foundry", "classic"], var.model_kind)
    error_message = "model_kind must be foundry or classic."
  }
}
locals {
  is_foundry = var.model_kind == "foundry"
  ai_name    = local.is_foundry ? "bt-a1-foundry-${var.sfx}" : "bt-a1-aoai-${var.sfx}"
  app_name   = "app-bt-a1-${var.sfx}"
  rcv_name   = "rcv-bt-a1-${var.sfx}"
  zones      = ["privatelink.openai.azure.com", "privatelink.cognitiveservices.azure.com", "privatelink.services.ai.azure.com"]
}

resource "azurerm_resource_group" "rg" {
  name     = "rg-bt-a1-private-ai"
  location = var.location
}

resource "azurerm_log_analytics_workspace" "law" {
  name                = "law-bt-a1-${var.sfx}"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name
  sku                 = "PerGB2018"
  retention_in_days   = 30
}

resource "azurerm_virtual_network" "hub" {
  name                = "vnet-hub"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name
  address_space       = ["10.0.0.0/16"]
}
resource "azurerm_subnet" "fw" {
  name = "AzureFirewallSubnet"










  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.hub.name
  address_prefixes     = ["10.0.1.0/26"]
}
resource "azurerm_subnet" "fwmgmt" {
  name                 = "AzureFirewallManagementSubnet"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.hub.name
  address_prefixes     = ["10.0.2.0/26"]
}

resource "azurerm_virtual_network" "spoke" {
  name                = "vnet-spoke"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name
  address_space       = ["10.1.0.0/16"]
  dns_servers         = [azurerm_firewall.fw.ip_configuration[0].private_ip_address] # firewall DNS proxy
}
resource "azurerm_subnet" "appint" {
  name                 = "snet-app-integration"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.spoke.name
  address_prefixes     = ["10.1.1.0/24"]
  delegation {
    name = "webapp"
    service_delegation {
      name    = "Microsoft.Web/serverFarms"
      actions = ["Microsoft.Network/virtualNetworks/subnets/action"]
    }
  }
}
resource "azurerm_subnet" "pe" {
  name                 = "snet-private-endpoints"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.spoke.name
  address_prefixes     = ["10.1.2.0/24"]
}
resource "azurerm_virtual_network_peering" "hs" {
  name                 = "hub-to-spoke"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.hub.name


  remote_virtual_network_id    = azurerm_virtual_network.spoke.id
  allow_virtual_network_access = true
}
resource "azurerm_virtual_network_peering" "sh" {
  name                      = "spoke-to-hub"
  resource_group_name       = azurerm_resource_group.rg.name
  virtual_network_name      = azurerm_virtual_network.spoke.name
  remote_virtual_network_id = azurerm_virtual_network.hub.id


  allow_virtual_network_access = true
}

# Model resource - keyless, public disabled, trusted-services exception OFF (bypass None)
resource "azurerm_cognitive_account" "ai" {
  name                          = local.ai_name
  location                      = var.location
  resource_group_name           = azurerm_resource_group.rg.name
  kind                          = local.is_foundry ? "AIServices" : "OpenAI"
  sku_name                      = "S0"
  custom_subdomain_name         = local.ai_name
  project_management_enabled    = local.is_foundry
  local_auth_enabled            = false
  public_network_access_enabled = false
  network_acls {
    default_action = "Deny"
    bypass         = "None"
  }
  dynamic "identity" {
    for_each = local.is_foundry ? [1] : []
    content {
      type = "SystemAssigned"
    }
  }
}
resource "azurerm_cognitive_account_project" "proj" {
  count                = local.is_foundry ? 1 : 0
  name                 = "proj-a1"
  cognitive_account_id = azurerm_cognitive_account.ai.id
  location             = var.location
  display_name         = "proj-a1"
  identity {
    type = "SystemAssigned"
  }
}
resource "azurerm_cognitive_deployment" "model" {
  name                 = "gpt-41-mini"
  cognitive_account_id = azurerm_cognitive_account.ai.id
  model {
    format  = "OpenAI"
    name    = "gpt-4.1-mini"
    version = "2025-04-14"
  }
  sku {
    name     = "GlobalStandard"
    capacity = local.is_foundry ? 10 : 50
  }
}

# Private DNS zones + links + endpoint
resource "azurerm_private_dns_zone" "z" {
  for_each            = toset(local.zones)
  name                = each.value
  resource_group_name = azurerm_resource_group.rg.name
}
resource "azurerm_private_dns_zone_virtual_network_link" "zl" {
  for_each             = azurerm_private_dns_zone.z
  name                 = "link-spoke"
  private_dns_zone_id  = each.value.id
  virtual_network_id   = azurerm_virtual_network.spoke.id
  registration_enabled = false
}
# Hub links: required once the firewall DNS proxy resolves names from the hub context
resource "azurerm_private_dns_zone_virtual_network_link" "zlhub" {
  for_each             = azurerm_private_dns_zone.z
  name                 = "link-hub"
  private_dns_zone_id  = each.value.id
  virtual_network_id   = azurerm_virtual_network.hub.id
  registration_enabled = false
}
resource "azurerm_private_endpoint" "pe" {
  name                = local.is_foundry ? "pe-foundry" : "pe-aoai"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name
  subnet_id           = azurerm_subnet.pe.id
  private_service_connection {
    name                           = "aoai-conn"
    private_connection_resource_id = azurerm_cognitive_account.ai.id
    subresource_names              = ["account"]
    is_manual_connection           = false
  }
  private_dns_zone_group {
    name                 = local.is_foundry ? "zg-foundry" : "zg-aoai"
    private_dns_zone_ids = [for z in azurerm_private_dns_zone.z : z.id]
  }
}

# Firewall STANDARD + DNS proxy (data IP only; no management IP, unlike Basic)
resource "azurerm_public_ip" "fwdata" {
  name                = "pip-fw-data"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name
  allocation_method   = "Static"
  sku                 = "Standard"
}
resource "azurerm_firewall_policy" "pol" {
  name                = "fwpol-bt-a1"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name
  sku                 = "Standard"
  dns {
    proxy_enabled = true
  }
}
resource "azurerm_firewall_policy_rule_collection_group" "rcg" {
  name               = "rcg-app"
  firewall_policy_id = azurerm_firewall_policy.pol.id
  priority           = 200
  application_rule_collection {
    name     = "allow-entra"
    priority = 200
    action   = "Allow"
    rule {
      name = "entra-login"
      protocols {
        type = "Https"
        port = 443
      }
      source_addresses  = ["10.1.1.0/24"]
      destination_fqdns = ["login.microsoftonline.com", "login.microsoft.com", "login.windows.net", "*.login.microsoftonline.com", "*.login.microsoft.com"]
    }
  }
  network_rule_collection {
    name     = "allow-entra-net"
    priority = 210
    action   = "Allow"
    rule {
      name              = "entra-net"
      protocols         = ["TCP"]
      source_addresses  = ["10.1.1.0/24"]
      destination_fqdns = ["login.microsoftonline.com", "login.microsoft.com", "login.windows.net"]
      destination_ports = ["443"]
    }
  }
}
resource "azurerm_firewall" "fw" {
  name                = "fw-bt-a1"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name
  sku_name            = "AZFW_VNet"
  sku_tier            = "Standard"
  firewall_policy_id  = azurerm_firewall_policy.pol.id
  ip_configuration {
    name                 = "fw-ipconfig"
    subnet_id            = azurerm_subnet.fw.id
    public_ip_address_id = azurerm_public_ip.fwdata.id
  }
}
resource "azurerm_route_table" "rt" {
  name                = "rt-app-egress"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name
  route {
    name                   = "to-fw"
    address_prefix         = "0.0.0.0/0"
    next_hop_type          = "VirtualAppliance"
    next_hop_in_ip_address = azurerm_firewall.fw.ip_configuration[0].private_ip_address
  }
}
resource "azurerm_subnet_route_table_association" "assoc" {
  subnet_id      = azurerm_subnet.appint.id
  route_table_id = azurerm_route_table.rt.id
}

# App Service
resource "azurerm_service_plan" "plan" {
  name                = "plan-bt-a1"
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name
  os_type             = "Linux"
  sku_name            = "B1"
}
resource "azurerm_linux_web_app" "app" {
  name                      = local.app_name
  location                  = var.location
  resource_group_name       = azurerm_resource_group.rg.name
  service_plan_id           = azurerm_service_plan.plan.id
  virtual_network_subnet_id = azurerm_subnet.appint.id
  identity {
    type = "SystemAssigned"
  }
  site_config {
    vnet_route_all_enabled = true
    application_stack {
      python_version = "3.12"
    }
    app_command_line = "gunicorn --bind=0.0.0.0:8000 --timeout 120 app:app"
  }
  app_settings = {
    AZURE_OPENAI_ENDPOINT    = "https://${local.ai_name}.openai.azure.com"
    AZURE_OPENAI_DEPLOYMENT  = "gpt-41-mini"
    AZURE_OPENAI_API_VERSION = "2024-10-21"
    AUTH_MODE                = "entra"
    AOAI_SCOPE               = "https://ai.azure.com/.default"
    WEBSITE_DNS_SERVER       = azurerm_firewall.fw.ip_configuration[0].private_ip_address
    WEBSITE_VNET_ROUTE_ALL   = "1"
  }
}
# The receiver app is the lab's fake attacker collector, kept so the lab matches what was deployed.
# It is not part of the pattern; delete this resource if you do not need it.
resource "azurerm_linux_web_app" "rcv" {
  name                = local.rcv_name
  location            = var.location
  resource_group_name = azurerm_resource_group.rg.name
  service_plan_id     = azurerm_service_plan.plan.id
  site_config {
    application_stack {
      python_version = "3.12"
    }
    app_command_line = "gunicorn --bind=0.0.0.0:8000 app:app"
  }
}
resource "azurerm_role_assignment" "inference" {
  scope                = azurerm_cognitive_account.ai.id
  role_definition_name = "Cognitive Services OpenAI User"
  principal_id         = azurerm_linux_web_app.app.identity[0].principal_id
}

# Diagnostics
resource "azurerm_monitor_diagnostic_setting" "ai" {
  name                       = local.is_foundry ? "diag-foundry" : "diag-aoai"
  target_resource_id         = azurerm_cognitive_account.ai.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.law.id
  enabled_log {
    category = "Audit"
  }
  enabled_log {
    category = "RequestResponse"
  }
  enabled_metric {
    category = "AllMetrics"
  }
}
resource "azurerm_monitor_diagnostic_setting" "fw" {
  name                           = "diag-fw"
  target_resource_id             = azurerm_firewall.fw.id
  log_analytics_workspace_id     = azurerm_log_analytics_workspace.law.id
  log_analytics_destination_type = "Dedicated"
  enabled_log {
    category = "AZFWApplicationRule"
  }
  enabled_log {
    category = "AZFWNetworkRule"
  }
  enabled_log {
    category = "AZFWDnsQuery"
  }
}

# NOTE: set outboundVnetRouting.allTraffic=true via CLI after apply:
#   az resource update --ids <app-id> --set properties.outboundVnetRouting.allTraffic=true

output "model_resource_name" {
  value = azurerm_cognitive_account.ai.name
}
output "model_resource_kind" {
  value = azurerm_cognitive_account.ai.kind
}
