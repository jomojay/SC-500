// Day 8 Bicep replay: private-only Blob storage reached through a private endpoint and Private DNS.
// Own resource group and VNet (10.123.0.0/16), so it never touches the live storage account or zones.
targetScope = 'subscription'

@description('Region for every resource.')
param location string = 'canadacentral'

@description('Replay resource group. Delete it in the same session.')
param resourceGroupName string = 'rg-sc500-d08-bicep-cc'

@description('Disabled = private endpoint only (the end state of the lab). Enabled = public endpoint also reachable (the starting state).')
@allowed([
  'Enabled'
  'Disabled'
])
param publicNetworkAccess string = 'Disabled'

@description('false = leave the Private DNS zone unlinked, to replay the "resolves to public IP" failure exercise.')
param linkDnsZone bool = true

@description('Cost switch. true = one B2ats_v2 test VM (about US$0.011/hour) with a managed identity that can write to the container.')
param deployTestVm bool = false

@description('SSH public key for the test VM. Required only when deployTestVm is true.')
param adminPublicKey string = ''

var tags = {
  project: 'sc500'
  day: '08'
  lifetime: 'delete-same-session'
}

resource rg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: resourceGroupName
  location: location
  tags: tags
}

module network 'modules/network.bicep' = {
  name: 'd08-network'
  scope: rg
  params: {
    location: location
    tags: tags
  }
}

module storage 'modules/storage-private.bicep' = {
  name: 'd08-storage'
  scope: rg
  params: {
    location: location
    tags: tags
    vnetId: network.outputs.vnetId
    privateEndpointSubnetId: network.outputs.privateEndpointSubnetId
    publicNetworkAccess: publicNetworkAccess
    linkDnsZone: linkDnsZone
  }
}

module vm 'modules/test-vm.bicep' = if (deployTestVm) {
  name: 'd08-vm'
  scope: rg
  params: {
    location: location
    tags: tags
    vmName: 'vm-sc500-pe-bicep'
    subnetId: network.outputs.workloadSubnetId
    adminPublicKey: adminPublicKey
  }
}

module blobRole 'modules/container-role.bicep' = if (deployTestVm) {
  name: 'd08-blob-role'
  scope: rg
  params: {
    storageAccountName: storage.outputs.storageAccountName
    containerName: storage.outputs.containerName
    principalId: vm!.outputs.principalId
  }
}

output resourceGroup string = rg.name
output storageAccountName string = storage.outputs.storageAccountName
output blobHost string = storage.outputs.blobHost
output privateEndpointName string = storage.outputs.privateEndpointName
output testVm string = deployTestVm ? 'vm-sc500-pe-bicep' : 'not deployed'
