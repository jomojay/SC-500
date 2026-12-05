// Dedicated VNet for the replay (10.122.0.0/16 so it never overlaps the portal build's 10.22.0.0/16).
param location string
param tags object

resource nsg 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-aks-bicep'
  location: location
  tags: tags
  properties: {
    securityRules: [] // AKS needs the default outbound rules. Lock egress with Azure Firewall/UDR in production, not with a blanket NSG deny.
  }
}

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: 'vnet-aks-bicep'
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [
        '10.122.0.0/16'
      ]
    }
    subnets: [
      {
        name: 'snet-aks'
        properties: {
          addressPrefix: '10.122.2.0/23' // nodes only; pods use the overlay CIDR
          networkSecurityGroup: {
            id: nsg.id
          }
        }
      }
      {
        name: 'snet-aks-pe'
        properties: {
          addressPrefix: '10.122.4.0/27' // Day 17 Key Vault private endpoint
          networkSecurityGroup: {
            id: nsg.id
          }
          privateEndpointNetworkPolicies: 'Enabled'
        }
      }
    ]
  }
}

output vnetName string = vnet.name
output nodeSubnetName string = 'snet-aks'
output privateEndpointSubnetName string = 'snet-aks-pe'
