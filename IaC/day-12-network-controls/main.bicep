// Day 12 - Enterprise network controls (Bicep replay of the portal lab)
// Deploys into a SEPARATE resource group with its own hub and spoke (10.120/10.121), so it never touches
// the Day 6 networks in rg-sc500-core-cc.
// Cost switches default OFF. With the defaults this costs US$0 (VNets, peering, route table, AVNM objects are free).
// Teardown: see labs/guided/day-12-guided.md Part 9.4 (group delete + AVNM child objects if avnmMode = 'existing').
targetScope = 'subscription'

@description('Region for every Day 12 resource.')
param location string = 'canadacentral'

@description('Resource group created for the Bicep replay. Delete it when done.')
param resourceGroupName string = 'rg-sc500-net-bicep-cc'

@description('''How to build the Virtual Network Manager objects.
existing = add a network group + security admin config to your Day 12 portal manager (Azure allows only ONE manager with
           security admin per subscription scope, so a second one would fail).
new      = create a new manager in the replay RG (only if you never built one in the portal, or deleted it).
none     = skip AVNM.
Creating objects is free. Nothing is enforced (or billed) until you commit the configuration (guide 9.3).''')
@allowed([
  'existing'
  'new'
  'none'
])
param avnmMode string = 'existing'

@description('avnmMode = existing: name of your Day 12 portal network manager.')
param existingNetworkManagerName string = 'avnm-sc500-cc'

@description('avnmMode = existing: resource group of your Day 12 portal network manager.')
param existingNetworkManagerResourceGroup string = 'rg-sc500-core-cc'

@description('COST SWITCH. Azure Firewall Basic + 2 Standard public IPs (about US$0.41/hour in Canada Central). Delete within the hour.')
param deployFirewall bool = false

@description('COST SWITCH. ACI test client (1 vCPU / 1 GiB, about US$0.06/hour) that curls allowed/denied destinations every 30 s. Needs deployFirewall = true.')
param deployTestClient bool = false

@description('Optional. Resource ID of law-sc500-sec-cc. Empty = no firewall diagnostics.')
param workspaceResourceId string = ''

var tags = {
  project: 'sc500'
  day: '12'
  lifetime: 'delete-same-session'
  deployedBy: 'bicep'
}

// Fixed address plan for the replay (does not overlap Day 6: 10.20/10.21/10.22).
var hubPrefix = '10.120.0.0/16'
var firewallSubnetPrefix = '10.120.0.0/26'
var firewallMgmtSubnetPrefix = '10.120.0.64/26'
var spokePrefix = '10.121.0.0/16'
var testSubnetPrefix = '10.121.6.0/27'
// Azure gives the firewall the first usable address of AzureFirewallSubnet (.4). The output firewallPrivateIp proves it.
var firewallPrivateIp = '10.120.0.4'

resource rg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: resourceGroupName
  location: location
  tags: tags
}

module network 'modules/network.bicep' = {
  scope: rg
  name: 'd12-network'
  params: {
    location: location
    tags: tags
    hubPrefix: hubPrefix
    firewallSubnetPrefix: firewallSubnetPrefix
    firewallMgmtSubnetPrefix: firewallMgmtSubnetPrefix
    spokePrefix: spokePrefix
    testSubnetPrefix: testSubnetPrefix
    defaultRouteNextHop: deployFirewall ? firewallPrivateIp : ''
  }
}

module avnmNew 'modules/avnm.bicep' = if (avnmMode == 'new') {
  scope: rg
  name: 'd12-avnm-new'
  params: {
    location: location
    tags: tags
    createNetworkManager: true
    networkManagerName: 'avnm-sc500-bicep-cc'
    memberVnetIds: [
      network.outputs.hubVnetId
      network.outputs.spokeVnetId
    ]
  }
}

module avnmExisting 'modules/avnm.bicep' = if (avnmMode == 'existing') {
  scope: resourceGroup(existingNetworkManagerResourceGroup)
  name: 'd12-avnm-existing'
  params: {
    location: location
    tags: tags
    createNetworkManager: false
    networkManagerName: existingNetworkManagerName
    memberVnetIds: [
      network.outputs.hubVnetId
      network.outputs.spokeVnetId
    ]
  }
}

module firewall 'modules/firewall.bicep' = if (deployFirewall) {
  scope: rg
  name: 'd12-firewall'
  params: {
    location: location
    tags: tags
    firewallSubnetId: network.outputs.firewallSubnetId
    firewallMgmtSubnetId: network.outputs.firewallMgmtSubnetId
    testSubnetPrefix: testSubnetPrefix
    workspaceResourceId: workspaceResourceId
  }
}

module testClient 'modules/testclient.bicep' = if (deployFirewall && deployTestClient) {
  scope: rg
  name: 'd12-testclient'
  params: {
    location: location
    tags: tags
    subnetId: network.outputs.testSubnetId
  }
  dependsOn: [
    firewall
  ]
}

output resourceGroupName string = rg.name
output expectedFirewallPrivateIp string = firewallPrivateIp
output firewallPrivateIp string = deployFirewall ? firewall!.outputs.privateIp : 'not deployed'
output firewallPublicIp string = deployFirewall ? firewall!.outputs.publicIp : 'not deployed'
output securityAdminConfigId string = avnmMode == 'new'
  ? avnmNew!.outputs.securityAdminConfigId
  : (avnmMode == 'existing' ? avnmExisting!.outputs.securityAdminConfigId : 'not deployed')
output networkManagerName string = avnmMode == 'new'
  ? 'avnm-sc500-bicep-cc'
  : (avnmMode == 'existing' ? existingNetworkManagerName : 'not deployed')
output networkManagerResourceGroup string = avnmMode == 'new'
  ? resourceGroupName
  : (avnmMode == 'existing' ? existingNetworkManagerResourceGroup : 'not deployed')
