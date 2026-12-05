// Day 7 Bicep replay: ASG-based NSG rules on an isolated copy of the app subnet.
// Own resource group and VNet (10.121.0.0/16), so it never touches the live nsg-app in rg-sc500-core-cc.
targetScope = 'subscription'

@description('Region for every resource.')
param location string = 'canadacentral'

@description('Replay resource group. Delete it in the same session.')
param resourceGroupName string = 'rg-sc500-d07-bicep-cc'

@description('Cost switch. false = network objects only (US$0). true = two B2ats_v2 test VMs (about US$0.03/hour together).')
param deployTestVms bool = false

@description('SSH public key for the test VMs. Required only when deployTestVms is true. A public key is not a secret.')
param adminPublicKey string = ''

@description('Port the API tier listens on and the web tier is allowed to reach.')
param apiPort int = 8443

@description('A second listener on the API VM that the NSG must block (proves the rule, not a missing listener, is what fails).')
param unapprovedPort int = 8080

var tags = {
  project: 'sc500'
  day: '07'
  lifetime: 'delete-same-session'
}

resource rg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: resourceGroupName
  location: location
  tags: tags
}

module network 'modules/network.bicep' = {
  name: 'd07-network'
  scope: rg
  params: {
    location: location
    tags: tags
    apiPort: apiPort
  }
}

module web 'modules/test-vm.bicep' = if (deployTestVms) {
  name: 'd07-vm-web'
  scope: rg
  params: {
    location: location
    tags: tags
    vmName: 'vm-sc500-web-bicep'
    subnetId: network.outputs.subnetId
    asgId: network.outputs.webAsgId
    adminPublicKey: adminPublicKey
    listenPorts: []
  }
}

module api 'modules/test-vm.bicep' = if (deployTestVms) {
  name: 'd07-vm-api'
  scope: rg
  params: {
    location: location
    tags: tags
    vmName: 'vm-sc500-api-bicep'
    subnetId: network.outputs.subnetId
    asgId: network.outputs.apiAsgId
    adminPublicKey: adminPublicKey
    listenPorts: [
      apiPort
      unapprovedPort
    ]
  }
}

output resourceGroup string = rg.name
output nsgName string = network.outputs.nsgName
output webPrivateIp string = deployTestVms ? web!.outputs.privateIp : 'not deployed'
output apiPrivateIp string = deployTestVms ? api!.outputs.privateIp : 'not deployed'
