// ============================================================================
// BastionTrust - Pattern P6: Microsoft Teams & M365 Copilot Bot, All-Native Azure
//
// Microsoft Teams / M365 Copilot
//   -> Azure Bot Service (F0, user-assigned managed identity, Teams channel)
//   -> Azure Front Door Premium + WAF (DRS 2.1 + Bot Manager 1.1, Prevention,
//      custom rule BlockNonBotPaths)
//   -> Private Link origin -> App Service (public network access Disabled)
//   -> Regional VNet integration + Route All -> Spoke UDR 0.0.0.0/0
//   -> Hub Azure Firewall Standard (TCP 443 FQDN allowlist)
//
// Live-verified in BastionTrust-Lab, West US 2, December 26, 2026.
//
// POST-DEPLOY (manual): Front Door Private Link connections are NEVER
// auto-approved. Approve the pending connection on the Web App
// (Networking > Private endpoints), wait a few minutes, then confirm
// Public network access on the Web App reads Disabled.
// Azure Bot Service keeps public network access Enabled: disabling it
// unconfigures the Teams channel (Private Link on the Bot Service is for
// Direct Line only).
// ============================================================================

@description('Region for regional resources. Must support Availability Zones (Front Door Private Link requirement).')
param location string = resourceGroup().location

@description('Hub virtual network name.')
param hubVnetName string = 'vnet-bt-p6-hub'

@description('Spoke virtual network name.')
param spokeVnetName string = 'vnet-bt-p6-spoke'

@description('Globally unique Web App name.')
param webAppName string = 'app-bt-p6-demo'

@description('Azure Front Door Premium profile name.')
param frontDoorProfileName string = 'afd-bt-p6-demo'

@description('Globally unique Front Door endpoint name.')
param frontDoorEndpointName string = 'ep-bt-p6-demo'

@description('Front Door WAF policy name (letters and numbers only).')
param wafPolicyName string = 'wafbtp6demo'

@description('Azure Bot Service name.')
param botName string = 'bot-bt-p6-demo'

@description('Azure Bot display name.')
param botDisplayName string = 'BastionTrust P6 Bot'

@description('User-assigned managed identity used as the bot Microsoft App identity (no client secret).')
param botIdentityName string = 'id-bt-p6-bot'

@description('Azure Bot pricing tier. The live lab used F0.')
@allowed(['F0', 'S1'])
param botSku string = 'F0'

@description('App Service plan SKU. The December 27, 2026 IT Helpdesk Bot redeploy used P0v3 Linux.')
param appServicePlanSku string = 'P0v3'

@description('Linux runtime stack. The December 27, 2026 IT Helpdesk Bot redeploy used NODE|22-lts.')
param linuxFxVersion string = 'NODE|22-lts'

@description('TCP 443 FQDNs the bot integration subnet may reach through Azure Firewall. Add the bot dependencies explicitly.')
param egressAllowedFqdns array = [
  // Commercial cloud endpoints verified in the December 27, 2026 live lab; adjust for sovereign clouds.
  #disable-next-line no-hardcoded-env-urls
  'login.microsoftonline.com'
  'login.botframework.com'
  '*.botframework.com'
  '*.trafficmanager.net'
  '*.microsoftonline.com'
  'sts.windows.net'
  'login.live.com'
  '*.azurewebsites.net'
]

// Address plan used in the live lab
var hubVnetPrefix = '10.0.0.0/16'
var firewallSubnetPrefix = '10.0.1.0/26'
var spokeVnetPrefix = '10.1.0.0/16'
var appIntegrationSubnetPrefix = '10.1.1.0/24'
var privateEndpointSubnetPrefix = '10.1.2.0/24'
// Azure Firewall takes the first usable address of AzureFirewallSubnet (verified 10.0.1.4 in the lab)
var firewallPrivateIp = cidrHost(firewallSubnetPrefix, 4)

// ---------------------------------------------------------------------------
// Hub: VNet, AzureFirewallSubnet, public IP, firewall policy, Azure Firewall
// ---------------------------------------------------------------------------
resource hubVnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: hubVnetName
  location: location
  properties: {
    addressSpace: { addressPrefixes: [hubVnetPrefix] }
    subnets: [
      {
        name: 'AzureFirewallSubnet'
        properties: {
          addressPrefix: firewallSubnetPrefix
          defaultOutboundAccess: false
        }
      }
    ]
  }
}

resource firewallPublicIp 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
  name: 'pip-afw-bt-p6'
  location: location
  sku: { name: 'Standard', tier: 'Regional' }
  properties: {
    publicIPAllocationMethod: 'Static'
    publicIPAddressVersion: 'IPv4'
  }
}

resource firewallPolicy 'Microsoft.Network/firewallPolicies@2024-05-01' = {
  name: 'afwp-bt-p6'
  location: location
  properties: {
    sku: { tier: 'Standard' }
    threatIntelMode: 'Alert'
    dnsSettings: {
      enableProxy: true
    }
  }
}

resource firewallEgressRules 'Microsoft.Network/firewallPolicies/ruleCollectionGroups@2024-05-01' = {
  parent: firewallPolicy
  name: 'rcg-bot-egress'
  properties: {
    priority: 200
    ruleCollections: [
      {
        ruleCollectionType: 'FirewallPolicyFilterRuleCollection'
        name: 'allow-bot-egress'
        priority: 200
        action: { type: 'Allow' }
        rules: [
          {
            ruleType: 'ApplicationRule'
            name: 'allow-bot-entra-https'
            sourceAddresses: [appIntegrationSubnetPrefix]
            protocols: [
              { protocolType: 'Https', port: 443 }
            ]
            targetFqdns: egressAllowedFqdns
          }
        ]
      }
    ]
  }
}

resource firewall 'Microsoft.Network/azureFirewalls@2024-05-01' = {
  name: 'afw-bt-p6'
  location: location
  dependsOn: [firewallEgressRules]
  properties: {
    sku: { name: 'AZFW_VNet', tier: 'Standard' }
    threatIntelMode: 'Alert'
    firewallPolicy: { id: firewallPolicy.id }
    ipConfigurations: [
      {
        name: 'afw-ipconfig'
        properties: {
          publicIPAddress: { id: firewallPublicIp.id }
          subnet: { id: hubVnet.properties.subnets[0].id }
        }
      }
    ]
  }
}

// ---------------------------------------------------------------------------
// Spoke: route table 0.0.0.0/0 -> firewall, VNet, delegated integration subnet,
// private endpoint subnet (created, unused in the lab), peering both ways
// ---------------------------------------------------------------------------
resource spokeRouteTable 'Microsoft.Network/routeTables@2024-05-01' = {
  name: 'rt-bt-p6-egress'
  location: location
  properties: {
    disableBgpRoutePropagation: false
    routes: [
      {
        name: 'default-to-afw'
        properties: {
          addressPrefix: '0.0.0.0/0'
          nextHopType: 'VirtualAppliance'
          nextHopIpAddress: firewallPrivateIp
        }
      }
    ]
  }
  dependsOn: [firewall]
}

resource spokeVnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: spokeVnetName
  location: location
  properties: {
    addressSpace: { addressPrefixes: [spokeVnetPrefix] }
    subnets: [
      {
        // Dedicated, delegated subnet for App Service regional VNet integration.
        name: 'snet-app-int'
        properties: {
          addressPrefix: appIntegrationSubnetPrefix
          defaultOutboundAccess: false
          delegations: [
            { name: 'app-service-delegation', properties: { serviceName: 'Microsoft.Web/serverFarms' } }
          ]
          routeTable: { id: spokeRouteTable.id }
        }
      }
      {
        // Created in the lab but unused: the Front Door Private Link private
        // endpoint is managed by Front Door. Kept for private backends or
        // private deployments later.
        name: 'snet-pe'
        properties: {
          addressPrefix: privateEndpointSubnetPrefix
          defaultOutboundAccess: false
          privateEndpointNetworkPolicies: 'Disabled'
        }
      }
    ]
  }
}

resource hubToSpoke 'Microsoft.Network/virtualNetworks/virtualNetworkPeerings@2024-05-01' = {
  parent: hubVnet
  name: 'peer-hub-to-spoke'
  properties: {
    remoteVirtualNetwork: { id: spokeVnet.id }
    allowVirtualNetworkAccess: true
    allowForwardedTraffic: true
    allowGatewayTransit: false
    useRemoteGateways: false
  }
}

resource spokeToHub 'Microsoft.Network/virtualNetworks/virtualNetworkPeerings@2024-05-01' = {
  parent: spokeVnet
  name: 'peer-spoke-to-hub'
  properties: {
    remoteVirtualNetwork: { id: hubVnet.id }
    allowVirtualNetworkAccess: true
    allowForwardedTraffic: true
    allowGatewayTransit: false
    useRemoteGateways: false
  }
}

// ---------------------------------------------------------------------------
// App Service: P0v3 Linux plan, Web App with system-assigned and user-assigned managed identity
// ---------------------------------------------------------------------------
resource plan 'Microsoft.Web/serverfarms@2024-04-01' = {
  name: 'asp-bt-p6'
  location: location
  kind: 'linux'
  sku: { name: appServicePlanSku, tier: 'PremiumV3', capacity: 1 }
  properties: { reserved: true }
}

resource webApp 'Microsoft.Web/sites@2025-03-01' = {
  name: webAppName
  location: location
  kind: 'app,linux'
  identity: {
    type: 'SystemAssigned, UserAssigned'
    userAssignedIdentities: {
      '${botIdentity.id}': {}
    }
  }
  properties: {
    serverFarmId: plan.id
    httpsOnly: true
    // Must be Disabled. Approving the Front Door Private Link connection does
    // NOT set it automatically (observed in the P1 live lab).
    publicNetworkAccess: 'Disabled'
    virtualNetworkSubnetId: spokeVnet.properties.subnets[0].id
    outboundVnetRouting: {
      applicationTraffic: true
    }
    siteConfig: {
      linuxFxVersion: linuxFxVersion
      minTlsVersion: '1.2'
      scmMinTlsVersion: '1.2'
      ftpsState: 'Disabled'
      vnetRouteAllEnabled: true
    }
  }
}

// Disable basic authentication (username/password) for SCM and FTP publishing.
resource scmBasicAuth 'Microsoft.Web/sites/basicPublishingCredentialsPolicies@2025-03-01' = {
  parent: webApp
  name: 'scm'
  properties: { allow: false }
}

resource ftpBasicAuth 'Microsoft.Web/sites/basicPublishingCredentialsPolicies@2025-03-01' = {
  parent: webApp
  name: 'ftp'
  properties: { allow: false }
}

resource appSettings 'Microsoft.Web/sites/config@2025-03-01' = {
  parent: webApp
  name: 'appsettings'
  properties: {
    MicrosoftAppType: 'UserAssignedMSI'
    MicrosoftAppId: botIdentity.properties.clientId
    MicrosoftAppTenantId: subscription().tenantId
    WEBSITES_PORT: '3978'
    PORT: '3978'
    SCM_DO_BUILD_DURING_DEPLOYMENT: 'true'
  }
}

// ---------------------------------------------------------------------------
// Edge: Azure Front Door Premium, endpoint, origin group, Private Link origin,
// route (caching off), WAF policy, security policy
// ---------------------------------------------------------------------------
resource frontDoor 'Microsoft.Cdn/profiles@2024-09-01' = {
  name: frontDoorProfileName
  location: 'global'
  sku: { name: 'Premium_AzureFrontDoor' }
  properties: { originResponseTimeoutSeconds: 30 }
}

resource frontDoorEndpoint 'Microsoft.Cdn/profiles/afdEndpoints@2024-09-01' = {
  parent: frontDoor
  name: frontDoorEndpointName
  location: 'global'
  properties: { enabledState: 'Enabled' }
}

resource originGroup 'Microsoft.Cdn/profiles/originGroups@2024-09-01' = {
  parent: frontDoor
  name: 'og-bot-app'
  properties: {
    loadBalancingSettings: {
      sampleSize: 4
      successfulSamplesRequired: 3
      additionalLatencyInMilliseconds: 0
    }
    healthProbeSettings: {
      probePath: '/'
      probeRequestType: 'GET'
      probeProtocol: 'Https'
      probeIntervalInSeconds: 60
    }
    sessionAffinityState: 'Disabled'
  }
}

resource origin 'Microsoft.Cdn/profiles/originGroups/origins@2024-09-01' = {
  parent: originGroup
  name: 'orig-bot-app'
  properties: {
    hostName: webApp.properties.defaultHostName
    originHostHeader: webApp.properties.defaultHostName
    httpPort: 80
    httpsPort: 443
    priority: 1
    weight: 1000
    enabledState: 'Enabled'
    enforceCertificateNameCheck: true
    sharedPrivateLinkResource: {
      privateLink: { id: webApp.id }
      groupId: 'sites'
      privateLinkLocation: location
      requestMessage: 'BastionTrust P6 - approve this Front Door Private Link connection'
    }
  }
}

resource route 'Microsoft.Cdn/profiles/afdEndpoints/routes@2024-09-01' = {
  parent: frontDoorEndpoint
  name: 'route-bot'
  dependsOn: [origin]
  properties: {
    originGroup: { id: originGroup.id }
    patternsToMatch: ['/*']
    supportedProtocols: ['Https']
    forwardingProtocol: 'HttpsOnly'
    httpsRedirect: 'Enabled'
    linkToDefaultDomain: 'Enabled'
    enabledState: 'Enabled'
    // Caching stays off (no cacheConfiguration): bot callbacks are POST
    // requests that must always reach the bot.
  }
}

resource wafPolicy 'Microsoft.Network/FrontDoorWebApplicationFirewallPolicies@2024-02-01' = {
  name: wafPolicyName
  location: 'global'
  sku: { name: 'Premium_AzureFrontDoor' }
  properties: {
    policySettings: {
      enabledState: 'Enabled'
      // DRS defaults to Detection. P6 requires Prevention.
      mode: 'Prevention'
      requestBodyCheck: 'Enabled'
    }
    customRules: {
      rules: [
        {
          // Allow only / and /api/messages (with optional query string); block every other path.
          name: 'BlockNonBotPaths'
          priority: 100
          enabledState: 'Enabled'
          ruleType: 'MatchRule'
          action: 'Block'
          matchConditions: [
            {
              matchVariable: 'RequestUri'
              operator: 'RegEx'
              negateCondition: true
              matchValue: ['^https?://[^/]+/(api/messages/?)?(\\?.*)?$']
              transforms: []
            }
          ]
        }
      ]
    }
    managedRules: {
      managedRuleSets: [
        {
          ruleSetType: 'Microsoft_DefaultRuleSet'
          ruleSetVersion: '2.1'
          ruleSetAction: 'Block'
          ruleGroupOverrides: []
          exclusions: []
        }
        {
          ruleSetType: 'Microsoft_BotManagerRuleSet'
          ruleSetVersion: '1.1'
          ruleGroupOverrides: []
          exclusions: []
        }
      ]
    }
  }
}

resource securityPolicy 'Microsoft.Cdn/profiles/securityPolicies@2024-09-01' = {
  parent: frontDoor
  name: 'sp-bt-p6-waf'
  properties: {
    parameters: {
      type: 'WebApplicationFirewall'
      wafPolicy: { id: wafPolicy.id }
      associations: [
        {
          domains: [ { id: frontDoorEndpoint.id } ]
          patternsToMatch: ['/*']
        }
      ]
    }
  }
}

// ---------------------------------------------------------------------------
// Bot: user-assigned managed identity, Azure Bot, Microsoft Teams channel
// ---------------------------------------------------------------------------
resource botIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: botIdentityName
  location: location
}

resource bot 'Microsoft.BotService/botServices@2023-09-15-preview' = {
  name: botName
  location: 'global'
  kind: 'azurebot'
  sku: { name: botSku }
  properties: {
    displayName: botDisplayName
    // The bot calls the Front Door endpoint, never the Web App host name.
    endpoint: 'https://${frontDoorEndpoint.properties.hostName}/api/messages'
    msaAppType: 'UserAssignedMSI'
    msaAppId: botIdentity.properties.clientId
    msaAppMSIResourceId: botIdentity.id
    msaAppTenantId: subscription().tenantId
    // Must stay Enabled for the Microsoft Teams channel.
    publicNetworkAccess: 'Enabled'
  }
}

resource teamsChannel 'Microsoft.BotService/botServices/channels@2023-09-15-preview' = {
  parent: bot
  name: 'MsTeamsChannel'
  location: 'global'
  properties: {
    channelName: 'MsTeamsChannel'
    properties: {
      isEnabled: true
    }
  }
}

// ---------------------------------------------------------------------------
// Outputs
// ---------------------------------------------------------------------------
output frontDoorEndpointHostName string = frontDoorEndpoint.properties.hostName
output botMessagingEndpoint string = bot.properties.endpoint
output webAppDefaultHostName string = webApp.properties.defaultHostName
output botManagedIdentityClientId string = botIdentity.properties.clientId
output firewallPrivateIpAddress string = firewallPrivateIp
output postDeployStep string = 'Approve the pending Front Door private endpoint connection on the Web App (Networking > Private endpoints), then confirm Public network access is Disabled.'
