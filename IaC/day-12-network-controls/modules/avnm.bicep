// Virtual Network Manager: network group (static members) + security admin configuration that denies
// inbound SSH/RDP from the internet. Creating these objects is free and enforces nothing.
// Enforcement (and AVNM billing per managed VNet-hour) starts only when the configuration is COMMITTED
// to a region: az network manager post-commit (guide 9.3). Commit is an action, not a resource, so it is not in Bicep.
param location string
param tags object

@description('true = create the manager (scope: this subscription, feature: SecurityAdmin). false = use an existing one in this RG.')
param createNetworkManager bool

param networkManagerName string

@description('VNet resource IDs to add as static members.')
param memberVnetIds array

resource newManager 'Microsoft.Network/networkManagers@2024-05-01' = if (createNetworkManager) {
  name: networkManagerName
  location: location
  tags: tags
  properties: {
    description: 'SC-500 Day 12 replay: central security admin rules'
    networkManagerScopes: {
      subscriptions: [
        subscription().id
      ]
      managementGroups: []
    }
    networkManagerScopeAccesses: [
      'SecurityAdmin'
    ]
  }
}

resource manager 'Microsoft.Network/networkManagers@2024-05-01' existing = {
  name: networkManagerName
}

resource group 'Microsoft.Network/networkManagers/networkGroups@2024-05-01' = {
  parent: manager
  name: 'ng-sc500-bicep'
  properties: {
    description: 'Day 12 Bicep replay VNets (static membership)'
    memberType: 'VirtualNetwork'
  }
  dependsOn: [
    newManager
  ]
}

resource members 'Microsoft.Network/networkManagers/networkGroups/staticMembers@2024-05-01' = [
  for vnetId in memberVnetIds: {
    parent: group
    name: 'sm-${last(split(vnetId, '/'))}'
    properties: {
      resourceId: vnetId
    }
  }
]

resource config 'Microsoft.Network/networkManagers/securityAdminConfigurations@2024-05-01' = {
  parent: manager
  name: 'sac-sc500-bicep'
  properties: {
    description: 'Deny inbound management ports from the internet, evaluated before any NSG'
    // SQL MI / Databricks VNets: do not push Deny rules there (they would break the managed service).
    applyOnNetworkIntentPolicyBasedServices: [
      'None'
    ]
  }
  dependsOn: [
    newManager
  ]
}

resource collection 'Microsoft.Network/networkManagers/securityAdminConfigurations/ruleCollections@2024-05-01' = {
  parent: config
  name: 'rc-deny-mgmt-internet'
  properties: {
    description: 'Baseline: no SSH/RDP from the internet, whatever the NSGs say'
    appliesToGroups: [
      {
        networkGroupId: group.id
      }
    ]
  }
}

resource denyMgmt 'Microsoft.Network/networkManagers/securityAdminConfigurations/ruleCollections/rules@2024-05-01' = {
  parent: collection
  name: 'deny-ssh-rdp-from-internet'
  kind: 'Custom'
  properties: {
    description: 'Deny TCP 22 and 3389 from the Internet service tag'
    priority: 100
    direction: 'Inbound'
    access: 'Deny'
    protocol: 'Tcp'
    sources: [
      {
        addressPrefixType: 'ServiceTag'
        addressPrefix: 'Internet'
      }
    ]
    destinations: [
      {
        addressPrefixType: 'IPPrefix'
        addressPrefix: '*'
      }
    ]
    sourcePortRanges: [
      '0-65535'
    ]
    destinationPortRanges: [
      '22'
      '3389'
    ]
  }
}

output securityAdminConfigId string = config.id
output networkGroupId string = group.id
