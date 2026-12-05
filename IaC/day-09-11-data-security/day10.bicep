// Day 10 - Key Vault lifecycle, RBAC separation, rotation policy, diagnostics, private endpoint, workload identity
// Bicep replay of labs/guided/day-10-guided.md. Creates its OWN vault in its own RG; the Day 10 vault is never touched.
// Teardown: az group delete -n rg-sc500-d10-bicep-cc --yes   (the vault then sits soft-deleted for 7 days; purge protection blocks purging)
targetScope = 'subscription'

param location string = 'canadacentral'
param resourceGroupName string = 'rg-sc500-d10-bicep-cc'

@minLength(3)
@maxLength(8)
param suffix string

@description('Purge protection cannot be turned off once on. The vault name stays reserved for softDeleteRetentionInDays after delete.')
param enablePurgeProtection bool = true

@minValue(7)
@maxValue(90)
param softDeleteRetentionInDays int = 7

@description('Object IDs for the separated data roles (keys: secretsOfficer, cryptoOfficer, certificatesOfficer, metadataReader). Empty value = skip that role.')
param roleHolders object = {
  secretsOfficer: ''
  cryptoOfficer: ''
  certificatesOfficer: ''
  metadataReader: ''
}

@description('Public IPv4 addresses allowed through the vault firewall while you test. Empty + private endpoint = private-only.')
param allowedIps array = []

param workspaceResourceId string = ''

@description('COST SWITCH (~US$0.01/h): private endpoint + replay Private DNS zone in a replay VNet.')
param deployPrivateEndpoint bool = false

@description('COST SWITCH (~US$0.01/h): B2ats_v2 probe VM with a managed identity that may read ONE secret.')
param deployProbeVm bool = false

@description('Do not set. Used only to stamp the secret expiry 30 days out.')
param baseTime string = utcNow()

@secure()
@description('Synthetic value. Never a real credential.')
param syntheticSecretValue string = 'synthetic-not-real-${newGuid()}'

var tags = {
  project: 'sc500'
  day: '10'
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
  name: 'd10-network'
  params: {
    location: location
    tags: tags
    vnetName: 'vnet-sc500-d10-bicep'
  }
}

module probe 'modules/probe-vm.bicep' = if (deployProbeVm) {
  scope: rg
  name: 'd10-probe'
  params: {
    location: location
    tags: tags
    vmName: 'vm-sc500-probe-d10'
    subnetId: network!.outputs.probeSubnetId
  }
}

module kv 'modules/keyvault.bicep' = {
  scope: rg
  name: 'd10-keyvault'
  params: {
    location: location
    tags: tags
    vaultName: 'kv-sc500-d10-${suffix}'
    enablePurgeProtection: enablePurgeProtection
    softDeleteRetentionInDays: softDeleteRetentionInDays
    roleHolders: roleHolders
    allowedIps: allowedIps
    privateOnly: deployPrivateEndpoint && empty(allowedIps)
    workspaceResourceId: workspaceResourceId
    secretExpiryEpoch: dateTimeToEpoch(dateTimeAdd(baseTime, 'P30D'))
    syntheticSecretValue: syntheticSecretValue
    workloadPrincipalId: deployProbeVm ? probe!.outputs.principalId : ''
  }
}

module pe 'modules/private-endpoint.bicep' = if (deployPrivateEndpoint) {
  scope: rg
  name: 'd10-pe'
  params: {
    location: location
    tags: tags
    name: 'pe-kv-sc500-d10-${suffix}-vault'
    subnetId: network!.outputs.peSubnetId
    targetResourceId: kv.outputs.vaultId
    groupId: 'vault'
    zoneName: 'privatelink.vaultcore.azure.net'
    vnetId: network!.outputs.vnetId
  }
}

output resourceGroup string = rg.name
output vaultName string = kv.outputs.vaultName
output probeVmName string = deployProbeVm ? probe!.outputs.vmName : ''
