// Replay-only VNet (never peered, never touches vnet-app or the core Private DNS zones).
param location string
param tags object
param vnetName string
param addressPrefix string = '10.31.0.0/16'

resource nsg 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-${vnetName}-probe'
  location: location
  tags: tags
  properties: {
    securityRules: [] // defaults only: no inbound from the internet; Run Command needs no inbound port
  }
}

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: vnetName
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [
        addressPrefix
      ]
    }
    subnets: [
      {
        name: 'snet-pe'
        properties: {
          addressPrefix: cidrSubnet(addressPrefix, 24, 1)
          privateEndpointNetworkPolicies: 'Disabled'
          defaultOutboundAccess: false
        }
      }
      {
        name: 'snet-probe'
        properties: {
          addressPrefix: cidrSubnet(addressPrefix, 24, 2)
          networkSecurityGroup: {
            id: nsg.id
          }
          // Lab only: the probe downloads go-sqlcmd from GitHub. Production: NAT gateway or firewall egress.
          defaultOutboundAccess: true
        }
      }
    ]
  }
}

output vnetId string = vnet.id
output peSubnetId string = vnet.properties.subnets[0].id
output probeSubnetId string = vnet.properties.subnets[1].id
