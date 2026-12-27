using './main.bicep'

// Example parameters for a West US 2 deployment (the region used by the live lab).
// Change the globally unique names before deploying.
param location = 'westus2'
param webAppName = 'app-bt-p6-demo'
param frontDoorProfileName = 'afd-bt-p6-demo'
param frontDoorEndpointName = 'ep-bt-p6-demo'
param wafPolicyName = 'wafbtp6demo'
param botName = 'bot-bt-p6-demo'
param botIdentityName = 'id-bt-p6-bot'
