// ============================================================================
// BastionTrust - Pattern P1: All-Native Azure, Private Origin
// Azure Front Door Premium + WAF (DRS 2.2 + Bot Manager 1.1, Prevention)
//   -> Private Link origin -> App Service (public network access Disabled)
//   -> Regional VNet integration + Route All -> Spoke UDR 0.0.0.0/0
//   -> Hub Azure Firewall Standard
// Backend: Key Vault (public network access Disabled, RBAC) via Private Endpoint
//          + Private DNS zone privatelink.vaultcore.azure.net
//
// Live-verified in BastionTrust-Lab, West US 2, December 26, 2026.
//
// POST-DEPLOY (manual): Front Door Private Link connections are NEVER
// auto-approved. Approve the pending connection on the Web App
// (Networking > Private endpoints), wait a few minutes, then confirm
// Public network access on the Web App reads Disabled. In the live lab,
// approving the connection did NOT switch public network access off.
// ============================================================================

@description('Region for regional resources. Must support Availability Zones (Front Door Private Link requirement).')
param location string = resourceGroup().location

@description('Hub virtual network name.')
param hubVnetName string = 'vnet-bt-hub'

@description('Spoke virtual network name.')
param spokeVnetName string = 'vnet-bt-spoke'

@description('Globally unique Web App name.')
param webAppName string = 'app-bt-p1-demo'

@description('Globally unique Key Vault name (3-24 characters).')
@minLength(3)
@maxLength(24)
param keyVaultName string = 'kv-bt-p1-demo'

@description('Azure Front Door Premium profile name.')
param frontDoorProfileName string = 'afd-bt-p1-demo'

@description('Globally unique Front Door endpoint name.')
param frontDoorEndpointName string = 'ep-bt-p1-demo'

@description('Front Door WAF policy name (letters and numbers only).')
param wafPolicyName string = 'wafbtp1demo'

@description('Linux runtime stack.')
param linuxFxVersion string = 'PYTHON|3.11'

@description('Grant the Web App managed identity the Key Vault Secrets User role. Needs Microsoft.Authorization/roleAssignments/write.')
param assignKeyVaultRole bool = true

@description('FQDNs the spoke workload may reach over HTTP/S through Azure Firewall. Replace with your own allow list.')
param egressAllowedFqdns array = [
  '*.azurewebsites.net'
  'learn.microsoft.com'
]

// Address plan used in the live lab
var hubVnetPrefix = '10.0.0.0/16'
var firewallSubnetPrefix = '10.0.1.0/26'
var spokeVnetPrefix = '10.1.0.0/16'
var appIntegrationSubnetPrefix = '10.1.1.0/24'
var privateEndpointSubnetPrefix = '10.1.2.0/24'
// Azure Firewall takes the first usable address of AzureFirewallSubnet (verified 10.0.1.4 in the lab)
var firewallPrivateIp = cidrHost(firewallSubnetPrefix, 4)

var keyVaultSecretsUserRoleId = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '4633458b-17de-408a-b874-0445c86b69e6')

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
  name: 'pip-bt-afw'
  location: location
  sku: { name: 'Standard', tier: 'Regional' }
  properties: {
    publicIPAllocationMethod: 'Static'
    publicIPAddressVersion: 'IPv4'
  }
}

resource firewallPolicy 'Microsoft.Network/firewallPolicies@2024-05-01' = {
  name: 'afwp-bt-p1'
  location: location
  properties: {
    sku: { tier: 'Standard' }
    threatIntelMode: 'Alert'
  }
}

resource firewallEgressRules 'Microsoft.Network/firewallPolicies/ruleCollectionGroups@2024-05-01' = {
  parent: firewallPolicy
  name: 'rcg-egress'
  properties: {
    priority: 200
    ruleCollections: [
      {
        ruleCollectionType: 'FirewallPolicyFilterRuleCollection'
        name: 'allow-https-egress'
        priority: 200
        action: { type: 'Allow' }
        rules: [
          {
            ruleType: 'ApplicationRule'
            name: 'allow-web-egress'
            sourceAddresses: [appIntegrationSubnetPrefix]
            protocols: [
              { protocolType: 'Https', port: 443 }
              { protocolType: 'Http', port: 80 }
            ]
            targetFqdns: egressAllowedFqdns
          }
        ]
      }
    ]
  }
}

resource firewall 'Microsoft.Network/azureFirewalls@2024-05-01' = {
  name: 'afw-bt-p1'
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
// private endpoint subnet, peering both ways
// ---------------------------------------------------------------------------
resource spokeRouteTable 'Microsoft.Network/routeTables@2024-05-01' = {
  name: 'rt-bt-spoke-egress'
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
        // Private subnet (no default outbound access) - verified in the lab.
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
        // Private endpoints live in their own subnet, never the integration subnet.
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
// App Service: B1 Linux plan, Web App with system-assigned managed identity
// ---------------------------------------------------------------------------
resource plan 'Microsoft.Web/serverfarms@2024-04-01' = {
  name: 'asp-bt-p1'
  location: location
  kind: 'linux'
  sku: { name: 'B1', tier: 'Basic', capacity: 1 }
  properties: { reserved: true }
}

resource webApp 'Microsoft.Web/sites@2025-03-01' = {
  name: webAppName
  location: location
  kind: 'app,linux'
  identity: { type: 'SystemAssigned' }
  properties: {
    serverFarmId: plan.id
    httpsOnly: true
    // P1 requires this to be Disabled. Approving the Front Door Private Link
    // connection does NOT set it automatically (verified live).
    publicNetworkAccess: 'Disabled'
    virtualNetworkSubnetId: spokeVnet.properties.subnets[0].id
    // Route All: send all outbound traffic from the app into the VNet
    // (siteConfig.vnetRouteAllEnabled below is the verified setting).
    outboundVnetRouting: {
      applicationTraffic: true
      allTraffic: true
    }
    keyVaultReferenceIdentity: 'SystemAssigned'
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

// ---------------------------------------------------------------------------
// Backend: Key Vault, private DNS zone, private endpoint
// ---------------------------------------------------------------------------
resource keyVault 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: keyVaultName
  location: location
  properties: {
    tenantId: subscription().tenantId
    sku: { family: 'A', name: 'standard' }
    enableRbacAuthorization: true
    enableSoftDelete: true
    softDeleteRetentionInDays: 90
    publicNetworkAccess: 'Disabled'
    networkAcls: {
      defaultAction: 'Deny'
      bypass: 'AzureServices'
    }
  }
}

resource kvDnsZone 'Microsoft.Network/privateDnsZones@2024-06-01' = {
  name: 'privatelink.vaultcore.azure.net'
  location: 'global'
}

resource kvDnsLink 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2024-06-01' = {
  parent: kvDnsZone
  name: 'link-kv-spoke'
  location: 'global'
  properties: {
    registrationEnabled: false
    virtualNetwork: { id: spokeVnet.id }
  }
}

resource kvPrivateEndpoint 'Microsoft.Network/privateEndpoints@2024-05-01' = {
  name: 'pe-kv-bt-p1'
  location: location
  properties: {
    subnet: { id: spokeVnet.properties.subnets[1].id }
    privateLinkServiceConnections: [
      {
        name: 'conn-kv-bt-p1'
        properties: {
          privateLinkServiceId: keyVault.id
          groupIds: ['vault']
        }
      }
    ]
  }
}

resource kvDnsZoneGroup 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2024-05-01' = {
  parent: kvPrivateEndpoint
  name: 'dzg-kv'
  properties: {
    privateDnsZoneConfigs: [
      { name: 'vault', properties: { privateDnsZoneId: kvDnsZone.id } }
    ]
  }
}

resource kvSecretsUser 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (assignKeyVaultRole) {
  name: guid(keyVault.id, webApp.id, keyVaultSecretsUserRoleId)
  scope: keyVault
  properties: {
    roleDefinitionId: keyVaultSecretsUserRoleId
    principalId: webApp.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

// ---------------------------------------------------------------------------
// Edge: Azure Front Door Premium, endpoint, origin group, Private Link origin,
// route, WAF policy, security policy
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
  name: 'og-webapp'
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
  name: 'orig-webapp'
  properties: {
    // Always set the origin host header explicitly. Left blank, the incoming
    // custom domain is forwarded and routing breaks unless it is bound on the app.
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
      requestMessage: 'BastionTrust P1 - approve this Front Door Private Link connection'
    }
  }
}

resource route 'Microsoft.Cdn/profiles/afdEndpoints/routes@2024-09-01' = {
  parent: frontDoorEndpoint
  name: 'route-default'
  dependsOn: [origin]
  properties: {
    originGroup: { id: originGroup.id }
    supportedProtocols: ['Https']
    patternsToMatch: ['/*']
    forwardingProtocol: 'HttpsOnly'
    httpsRedirect: 'Enabled'
    linkToDefaultDomain: 'Enabled'
    enabledState: 'Enabled'
  }
}

resource wafPolicy 'Microsoft.Network/FrontDoorWebApplicationFirewallPolicies@2024-02-01' = {
  name: wafPolicyName
  location: 'global'
  sku: { name: 'Premium_AzureFrontDoor' }
  properties: {
    policySettings: {
      enabledState: 'Enabled'
      // DRS defaults to Detection. P1 requires Prevention in production.
      mode: 'Prevention'
      requestBodyCheck: 'Enabled'
    }
    managedRules: {
      managedRuleSets: [
        {
          ruleSetType: 'Microsoft_DefaultRuleSet'
          ruleSetVersion: '2.2'
          ruleSetAction: 'Block'
          ruleGroupOverrides: []
          exclusions: []
        }
        {
          ruleSetType: 'Microsoft_BotManagerRuleSet'
          ruleSetVersion: '1.1'
          ruleSetAction: 'Block'
          ruleGroupOverrides: []
          exclusions: []
        }
      ]
    }
  }
}

resource securityPolicy 'Microsoft.Cdn/profiles/securityPolicies@2024-09-01' = {
  parent: frontDoor
  name: 'sp-waf-p1'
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
// Outputs
// ---------------------------------------------------------------------------
output frontDoorEndpointHostName string = frontDoorEndpoint.properties.hostName
output webAppDefaultHostName string = webApp.properties.defaultHostName
output firewallPrivateIpAddress string = firewallPrivateIp
output webAppManagedIdentityPrincipalId string = webApp.identity.principalId
output postDeployStep string = 'Approve the pending Front Door private endpoint connection on the Web App (Networking > Private endpoints), then confirm Public network access is Disabled.'
