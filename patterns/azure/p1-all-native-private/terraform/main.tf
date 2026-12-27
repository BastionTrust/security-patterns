# ============================================================================
# BastionTrust - Pattern P1: All-Native Azure, Private Origin
#
# Internet -> Azure Front Door Premium + WAF (DRS 2.2 + Bot Manager 1.1, Prevention)
#          -> Private Link origin -> App Service (public network access disabled)
#          -> Regional VNet integration + Route All -> Spoke UDR 0.0.0.0/0
#          -> Hub Azure Firewall Standard
# Backend: Key Vault (public access disabled, RBAC) via Private Endpoint
#          + Private DNS zone privatelink.vaultcore.azure.net
#
# Live-verified in BastionTrust-Lab, West US 2, December 26, 2026.
#
# POST-DEPLOY (manual): Front Door Private Link connections are NEVER
# auto-approved. Approve the pending connection on the Web App
# (Networking > Private endpoints), wait a few minutes, then confirm
# public network access on the Web App is disabled. In the live lab,
# approving the connection did NOT disable public network access.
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
  features {
    key_vault {
      purge_soft_delete_on_destroy = true
    }
  }
}

resource "azurerm_resource_group" "p1" {
  name     = var.resource_group_name
  location = var.location
  tags     = var.tags
}

# ---------------------------------------------------------------------------
# Hub: VNet, AzureFirewallSubnet, public IP, firewall policy, Azure Firewall
# ---------------------------------------------------------------------------
resource "azurerm_virtual_network" "hub" {
  name                = var.hub_vnet_name
  location            = azurerm_resource_group.p1.location
  resource_group_name = azurerm_resource_group.p1.name
  address_space       = ["10.0.0.0/16"]
  tags                = var.tags
}

resource "azurerm_subnet" "firewall" {
  name                            = "AzureFirewallSubnet"
  resource_group_name             = azurerm_resource_group.p1.name
  virtual_network_name            = azurerm_virtual_network.hub.name
  address_prefixes                = ["10.0.1.0/26"]
  default_outbound_access_enabled = false
}

resource "azurerm_public_ip" "firewall" {
  name                = "pip-bt-afw"
  location            = azurerm_resource_group.p1.location
  resource_group_name = azurerm_resource_group.p1.name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = var.tags
}

resource "azurerm_firewall_policy" "hub" {
  name                     = "afwp-bt-p1"
  location                 = azurerm_resource_group.p1.location
  resource_group_name      = azurerm_resource_group.p1.name
  sku                      = "Standard"
  threat_intelligence_mode = "Alert"
  tags                     = var.tags
}

# Egress allow list for the App Service integration subnet. Replace with yours.
resource "azurerm_firewall_policy_rule_collection_group" "egress" {
  name               = "rcg-egress"
  firewall_policy_id = azurerm_firewall_policy.hub.id
  priority           = 200

  application_rule_collection {
    name     = "allow-https-egress"
    priority = 200
    action   = "Allow"

    rule {
      name              = "allow-web-egress"
      source_addresses  = ["10.1.1.0/24"]
      destination_fqdns = var.egress_allowed_fqdns

      protocols {
        type = "Https"
        port = 443
      }
      protocols {
        type = "Http"
        port = 80
      }
    }
  }
}

resource "azurerm_firewall" "hub" {
  name                = "afw-bt-p1"
  location            = azurerm_resource_group.p1.location
  resource_group_name = azurerm_resource_group.p1.name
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
  name                = "rt-bt-spoke-egress"
  location            = azurerm_resource_group.p1.location
  resource_group_name = azurerm_resource_group.p1.name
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
  location            = azurerm_resource_group.p1.location
  resource_group_name = azurerm_resource_group.p1.name
  address_space       = ["10.1.0.0/16"]
  tags                = var.tags
}

# Dedicated subnet for App Service regional VNet integration. Private subnet
# (no default outbound access), delegated to Microsoft.Web/serverFarms.
resource "azurerm_subnet" "app_integration" {
  name                            = "snet-app-int"
  resource_group_name             = azurerm_resource_group.p1.name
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

# Private endpoints get their own subnet; they cannot share the integration subnet.
resource "azurerm_subnet" "private_endpoints" {
  name                              = "snet-pe"
  resource_group_name               = azurerm_resource_group.p1.name
  virtual_network_name              = azurerm_virtual_network.spoke.name
  address_prefixes                  = ["10.1.2.0/24"]
  default_outbound_access_enabled   = false
  private_endpoint_network_policies = "Disabled"
}

resource "azurerm_virtual_network_peering" "hub_to_spoke" {
  name                         = "peer-hub-to-spoke"
  resource_group_name          = azurerm_resource_group.p1.name
  virtual_network_name         = azurerm_virtual_network.hub.name
  remote_virtual_network_id    = azurerm_virtual_network.spoke.id
  allow_virtual_network_access = true
  allow_forwarded_traffic      = true
}

resource "azurerm_virtual_network_peering" "spoke_to_hub" {
  name                         = "peer-spoke-to-hub"
  resource_group_name          = azurerm_resource_group.p1.name
  virtual_network_name         = azurerm_virtual_network.spoke.name
  remote_virtual_network_id    = azurerm_virtual_network.hub.id
  allow_virtual_network_access = true
  allow_forwarded_traffic      = true
}

# ---------------------------------------------------------------------------
# App Service: B1 Linux plan + Web App with system-assigned managed identity
# ---------------------------------------------------------------------------
resource "azurerm_service_plan" "p1" {
  name                = "asp-bt-p1"
  location            = azurerm_resource_group.p1.location
  resource_group_name = azurerm_resource_group.p1.name
  os_type             = "Linux"
  sku_name            = "B1"
  tags                = var.tags
}

resource "azurerm_linux_web_app" "p1" {
  name                = var.web_app_name
  location            = azurerm_resource_group.p1.location
  resource_group_name = azurerm_resource_group.p1.name
  service_plan_id     = azurerm_service_plan.p1.id

  https_only = true

  # P1 requires public network access to be disabled. Approving the Front Door
  # Private Link connection does NOT disable it automatically (verified live).
  public_network_access_enabled = false

  # Regional VNet integration for outbound traffic.
  virtual_network_subnet_id = azurerm_subnet.app_integration.id

  # Turn off username/password publishing credentials.
  ftp_publish_basic_authentication_enabled       = false
  webdeploy_publish_basic_authentication_enabled = false

  identity {
    type = "SystemAssigned"
  }

  site_config {
    # Route All: send all outbound traffic into the VNet so the UDR can steer
    # it to the hub firewall.
    vnet_route_all_enabled  = true
    ftps_state              = "Disabled"
    minimum_tls_version     = "1.2"
    scm_minimum_tls_version = "1.2"

    application_stack {
      python_version = var.python_version
    }
  }

  tags = var.tags

  depends_on = [azurerm_subnet_route_table_association.app_integration]
}

# ---------------------------------------------------------------------------
# Backend: Key Vault, private DNS zone, private endpoint
# ---------------------------------------------------------------------------
data "azurerm_client_config" "current" {}

resource "azurerm_key_vault" "p1" {
  name                          = var.key_vault_name
  location                      = azurerm_resource_group.p1.location
  resource_group_name           = azurerm_resource_group.p1.name
  tenant_id                     = data.azurerm_client_config.current.tenant_id
  sku_name                      = "standard"
  rbac_authorization_enabled    = true
  soft_delete_retention_days    = 90
  public_network_access_enabled = false

  network_acls {
    default_action = "Deny"
    bypass         = "AzureServices"
  }

  tags = var.tags
}

resource "azurerm_private_dns_zone" "key_vault" {
  name                = "privatelink.vaultcore.azure.net"
  resource_group_name = azurerm_resource_group.p1.name
  tags                = var.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "key_vault_spoke" {
  name                  = "link-kv-spoke"
  resource_group_name   = azurerm_resource_group.p1.name
  private_dns_zone_name = azurerm_private_dns_zone.key_vault.name
  virtual_network_id    = azurerm_virtual_network.spoke.id
  registration_enabled  = false
  tags                  = var.tags
}

resource "azurerm_private_endpoint" "key_vault" {
  name                = "pe-kv-bt-p1"
  location            = azurerm_resource_group.p1.location
  resource_group_name = azurerm_resource_group.p1.name
  subnet_id           = azurerm_subnet.private_endpoints.id
  tags                = var.tags

  private_service_connection {
    name                           = "conn-kv-bt-p1"
    private_connection_resource_id = azurerm_key_vault.p1.id
    subresource_names              = ["vault"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "dzg-kv"
    private_dns_zone_ids = [azurerm_private_dns_zone.key_vault.id]
  }
}

# Let the Web App read secrets with its managed identity (no connection strings).
resource "azurerm_role_assignment" "web_app_kv_secrets_user" {
  count                = var.assign_key_vault_role ? 1 : 0
  scope                = azurerm_key_vault.p1.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_linux_web_app.p1.identity[0].principal_id
}

# ---------------------------------------------------------------------------
# Edge: Azure Front Door Premium, Private Link origin, route, WAF, security policy
# ---------------------------------------------------------------------------
resource "azurerm_cdn_frontdoor_profile" "p1" {
  name                     = var.front_door_profile_name
  resource_group_name      = azurerm_resource_group.p1.name
  sku_name                 = "Premium_AzureFrontDoor"
  response_timeout_seconds = 30
  tags                     = var.tags
}

resource "azurerm_cdn_frontdoor_endpoint" "p1" {
  name                     = var.front_door_endpoint_name
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.p1.id
  tags                     = var.tags
}

resource "azurerm_cdn_frontdoor_origin_group" "webapp" {
  name                     = "og-webapp"
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.p1.id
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

resource "azurerm_cdn_frontdoor_origin" "webapp" {
  name                          = "orig-webapp"
  cdn_frontdoor_origin_group_id = azurerm_cdn_frontdoor_origin_group.webapp.id

  enabled   = true
  host_name = azurerm_linux_web_app.p1.default_hostname
  # Always set the origin host header explicitly. Left blank, the incoming
  # custom domain is forwarded and routing breaks unless it is bound on the app.
  origin_host_header             = azurerm_linux_web_app.p1.default_hostname
  certificate_name_check_enabled = true
  http_port                      = 80
  https_port                     = 443
  priority                       = 1
  weight                         = 1000

  # Private Link origin (Premium only). This creates a PENDING private endpoint
  # connection on the Web App. It is never auto-approved: approve it manually.
  private_link {
    request_message        = "BastionTrust P1 - approve this Front Door Private Link connection"
    target_type            = "sites"
    location               = azurerm_resource_group.p1.location
    private_link_target_id = azurerm_linux_web_app.p1.id
  }
}

resource "azurerm_cdn_frontdoor_route" "default" {
  name                          = "route-default"
  cdn_frontdoor_endpoint_id     = azurerm_cdn_frontdoor_endpoint.p1.id
  cdn_frontdoor_origin_group_id = azurerm_cdn_frontdoor_origin_group.webapp.id
  cdn_frontdoor_origin_ids      = [azurerm_cdn_frontdoor_origin.webapp.id]

  supported_protocols    = ["Https"]
  patterns_to_match      = ["/*"]
  forwarding_protocol    = "HttpsOnly"
  https_redirect_enabled = true
  link_to_default_domain = true
  enabled                = true
}

resource "azurerm_cdn_frontdoor_firewall_policy" "p1" {
  name                = var.waf_policy_name
  resource_group_name = azurerm_resource_group.p1.name
  sku_name            = azurerm_cdn_frontdoor_profile.p1.sku_name
  enabled             = true
  # DRS defaults to Detection. P1 requires Prevention in production.
  mode                       = "Prevention"
  request_body_check_enabled = true
  tags                       = var.tags

  managed_rule {
    type    = "Microsoft_DefaultRuleSet"
    version = "2.2"
    action  = "Block"
  }

  managed_rule {
    type    = "Microsoft_BotManagerRuleSet"
    version = "1.1"
    action  = "Block"
  }
}

resource "azurerm_cdn_frontdoor_security_policy" "waf" {
  name                     = "sp-waf-p1"
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.p1.id

  security_policies {
    firewall {
      cdn_frontdoor_firewall_policy_id = azurerm_cdn_frontdoor_firewall_policy.p1.id

      association {
        domain {
          cdn_frontdoor_domain_id = azurerm_cdn_frontdoor_endpoint.p1.id
        }
        patterns_to_match = ["/*"]
      }
    }
  }
}
