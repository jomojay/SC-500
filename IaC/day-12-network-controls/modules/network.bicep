// Replay hub + spoke with peering, a firewall-ready hub and a test subnet whose default route can point at the firewall.
param location string
param tags object
param hubPrefix string
param firewallSubnetPrefix string
param firewallMgmtSubnetPrefix string
param spokePrefix string
param testSubnetPrefix string

@description('Firewall private IP for the 0.0.0.0/0 route. Empty = route table with no routes (nothing is steered).')
param defaultRouteNextHop string = ''

resource rt 'Microsoft.Network/routeTables@2024-05-01' = {
  name: 'rt-sc500-fwtest-bicep'
  location: location
  tags: tags
  properties: {
    // Spoke workloads must not learn a gateway route that bypasses the firewall.
    disableBgpRoutePropagation: true
    routes: empty(defaultRouteNextHop)
      ? []
      : [
          {
            name: 'default-via-afw'
            properties: {
              addressPrefix: '0.0.0.0/0'
              nextHopType: 'VirtualAppliance'
              nextHopIpAddress: defaultRouteNextHop
            }
          }
        ]
  }
}

resource hub 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: 'vnet-hub-bicep'
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [
        hubPrefix
      ]
    }
    subnets: [
      {
        name: 'AzureFirewallSubnet'
        properties: {
          addressPrefix: firewallSubnetPrefix
        }
      }
      {
        // Mandatory for Firewall Basic: Microsoft-only management traffic, /26 minimum.
        name: 'AzureFirewallManagementSubnet'
        properties: {
          addressPrefix: firewallMgmtSubnetPrefix
        }
      }
    ]
  }
}

resource spoke 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: 'vnet-spoke-bicep'
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [
        spokePrefix
      ]
    }
    subnets: [
      {
        name: 'snet-fwtest'
        properties: {
          addressPrefix: testSubnetPrefix
          // Production pattern: private subnet, the ONLY way out is the firewall route.
          defaultOutboundAccess: false
          routeTable: {
            id: rt.id
          }
          delegations: [
            {
              name: 'aci'
              properties: {
                serviceName: 'Microsoft.ContainerInstance/containerGroups'
              }
            }
          ]
        }
      }
    ]
  }
}

resource hubToSpoke 'Microsoft.Network/virtualNetworks/virtualNetworkPeerings@2024-05-01' = {
  parent: hub
  name: 'hub-to-spoke'
  properties: {
    remoteVirtualNetwork: {
      id: spoke.id
    }
    allowVirtualNetworkAccess: true
    allowForwardedTraffic: true
    allowGatewayTransit: false
    useRemoteGateways: false
  }
}

resource spokeToHub 'Microsoft.Network/virtualNetworks/virtualNetworkPeerings@2024-05-01' = {
  parent: spoke
  name: 'spoke-to-hub'
  properties: {
    remoteVirtualNetwork: {
      id: hub.id
    }
    // Spoke must accept traffic the firewall forwards back to it.
    allowVirtualNetworkAccess: true
    allowForwardedTraffic: true
    allowGatewayTransit: false
    useRemoteGateways: false
  }
}

output hubVnetId string = hub.id
output spokeVnetId string = spoke.id
output firewallSubnetId string = '${hub.id}/subnets/AzureFirewallSubnet'
output firewallMgmtSubnetId string = '${hub.id}/subnets/AzureFirewallManagementSubnet'
output testSubnetId string = '${spoke.id}/subnets/snet-fwtest'
