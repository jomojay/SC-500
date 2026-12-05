// Day 11 - Azure SQL: Entra-only admin, TLS 1.2, free serverless DB, auditing to Log Analytics, TDE, private endpoint
// Bicep replay of labs/guided/day-11-guided.md. Own RG, own server; the Day 11 server is never touched.
// Contained users, grants, sample rows and Always Encrypted are T-SQL / client-side: see sql/day11-setup.sql.
// Teardown: az group delete -n rg-sc500-d11-bicep-cc --yes --no-wait
targetScope = 'subscription'

param location string = 'canadacentral'
param resourceGroupName string = 'rg-sc500-d11-bicep-cc'

@minLength(3)
@maxLength(8)
param suffix string

@description('Display name of the Entra admin (a group is best, e.g. GRP-Cloud-SecOps, or your admin UPN).')
param entraAdminLogin string

@description('Object ID of that user or group.')
param entraAdminObjectId string

@allowed([
  'Group'
  'User'
])
param entraAdminType string = 'Group'

@description('Public IPv4 addresses allowed through the SQL firewall while you test. Empty + private endpoint = private-only.')
param allowedIps array = []

param workspaceResourceId string = ''

@description('Use the Azure SQL Database free offer (100k vCore-s/month per DB, up to 10 per subscription). Pauses when exhausted.')
param useFreeOffer bool = true

@description('COST SWITCH (~US$0.01/h): private endpoint + replay zone privatelink.database.windows.net.')
param deployPrivateEndpoint bool = false

@description('COST SWITCH (~US$0.01/h): B2ats_v2 probe VM (managed identity) for in-VNet sqlcmd tests.')
param deployProbeVm bool = false

var tags = {
  project: 'sc500'
  day: '11'
  lifetime: 'delete-after-replay'
  deployedBy: 'bicep'
}
var needVnet = deployPrivateEndpoint || deployProbeVm

resource rg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: resourceGroupName
  location: location
  tags: tags
}

module network 'modules/network.bicep' = if (needVnet) {
  scope: rg
  name: 'd11-network'
  params: {
    location: location
    tags: tags
    vnetName: 'vnet-sc500-d11-bicep'
  }
}

module probe 'modules/probe-vm.bicep' = if (deployProbeVm) {
  scope: rg
  name: 'd11-probe'
  params: {
    location: location
    tags: tags
    vmName: 'vm-sc500-probe-d11'
    subnetId: network!.outputs.probeSubnetId
  }
}

module sql 'modules/sql.bicep' = {
  scope: rg
  name: 'd11-sql'
  params: {
    location: location
    tags: tags
    serverName: 'sql-sc500-d11-${suffix}'
    databaseName: 'sqldb-pathfinder'
    entraAdminLogin: entraAdminLogin
    entraAdminObjectId: entraAdminObjectId
    entraAdminType: entraAdminType
    allowedIps: allowedIps
    privateOnly: deployPrivateEndpoint && empty(allowedIps)
    workspaceResourceId: workspaceResourceId
    useFreeOffer: useFreeOffer
  }
}

module pe 'modules/private-endpoint.bicep' = if (deployPrivateEndpoint) {
  scope: rg
  name: 'd11-pe'
  params: {
    location: location
    tags: tags
    name: 'pe-sql-sc500-d11-${suffix}-sql'
    subnetId: network!.outputs.peSubnetId
    targetResourceId: sql.outputs.serverId
    groupId: 'sqlServer'
    zoneName: 'privatelink${environment().suffixes.sqlServerHostname}'
    vnetId: network!.outputs.vnetId
  }
}

output resourceGroup string = rg.name
output serverFqdn string = sql.outputs.serverFqdn
output databaseName string = sql.outputs.databaseName
output probeVmName string = deployProbeVm ? probe!.outputs.vmName : ''
