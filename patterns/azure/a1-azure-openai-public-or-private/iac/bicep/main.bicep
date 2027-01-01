// BastionTrust AI Pattern A1 - Private AI App - Bicep
// Reflects the deployed private/locked-down state (West US 3).
// DEFAULT model resource = MICROSOFT FOUNDRY (kind AIServices, project management on, project proj-a1).
// Set modelKind=classic to deploy the classic Azure OpenAI resource (kind OpenAI) instead.
// Firewall is STANDARD + DNS proxy (Basic cannot be upgraded in place), plus the Azure DNS security policy.
// LAB-ONLY attack tooling (/internal/exec, LAB_EXEC_TOKEN, COLLECTOR_URL, lab_stealer.py) is deliberately
// NOT declared here. Production fronts the app with a WAF (Front Door / App Gateway) + access restrictions.
// NOTE: App code deploy (zip), the model deployment's propagation retries, and
// the ~24h MI token-cache behaviour are handled by rebuild.sh, not Bicep.
// Deploy:  az deployment group create -g rg-bt-a1-private-ai -f main.bicep
@description('Location')
param location string = 'westus3'
@description('Unique suffix')
param sfx string = 'demo01'
// foundry = Microsoft Foundry resource (default); classic = Azure OpenAI resource
@allowed([ 'foundry', 'classic' ])
param modelKind string = 'foundry' // foundry = Microsoft Foundry resource (default); classic = Azure OpenAI resource
var isFoundry = modelKind == 'foundry'
var aiName = isFoundry ? 'bt-a1-foundry-${sfx}' : 'bt-a1-aoai-${sfx}'
var peName = isFoundry ? 'pe-foundry' : 'pe-aoai'
var appName = 'app-bt-a1-${sfx}'
var rcvName = 'rcv-bt-a1-${sfx}'
var lawName = 'law-bt-a1-${sfx}'

resource law 'Microsoft.OperationalInsights/workspaces@2022-10-01' = {
  name: lawName
  location: location
  properties: { retentionInDays: 30, sku: { name: 'PerGB2018' } }
}

resource hub 'Microsoft.Network/virtualNetworks@2023-09-01' = {
  name: 'vnet-hub'
  location: location
  properties: {
    addressSpace: { addressPrefixes: [ '10.0.0.0/16' ] }
    subnets: [
      { name: 'AzureFirewallSubnet', properties: { addressPrefix: '10.0.1.0/26' } }
      { name: 'AzureFirewallManagementSubnet', properties: { addressPrefix: '10.0.2.0/26' } }
    ]
  }
}

resource rt 'Microsoft.Network/routeTables@2023-09-01' = {
  name: 'rt-app-egress'
  location: location
  properties: { routes: [ { name: 'to-fw', properties: {
    addressPrefix: '0.0.0.0/0', nextHopType: 'VirtualAppliance', nextHopIpAddress: fw.properties.ipConfigurations[0].properties.privateIPAddress } } ] }
}

resource spoke 'Microsoft.Network/virtualNetworks@2023-09-01' = {
  name: 'vnet-spoke'
  location: location
  properties: {
    addressSpace: { addressPrefixes: [ '10.1.0.0/16' ] }
    dhcpOptions: { dnsServers: [ fw.properties.ipConfigurations[0].properties.privateIPAddress ] }
    subnets: [
      { name: 'snet-app-integration', properties: {
          addressPrefix: '10.1.1.0/24'
          routeTable: { id: rt.id }
          delegations: [ { name: 'webapp', properties: { serviceName: 'Microsoft.Web/serverFarms' } } ] } }
      { name: 'snet-private-endpoints', properties: { addressPrefix: '10.1.2.0/24' } }
    ]
  }
}

resource peerHS 'Microsoft.Network/virtualNetworks/virtualNetworkPeerings@2023-09-01' = {
  parent: hub, name: 'hub-to-spoke'
  properties: { remoteVirtualNetwork: { id: spoke.id }, allowVirtualNetworkAccess: true }
}
resource peerSH 'Microsoft.Network/virtualNetworks/virtualNetworkPeerings@2023-09-01' = {
  parent: spoke, name: 'spoke-to-hub'
  properties: { remoteVirtualNetwork: { id: hub.id }, allowVirtualNetworkAccess: true }
}

// Model resource - keyless, public access disabled, trusted-services exception OFF (bypass None)
resource ai 'Microsoft.CognitiveServices/accounts@2025-06-01' = {
  name: aiName
  location: location
  kind: isFoundry ? 'AIServices' : 'OpenAI'
  sku: { name: 'S0' }
  identity: isFoundry ? { type: 'SystemAssigned' } : null
  properties: {
    customSubDomainName: aiName
    allowProjectManagement: isFoundry
    disableLocalAuth: true
    publicNetworkAccess: 'Disabled'
    networkAcls: { defaultAction: 'Deny', bypass: 'None' }
  }
}
resource project 'Microsoft.CognitiveServices/accounts/projects@2025-06-01' = if (isFoundry) {
  parent: ai
  name: 'proj-a1'
  location: location
  identity: { type: 'SystemAssigned' }
  properties: { displayName: 'proj-a1', description: 'BastionTrust A1 private AI app project' }
}
resource model 'Microsoft.CognitiveServices/accounts/deployments@2025-06-01' = {
  parent: ai, name: 'gpt-41-mini'
  sku: { name: 'GlobalStandard', capacity: isFoundry ? 10 : 50 }
  properties: { model: { format: 'OpenAI', name: 'gpt-4.1-mini', version: '2025-04-14' } }
}

// Private DNS zones (3 suffixes) + spoke links
var zones = [ 'privatelink.openai.azure.com', 'privatelink.cognitiveservices.azure.com', 'privatelink.services.ai.azure.com' ]
resource dns 'Microsoft.Network/privateDnsZones@2020-06-01' = [for z in zones: { name: z, location: 'global' }]
resource dnsLink 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2020-06-01' = [for (z, i) in zones: {
  parent: dns[i], name: 'link-spoke', location: 'global'
  properties: { registrationEnabled: false, virtualNetwork: { id: spoke.id } }
}]
// Hub links: required once the firewall DNS proxy resolves names from the hub context
resource dnsLinkHub 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2020-06-01' = [for (z, i) in zones: {
  parent: dns[i], name: 'link-hub', location: 'global'
  properties: { registrationEnabled: false, virtualNetwork: { id: hub.id } }
}]

// Private endpoint for the model (sub-resource / groupId 'account')
resource pe 'Microsoft.Network/privateEndpoints@2023-09-01' = {
  name: peName
  location: location
  properties: {
    subnet: { id: '${spoke.id}/subnets/snet-private-endpoints' }
    privateLinkServiceConnections: [ { name: 'aoai-conn', properties: {
      privateLinkServiceId: ai.id, groupIds: [ 'account' ] } } ]
  }
}
resource peZg 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2023-09-01' = {
  parent: pe, name: isFoundry ? 'zg-foundry' : 'zg-aoai'
  properties: { privateDnsZoneConfigs: [for (z, i) in zones: { name: replace(z, '.', '-'), properties: { privateDnsZoneId: dns[i].id } }] }
}

// Firewall STANDARD + DNS proxy (data IP config only; no management IP, unlike Basic)
resource pipData 'Microsoft.Network/publicIPAddresses@2023-09-01' = { name: 'pip-fw-data', location: location, sku: { name: 'Standard' }, properties: { publicIPAllocationMethod: 'Static' } }
resource fwpol 'Microsoft.Network/firewallPolicies@2023-09-01' = { name: 'fwpol-bt-a1', location: location, properties: { sku: { tier: 'Standard' }, dnsSettings: { enableProxy: true } } }
resource fwRcg 'Microsoft.Network/firewallPolicies/ruleCollectionGroups@2023-09-01' = {
  parent: fwpol, name: 'rcg-app'
  properties: { priority: 200, ruleCollections: [ {
    ruleCollectionType: 'FirewallPolicyFilterRuleCollection', name: 'allow-entra', priority: 200
    action: { type: 'Allow' }
    rules: [ { ruleType: 'ApplicationRule', name: 'entra-login'
      protocols: [ { protocolType: 'Https', port: 443 } ]
      sourceAddresses: [ '10.1.1.0/24' ]
      targetFqdns: [ 'login.microsoftonline.com', 'login.microsoft.com', 'login.windows.net', '*.login.microsoftonline.com', '*.login.microsoft.com' ] }
    ]
  }, {
    ruleCollectionType: 'FirewallPolicyFilterRuleCollection', name: 'allow-entra-net', priority: 210
    action: { type: 'Allow' }
    rules: [ { ruleType: 'NetworkRule', name: 'entra-net'
      ipProtocols: [ 'TCP' ], sourceAddresses: [ '10.1.1.0/24' ]
      destinationFqdns: [ 'login.microsoftonline.com', 'login.microsoft.com', 'login.windows.net' ]
      destinationPorts: [ '443' ] } ]
  } ] }
}

// Azure DNS security policy: BLOCK listed DNS-tunnel domains (blocklist) on the hub VNet
resource dl 'Microsoft.Network/dnsResolverDomainLists@2025-05-01' = {
  name: 'dl-exfil-block', location: location
  properties: { domains: [ 'example.com.', 'exfil.example.com.' ] }
}
resource dnspol 'Microsoft.Network/dnsResolverPolicies@2025-05-01' = { name: 'dnspol-bt-a1', location: location }
resource dnsrule 'Microsoft.Network/dnsResolverPolicies/dnsSecurityRules@2025-05-01' = {
  parent: dnspol, name: 'block-exfil', location: location
  properties: { priority: 100, action: { actionType: 'Block' }, dnsResolverDomainLists: [ { id: dl.id } ], dnsSecurityRuleState: 'Enabled' }
}
resource dnslink 'Microsoft.Network/dnsResolverPolicies/virtualNetworkLinks@2025-05-01' = {
  parent: dnspol, name: 'link-hub', location: location
  properties: { virtualNetwork: { id: hub.id } }
}
resource diagDns 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'diag-dnspol', scope: dnspol
  properties: { workspaceId: law.id, logs: [ { category: 'DnsResponse', enabled: true } ] }
}
resource fw 'Microsoft.Network/azureFirewalls@2023-09-01' = {
  name: 'fw-bt-a1'
  location: location
  properties: {
    sku: { name: 'AZFW_VNet', tier: 'Standard' }
    firewallPolicy: { id: fwpol.id }
    ipConfigurations: [ { name: 'fw-ipconfig', properties: {
      subnet: { id: '${hub.id}/subnets/AzureFirewallSubnet' }, publicIPAddress: { id: pipData.id } } } ]
  }
}

// App Service plan + app (keyless, VNet-integrated, route-all)
// The receiver app is the lab's fake attacker collector, kept so the lab matches what was deployed.
// It is not part of the pattern; delete the rcv resource if you do not need it.
resource plan 'Microsoft.Web/serverfarms@2023-12-01' = { name: 'plan-bt-a1', location: location, sku: { name: 'B1', tier: 'Basic' }, kind: 'linux', properties: { reserved: true } }
resource app 'Microsoft.Web/sites@2023-12-01' = {
  name: appName
  location: location
  identity: { type: 'SystemAssigned' }
  properties: {
    serverFarmId: plan.id
    virtualNetworkSubnetId: '${spoke.id}/subnets/snet-app-integration'
    siteConfig: {
      linuxFxVersion: 'PYTHON|3.12'
      appCommandLine: 'gunicorn --bind=0.0.0.0:8000 --timeout 120 app:app'
      vnetRouteAllEnabled: true
      appSettings: [
        { name: 'AZURE_OPENAI_ENDPOINT', value: 'https://${aiName}.openai.azure.com' }
        { name: 'AZURE_OPENAI_DEPLOYMENT', value: 'gpt-41-mini' }
        { name: 'AZURE_OPENAI_API_VERSION', value: '2024-10-21' }
        { name: 'AUTH_MODE', value: 'entra' }
        { name: 'AOAI_SCOPE', value: 'https://ai.azure.com/.default' }
        { name: 'WEBSITE_DNS_SERVER', value: fw.properties.ipConfigurations[0].properties.privateIPAddress }
        { name: 'WEBSITE_VNET_ROUTE_ALL', value: '1' }
      ]
    }
  }
}
// outboundVnetRouting.allTraffic is CLI-only at time of build; set via rebuild.sh after deploy.
resource rcv 'Microsoft.Web/sites@2023-12-01' = {
  name: rcvName
  location: location
  properties: { serverFarmId: plan.id, siteConfig: { linuxFxVersion: 'PYTHON|3.12', appCommandLine: 'gunicorn --bind=0.0.0.0:8000 app:app' } }
}

// Inference role for the app MI
var openAiUserRoleId = '5e0bd9bd-7b93-4f28-af87-19fc36ad61bd'
resource roleAssign 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(ai.id, app.id, openAiUserRoleId)
  scope: ai
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', openAiUserRoleId)
    principalId: app.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

// Diagnostics
resource diagAi 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: isFoundry ? 'diag-foundry' : 'diag-aoai', scope: ai
  properties: { workspaceId: law.id
    logs: [ { category: 'Audit', enabled: true }, { category: 'RequestResponse', enabled: true } ]
    metrics: [ { category: 'AllMetrics', enabled: true } ] }
}
resource diagFw 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'diag-fw', scope: fw
  properties: { workspaceId: law.id, logAnalyticsDestinationType: 'Dedicated'
    logs: [ { category: 'AZFWApplicationRule', enabled: true }, { category: 'AZFWNetworkRule', enabled: true }, { category: 'AZFWDnsQuery', enabled: true } ] }
}

output modelResourceName string = ai.name
output modelResourceKind string = ai.kind
output appEndpoint string = 'https://${aiName}.openai.azure.com'
