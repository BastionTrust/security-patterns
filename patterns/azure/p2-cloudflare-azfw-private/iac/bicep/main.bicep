
targetScope = 'resourceGroup'

@description('Azure region for the Pattern P2 lab resources.')
param location string = 'eastus'

@description('Virtual network name.')
param vnetName string = 'vnet-bt-p2-lab'

@description('Log Analytics workspace name.')
param logAnalyticsName string = 'law-bt-p2-lab'

@description('Cloudflare IPv4 IP group name.')
param ipGroupName string = 'ipg-cloudflare-ipv4'

@description('Azure Firewall policy name.')
param firewallPolicyName string = 'afwp-bt-p2-lab'

@description('Azure Firewall name.')
param firewallName string = 'afw-bt-p2-lab'

@description('Firewall data public IP name.')
param firewallDataPipName string = 'pip-azfw-data'

@description('Firewall management public IP name.')
param firewallMgmtPipName string = 'pip-azfw-mgmt'

@description('App Service plan name.')
param appServicePlanName string = 'asp-bt-p2-lab'

@description('Linux web app name. The live lab suffix is included.')
param webAppName string = 'app-bt-p2-lab-mvzv'

@description('Private endpoint name.')
param privateEndpointName string = 'pe-app-bt-p2-lab'

@description('Private DNS zone used by the App Service private endpoint.')
param privateDnsZoneName string = 'privatelink.azurewebsites.net'

@description('Cloudflare published IPv4 prefixes allowed to reach the firewall DNAT listener.')
param cloudflareIpv4Prefixes array = [
  '173.245.48.0/20'
  '103.21.244.0/22'
  '103.22.200.0/22'
  '103.31.4.0/22'
  '141.101.64.0/18'
  '108.162.192.0/18'
  '190.93.240.0/20'
  '188.114.96.0/20'
  '197.234.240.0/22'
  '198.41.128.0/17'
  '162.158.0.0/15'
  '104.16.0.0/13'
  '104.24.0.0/14'
  '172.64.0.0/13'
  '131.0.72.0/22'
]

resource logAnalytics 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: logAnalyticsName
  location: location
  properties: {
    sku: {
      name: 'PerGB2018'
    }
    retentionInDays: 30
  }
}

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: vnetName
  location: location
  properties: {
    addressSpace: {
      addressPrefixes: [
        '10.20.0.0/16'
      ]
    }
    subnets: [
      {
        name: 'AzureFirewallSubnet'
        properties: {
          addressPrefix: '10.20.1.0/26'
        }
      }
      {
        name: 'AzureFirewallManagementSubnet'
        properties: {
          addressPrefix: '10.20.2.0/26'
        }
      }
      {
        name: 'snet-private-endpoints'
        properties: {
          addressPrefix: '10.20.3.0/24'
          privateEndpointNetworkPolicies: 'Disabled'
        }
      }
      {
        name: 'snet-test-client'
        properties: {
          addressPrefix: '10.20.4.0/24'
        }
      }
    ]
  }
}

resource ipGroup 'Microsoft.Network/ipGroups@2024-05-01' = {
  name: ipGroupName
  location: location
  properties: {
    ipAddresses: cloudflareIpv4Prefixes
  }
}

resource dataPip 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
  name: firewallDataPipName
  location: location
  sku: {
    name: 'Standard'
    tier: 'Regional'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
    publicIPAddressVersion: 'IPv4'
  }
}

resource mgmtPip 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
  name: firewallMgmtPipName
  location: location
  sku: {
    name: 'Standard'
    tier: 'Regional'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
    publicIPAddressVersion: 'IPv4'
  }
}

resource firewallPolicy 'Microsoft.Network/firewallPolicies@2024-05-01' = {
  name: firewallPolicyName
  location: location
  properties: {
    sku: {
      tier: 'Basic'
    }
    threatIntelMode: 'Alert'
  }
}

resource dnatRules 'Microsoft.Network/firewallPolicies/ruleCollectionGroups@2024-05-01' = {
  parent: firewallPolicy
  name: 'DefaultDnatRuleCollectionGroup'
  properties: {
    priority: 100
    ruleCollections: [
      {
        ruleCollectionType: 'FirewallPolicyNatRuleCollection'
        name: 'dnat-cloudflare-to-pe'
        priority: 100
        action: {
          type: 'Dnat'
        }
        rules: [
          {
            ruleType: 'NatRule'
            name: 'dnat-cloudflare-https-to-pe'
            ipProtocols: [
              'TCP'
            ]
            sourceIpGroups: [
              ipGroup.id
            ]
            destinationAddresses: [
              dataPip.properties.ipAddress
            ]
            destinationPorts: [
              '443'
            ]
            translatedAddress: '10.20.3.4'
            translatedPort: '443'
          }
        ]
      }
    ]
  }
}

resource firewall 'Microsoft.Network/azureFirewalls@2024-05-01' = {
  name: firewallName
  location: location
  dependsOn: [
    dnatRules
  ]
  properties: {
    sku: {
      name: 'AZFW_VNet'
      tier: 'Basic'
    }
    threatIntelMode: 'Alert'
    firewallPolicy: {
      id: firewallPolicy.id
    }
    ipConfigurations: [
      {
        name: 'data-ipconfig'
        properties: {
          subnet: {
            id: '${vnet.id}/subnets/AzureFirewallSubnet'
          }
          publicIPAddress: {
            id: dataPip.id
          }
        }
      }
    ]
    managementIpConfiguration: {
      name: 'mgmt-ipconfig'
      properties: {
        subnet: {
          id: '${vnet.id}/subnets/AzureFirewallManagementSubnet'
        }
        publicIPAddress: {
          id: mgmtPip.id
        }
      }
    }
  }
}

resource plan 'Microsoft.Web/serverfarms@2023-12-01' = {
  name: appServicePlanName
  location: location
  kind: 'linux'
  sku: {
    name: 'B1'
    tier: 'Basic'
    capacity: 1
  }
  properties: {
    reserved: true
  }
}

resource webApp 'Microsoft.Web/sites@2023-12-01' = {
  name: webAppName
  location: location
  kind: 'app,linux'
  properties: {
    serverFarmId: plan.id
    httpsOnly: true
    publicNetworkAccess: 'Disabled'
    clientCertEnabled: true
    clientCertMode: 'Required'
    siteConfig: {
      linuxFxVersion: 'PYTHON|3.12'
      minTlsVersion: '1.2'
      ftpsState: 'FtpsOnly'
      http20Enabled: false
    }
  }
}

resource privateDns 'Microsoft.Network/privateDnsZones@2024-06-01' = {
  name: privateDnsZoneName
  location: 'global'
}

resource privateDnsLink 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2024-06-01' = {
  parent: privateDns
  name: 'link-vnet-bt-p2-lab'
  location: 'global'
  properties: {
    registrationEnabled: false
    virtualNetwork: {
      id: vnet.id
    }
  }
}

resource privateEndpoint 'Microsoft.Network/privateEndpoints@2024-05-01' = {
  name: privateEndpointName
  location: location
  properties: {
    subnet: {
      id: '${vnet.id}/subnets/snet-private-endpoints'
    }
    privateLinkServiceConnections: [
      {
        name: 'conn-app-bt-p2-lab'
        properties: {
          privateLinkServiceId: webApp.id
          groupIds: [
            'sites'
          ]
        }
      }
    ]
  }
}

resource privateEndpointDns 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2024-05-01' = {
  parent: privateEndpoint
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'privatelink-azurewebsites-net'
        properties: {
          privateDnsZoneId: privateDns.id
        }
      }
    ]
  }
}

resource firewallDiagnostics 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'diag-afw-bt-p2-lab'
  scope: firewall
  properties: {
    workspaceId: logAnalytics.id
    logs: [
      {
        categoryGroup: 'allLogs'
        enabled: true
      }
    ]
    metrics: [
      {
        category: 'AllMetrics'
        enabled: true
      }
    ]
  }
}

resource appDiagnostics 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'diag-app-bt-p2-lab'
  scope: webApp
  properties: {
    workspaceId: logAnalytics.id
    logs: [
      {
        category: 'AppServiceHTTPLogs'
        enabled: true
      }
      {
        category: 'AppServiceConsoleLogs'
        enabled: true
      }
      {
        category: 'AppServiceAppLogs'
        enabled: true
      }
    ]
  }
}

output firewallDataPublicIp string = dataPip.properties.ipAddress
output webAppName string = webApp.name
output privateEndpointName string = privateEndpoint.name
output logAnalyticsName string = logAnalytics.name
