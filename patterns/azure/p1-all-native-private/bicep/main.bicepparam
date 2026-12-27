using './main.bicep'

// Example parameters for a West US 2 deployment (the region used by the live lab).
// Change the globally unique names before deploying.
param location = 'westus2'
param webAppName = 'app-bt-p1-demo'
param keyVaultName = 'kv-bt-p1-demo'
param frontDoorProfileName = 'afd-bt-p1-demo'
param frontDoorEndpointName = 'ep-bt-p1-demo'
param wafPolicyName = 'wafbtp1demo'
