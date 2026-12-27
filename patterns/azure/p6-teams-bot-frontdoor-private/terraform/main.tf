# ============================================================================
# BastionTrust - Pattern P6: Microsoft Teams & M365 Copilot Bot, All-Native Azure
#
# Microsoft Teams / M365 Copilot
#   -> Azure Bot Service (F0, user-assigned managed identity, Teams channel)
#   -> Azure Front Door Premium + WAF (DRS 2.1 + Bot Manager 1.1, Prevention,
#      custom rule BlockNonBotPaths)
#   -> Private Link origin -> App Service (public network access disabled)
#   -> Regional VNet integration + Route All -> Spoke UDR 0.0.0.0/0
#   -> Hub Azure Firewall Standard (TCP 443 FQDN allowlist)
#
# Live-verified in BastionTrust-Lab, West US 2, December 26, 2026.
#
# POST-DEPLOY (manual): Front Door Private Link connections are NEVER
# auto-approved. Approve the pending connection on the Web App
# (Networking > Private endpoints), wait a few minutes, then confirm
# public network access on the Web App is disabled.
# ============================================================================

terraform {
  required_version = ">= 1.5.0"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }
}

provider "azurerm" {
  features {}
}

resource "azurerm_resource_group" "p6" {
  name     = var.resource_group_name
  location = var.location
  tags     = var.tags
}

# ---------------------------------------------------------------------------
# Hub: VNet, AzureFirewallSubnet, public IP, firewall policy, Azure Firewall
# ---------------------------------------------------------------------------
resource "azurerm_virtual_network" "hub" {
  name                = var.hub_vnet_name
  location            = azurerm_resource_group.p6.location
  resource_group_name = azurerm_resource_group.p6.name
  address_space       = ["10.0.0.0/16"]
  tags                = var.tags
}

resource "azurerm_subnet" "firewall" {
  name                            = "AzureFirewallSubnet"
  resource_group_name             = azurerm_resource_group.p6.name
  virtual_network_name            = azurerm_virtual_network.hub.name
  address_prefixes                = ["10.0.1.0/26"]
  default_outbound_access_enabled = false
}

resource "azurerm_public_ip" "firewall" {
  name                = "pip-afw-bt-p6"
  location            = azurerm_resource_group.p6.location
  resource_group_name = azurerm_resource_group.p6.name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = var.tags
}

resource "azurerm_firewall_policy" "hub" {
  name                     = "afwp-bt-p6"
  location                 = azurerm_resource_group.p6.location
  resource_group_name      = azurerm_resource_group.p6.name
  sku                      = "Standard"
  threat_intelligence_mode = "Alert"

  dns {
    proxy_enabled = true
  }

  tags = var.tags
}

# TCP 443 egress allow list for the bot integration subnet (lab: Entra ID and Bot Framework endpoints).
resource "azurerm_firewall_policy_rule_collection_group" "egress" {
  name               = "rcg-bot-egress"
  firewall_policy_id = azurerm_firewall_policy.hub.id
  priority           = 200

  application_rule_collection {
    name     = "allow-bot-egress"
    priority = 200
    action   = "Allow"

    rule {
      name              = "allow-bot-entra-https"
      source_addresses  = ["10.1.1.0/24"]
      destination_fqdns = var.egress_allowed_fqdns

      protocols {
        type = "Https"
        port = 443
      }
    }
  }
}

resource "azurerm_firewall" "hub" {
  name                = "afw-bt-p6"
  location            = azurerm_resource_group.p6.location
  resource_group_name = azurerm_resource_group.p6.name
  sku_name            = "AZFW_VNet"
  sku_tier            = "Standard"
  firewall_policy_id  = azurerm_firewall_policy.hub.id
  tags                = var.tags

  ip_configuration {
    name                 = "afw-ipconfig"
    subnet_id            = azurerm_subnet.firewall.id
    public_ip_address_id = azurerm_public_ip.firewall.id
  }

  depends_on = [azurerm_firewall_policy_rule_collection_group.egress]
}

# ---------------------------------------------------------------------------
# Spoke: route table 0.0.0.0/0 -> firewall, delegated integration subnet,
# private endpoint subnet, peering both ways
# ---------------------------------------------------------------------------
resource "azurerm_route_table" "spoke_egress" {
  name                = "rt-bt-p6-egress"
  location            = azurerm_resource_group.p6.location
  resource_group_name = azurerm_resource_group.p6.name
  tags                = var.tags

  route {
    name           = "default-to-afw"
    address_prefix = "0.0.0.0/0"
    next_hop_type  = "VirtualAppliance"
    # Azure Firewall takes the first usable address of AzureFirewallSubnet
    # (verified 10.0.1.4 in the live lab).
    next_hop_in_ip_address = azurerm_firewall.hub.ip_configuration[0].private_ip_address
  }
}

resource "azurerm_virtual_network" "spoke" {
  name                = var.spoke_vnet_name
  location            = azurerm_resource_group.p6.location
  resource_group_name = azurerm_resource_group.p6.name
  address_space       = ["10.1.0.0/16"]
  tags                = var.tags
}

# Dedicated subnet for App Service regional VNet integration. Private subnet
# (no default outbound access), delegated to Microsoft.Web/serverFarms.
resource "azurerm_subnet" "app_integration" {
  name                            = "snet-app-int"
  resource_group_name             = azurerm_resource_group.p6.name
  virtual_network_name            = azurerm_virtual_network.spoke.name
  address_prefixes                = ["10.1.1.0/24"]
  default_outbound_access_enabled = false

  delegation {
    name = "app-service-delegation"
    service_delegation {
      name    = "Microsoft.Web/serverFarms"
      actions = ["Microsoft.Network/virtualNetworks/subnets/action"]
    }
  }
}

resource "azurerm_subnet_route_table_association" "app_integration" {
  subnet_id      = azurerm_subnet.app_integration.id
  route_table_id = azurerm_route_table.spoke_egress.id
}

# Private endpoint subnet created in the lab but unused: the Front Door Private Link
# private endpoint is managed by Front Door. Kept for private backends later.
resource "azurerm_subnet" "private_endpoints" {
  name                              = "snet-pe"
  resource_group_name               = azurerm_resource_group.p6.name
  virtual_network_name              = azurerm_virtual_network.spoke.name
  address_prefixes                  = ["10.1.2.0/24"]
  default_outbound_access_enabled   = false
  private_endpoint_network_policies = "Disabled"
}

resource "azurerm_virtual_network_peering" "hub_to_spoke" {
  name                         = "peer-hub-to-spoke"
  resource_group_name          = azurerm_resource_group.p6.name
  virtual_network_name         = azurerm_virtual_network.hub.name
  remote_virtual_network_id    = azurerm_virtual_network.spoke.id
  allow_virtual_network_access = true
  allow_forwarded_traffic      = true
}

resource "azurerm_virtual_network_peering" "spoke_to_hub" {
  name                         = "peer-spoke-to-hub"
  resource_group_name          = azurerm_resource_group.p6.name
  virtual_network_name         = azurerm_virtual_network.spoke.name
  remote_virtual_network_id    = azurerm_virtual_network.hub.id
  allow_virtual_network_access = true
  allow_forwarded_traffic      = true
}

# ---------------------------------------------------------------------------
# App Service: P0v3 Linux plan + Web App with system-assigned and user-assigned managed identity
# ---------------------------------------------------------------------------
resource "azurerm_service_plan" "p6" {
  name                = "asp-bt-p6"
  location            = azurerm_resource_group.p6.location
  resource_group_name = azurerm_resource_group.p6.name
  os_type             = "Linux"
  sku_name            = var.app_service_plan_sku
  tags                = var.tags
}

resource "azurerm_linux_web_app" "p6" {
  name                = var.web_app_name
  location            = azurerm_resource_group.p6.location
  resource_group_name = azurerm_resource_group.p6.name
  service_plan_id     = azurerm_service_plan.p6.id

  https_only = true

  # P6 requires public network access to be disabled. Approving the Front Door
  # Private Link connection does NOT disable it automatically (verified live).
  public_network_access_enabled = false

  # Regional VNet integration for outbound traffic.
  virtual_network_subnet_id = azurerm_subnet.app_integration.id

  # Turn off username/password publishing credentials.
  ftp_publish_basic_authentication_enabled       = false
  webdeploy_publish_basic_authentication_enabled = false

  identity {
    type         = "SystemAssigned, UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.bot.id]
  }

  app_settings = {
    MicrosoftAppType               = "UserAssignedMSI"
    MicrosoftAppId                 = azurerm_user_assigned_identity.bot.client_id
    MicrosoftAppTenantId           = data.azurerm_client_config.current.tenant_id
    WEBSITES_PORT                  = "3978"
    PORT                           = "3978"
    SCM_DO_BUILD_DURING_DEPLOYMENT = "true"
  }

  site_config {
    # Route All: send all outbound traffic into the VNet so the UDR can steer
    # it to the hub firewall.
    vnet_route_all_enabled  = true
    ftps_state              = "Disabled"
    minimum_tls_version     = "1.2"
    scm_minimum_tls_version = "1.2"

    application_stack {
      node_version = var.node_version
    }
  }

  tags = var.tags

  depends_on = [azurerm_subnet_route_table_association.app_integration]
}

# ---------------------------------------------------------------------------
# Edge: Azure Front Door Premium, Private Link origin, route, WAF, security policy
# ---------------------------------------------------------------------------
resource "azurerm_cdn_frontdoor_profile" "p6" {
  name                     = var.front_door_profile_name
  resource_group_name      = azurerm_resource_group.p6.name
  sku_name                 = "Premium_AzureFrontDoor"
  response_timeout_seconds = 30
  tags                     = var.tags
}

resource "azurerm_cdn_frontdoor_endpoint" "p6" {
  name                     = var.front_door_endpoint_name
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.p6.id
  tags                     = var.tags
}

resource "azurerm_cdn_frontdoor_origin_group" "botapp" {
  name                     = "og-bot-app"
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.p6.id
  session_affinity_enabled = false

  load_balancing {
    sample_size                        = 4
    successful_samples_required        = 3
    additional_latency_in_milliseconds = 0
  }

  health_probe {
    path                = "/"
    request_type        = "GET"
    protocol            = "Https"
    interval_in_seconds = 60
  }
}

resource "azurerm_cdn_frontdoor_origin" "botapp" {
  name                          = "orig-bot-app"
  cdn_frontdoor_origin_group_id = azurerm_cdn_frontdoor_origin_group.botapp.id

  enabled   = true
  host_name = azurerm_linux_web_app.p6.default_hostname
  # Always set the origin host header explicitly. Left blank, the incoming
  # custom domain is forwarded and routing breaks unless it is bound on the app.
  origin_host_header             = azurerm_linux_web_app.p6.default_hostname
  certificate_name_check_enabled = true
  http_port                      = 80
  https_port                     = 443
  priority                       = 1
  weight                         = 1000

  # Private Link origin (Premium only). This creates a PENDING private endpoint
  # connection on the Web App. It is never auto-approved: approve it manually.
  private_link {
    request_message        = "BastionTrust P6 - approve this Front Door Private Link connection"
    target_type            = "sites"
    location               = azurerm_resource_group.p6.location
    private_link_target_id = azurerm_linux_web_app.p6.id
  }
}

resource "azurerm_cdn_frontdoor_route" "bot" {
  name                          = "route-bot"
  cdn_frontdoor_endpoint_id     = azurerm_cdn_frontdoor_endpoint.p6.id
  cdn_frontdoor_origin_group_id = azurerm_cdn_frontdoor_origin_group.botapp.id
  cdn_frontdoor_origin_ids      = [azurerm_cdn_frontdoor_origin.botapp.id]

  supported_protocols    = ["Https"]
  patterns_to_match      = ["/*"]
  forwarding_protocol    = "HttpsOnly"
  https_redirect_enabled = true
  link_to_default_domain = true
  enabled                = true
}

resource "azurerm_cdn_frontdoor_firewall_policy" "p6" {
  name                = var.waf_policy_name
  resource_group_name = azurerm_resource_group.p6.name
  sku_name            = azurerm_cdn_frontdoor_profile.p6.sku_name
  enabled             = true
  # DRS defaults to Detection. P6 requires Prevention in production.
  mode                       = "Prevention"
  request_body_check_enabled = true
  tags                       = var.tags

  managed_rule {
    type    = "Microsoft_DefaultRuleSet"
    version = "2.1"
    action  = "Block"
  }

  managed_rule {
    type    = "Microsoft_BotManagerRuleSet"
    version = "1.1"
    # The provider requires an action. The live lab export recorded no
    # rule-set action for Bot Manager 1.1, so its per-rule defaults applied.
    action = "Block"
  }

  # Allow only / and /api/messages (with optional query string); block every other path.
  custom_rule {
    name     = "BlockNonBotPaths"
    priority = 100
    enabled  = true
    type     = "MatchRule"
    action   = "Block"

    match_condition {
      match_variable     = "RequestUri"
      operator           = "RegEx"
      negation_condition = true
      match_values       = ["^https?://[^/]+/(api/messages/?)?(\\?.*)?$"]
    }
  }
}

resource "azurerm_cdn_frontdoor_security_policy" "waf" {
  name                     = "sp-bt-p6-waf"
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.p6.id

  security_policies {
    firewall {
      cdn_frontdoor_firewall_policy_id = azurerm_cdn_frontdoor_firewall_policy.p6.id

      association {
        domain {
          cdn_frontdoor_domain_id = azurerm_cdn_frontdoor_endpoint.p6.id
        }
        patterns_to_match = ["/*"]
      }
    }
  }
}

# ---------------------------------------------------------------------------
# Bot: user-assigned managed identity, Azure Bot, Microsoft Teams channel
# ---------------------------------------------------------------------------
resource "azurerm_user_assigned_identity" "bot" {
  name                = var.bot_identity_name
  location            = azurerm_resource_group.p6.location
  resource_group_name = azurerm_resource_group.p6.name
  tags                = var.tags
}

data "azurerm_client_config" "current" {}

resource "azurerm_bot_service_azure_bot" "p6" {
  name                = var.bot_name
  resource_group_name = azurerm_resource_group.p6.name
  location            = "global"
  sku                 = var.bot_sku
  display_name        = var.bot_display_name

  # The bot calls the Front Door endpoint, never the Web App host name.
  endpoint = "https://${azurerm_cdn_frontdoor_endpoint.p6.host_name}/api/messages"

  microsoft_app_type      = "UserAssignedMSI"
  microsoft_app_id        = azurerm_user_assigned_identity.bot.client_id
  microsoft_app_msi_id    = azurerm_user_assigned_identity.bot.id
  microsoft_app_tenant_id = data.azurerm_client_config.current.tenant_id

  # Must stay enabled for the Microsoft Teams channel. Disabling public network
  # access on the Bot Service unconfigures Teams (Private Link is Direct Line only).
  public_network_access_enabled = true

  tags = var.tags
}

resource "azurerm_bot_channel_ms_teams" "p6" {
  bot_name            = azurerm_bot_service_azure_bot.p6.name
  location            = azurerm_bot_service_azure_bot.p6.location
  resource_group_name = azurerm_resource_group.p6.name
}
