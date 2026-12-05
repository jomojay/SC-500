// Workload subnet plus a private endpoint subnet (PE network policies disabled, no NSG, like the live snet-private-endpoints).
param location string
param tags object

resource nsg 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-d08-workload-bicep'
  location: location
  tags: tags
  properties: {
    securityRules: []
  }
}

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: 'vnet-d08-bicep'
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [
        '10.123.0.0/16'
      ]
    }
    subnets: [
      {
        name: 'snet-workload'
        properties: {
          addressPrefix: '10.123.1.0/24'
          networkSecurityGroup: {
            id: nsg.id
          }
          // Lab only (package installs). Production: false plus NAT Gateway or Firewall.
          defaultOutboundAccess: true
        }
      }
      {
        name: 'snet-private-endpoints'
        properties: {
          addressPrefix: '10.123.3.0/24'
          privateEndpointNetworkPolicies: 'Disabled'
          defaultOutboundAccess: false
        }
      }
    ]
  }
}

output vnetId string = vnet.id
output workloadSubnetId string = vnet.properties.subnets[0].id
output privateEndpointSubnetId string = vnet.properties.subnets[1].id
