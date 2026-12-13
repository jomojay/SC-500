// Day 13 - Secure application platform services (Bicep replay of the portal lab)
// Deploys into a SEPARATE resource group so it never overwrites the portal build.
// Teardown: az group delete -n rg-sc500-app-bicep-cc --yes --no-wait
targetScope = 'subscription'

@description('Region for every Day 13 resource.')
param location string = 'canadacentral'

@description('Region for the App Service plan/Web App. Free-credit subscriptions often have 0 App Service quota in Canada Central; Canada East works and keeps data in Canada.')
param appServiceLocation string = 'canadaeast'

@description('Resource group created for the Bicep replay. Delete it when done.')
param resourceGroupName string = 'rg-sc500-app-bicep-cc'

@description('Client (application) ID of the Pathfinder-Case-API app registration from Day 4.')
param apiClientId string

@description('Client app IDs allowed to call the API. Default = Azure CLI, so you can test with az account get-access-token.')
param allowedClientAppIds array = [
  '04b07795-8ddb-461a-bbee-02f9e1bf7b46'
]

@description('Existing Day 10 Key Vault name (Azure RBAC permission model).')
param keyVaultName string

@description('Resource group of the Day 10 Key Vault.')
param keyVaultResourceGroup string = 'rg-sc500-data-cc'

@description('Name of the synthetic secret in the Key Vault.')
param secretName string = 'pathfinder-synthetic-config'

@description('Resource ID of the security Log Analytics workspace (law-sc500-sec-cc).')
param workspaceResourceId string

@description('Deploy Application Gateway WAF_v2. COSTS ~USD 0.50/hour. Set true only for the timed WAF test, then delete.')
param deployWaf bool = false

@allowed([
  'Detection'
  'Prevention'
])
param wafMode string = 'Detection'

@description('Public IPs/CIDRs allowed to call the Logic App trigger (your current IP, e.g. 203.0.113.10/32).')
param logicAppAllowedCallerIps array = []

@description('Deploy ACR + Container Apps environment (ACR Basic ~USD 0.17/day).')
param deployContainerPlatform bool = false

@description('Image in the ACR to run, e.g. pathfinder/hello:v1. Leave empty on the first run, import the image, then redeploy.')
param containerImage string = ''

var tags = {
  project: 'sc500'
  day: '13'
  lifetime: 'delete-same-session'
  deployedBy: 'bicep'
}
var suffix = take(uniqueString(subscription().id, resourceGroupName), 6)

resource rg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: resourceGroupName
  location: location
  tags: tags
}

module network 'modules/network.bicep' = if (deployWaf) {
  scope: rg
  name: 'd13-network'
  params: {
    location: location
    tags: tags
    suffix: suffix
  }
}

module web 'modules/webapp.bicep' = {
  scope: rg
  name: 'd13-webapp'
  params: {
    location: appServiceLocation
    tags: tags
    suffix: suffix
    apiClientId: apiClientId
    allowedClientAppIds: allowedClientAppIds
    keyVaultName: keyVaultName
    secretName: secretName
    workspaceResourceId: workspaceResourceId
    appGwSubnetId: deployWaf ? network!.outputs.appGwSubnetId : ''
    appGwPublicIp: deployWaf ? network!.outputs.publicIpAddress : ''
  }
}

module kvRole 'modules/kv-secret-reader.bicep' = {
  scope: resourceGroup(keyVaultResourceGroup)
  name: 'd13-kv-role'
  params: {
    keyVaultName: keyVaultName
    secretName: secretName
    principalId: web.outputs.principalId
  }
}

module func 'modules/function.bicep' = {
  scope: rg
  name: 'd13-function'
  params: {
    location: location
    tags: tags
    suffix: suffix
    apiClientId: apiClientId
    allowedClientAppIds: allowedClientAppIds
    workspaceResourceId: workspaceResourceId
  }
}

module logic 'modules/logicapp.bicep' = {
  scope: rg
  name: 'd13-logicapp'
  params: {
    location: location
    tags: tags
    storageAccountName: func.outputs.storageAccountName
    allowedCallerIps: logicAppAllowedCallerIps
    workspaceResourceId: workspaceResourceId
  }
}

module waf 'modules/waf.bicep' = if (deployWaf) {
  scope: rg
  name: 'd13-waf'
  params: {
    location: location
    tags: tags
    suffix: suffix
    subnetId: network!.outputs.appGwSubnetId
    publicIpId: network!.outputs.publicIpId
    backendFqdn: web.outputs.defaultHostName
    wafMode: wafMode
    workspaceResourceId: workspaceResourceId
  }
}

module containers 'modules/containerapp.bicep' = if (deployContainerPlatform) {
  scope: rg
  name: 'd13-containers'
  params: {
    location: location
    tags: tags
    suffix: suffix
    containerImage: containerImage
    workspaceResourceId: workspaceResourceId
  }
}

output webAppUrl string = 'https://${web.outputs.defaultHostName}'
output functionAppName string = func.outputs.functionAppName
output storageAccountName string = func.outputs.storageAccountName
output logicAppName string = logic.outputs.logicAppName
output wafPublicIp string = deployWaf ? network!.outputs.publicIpAddress : 'not deployed'
output acrName string = deployContainerPlatform ? containers!.outputs.acrName : 'not deployed'
output containerAppUrl string = deployContainerPlatform ? containers!.outputs.appUrl : 'not deployed'
