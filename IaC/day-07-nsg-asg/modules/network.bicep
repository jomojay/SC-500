// NSG with ASG-based rules, two ASGs, and one subnet that mirrors snet-app.
param location string
param tags object
param apiPort int

resource asgWeb 'Microsoft.Network/applicationSecurityGroups@2024-05-01' = {
  name: 'asg-web'
  location: location
  tags: tags
}

resource asgApi 'Microsoft.Network/applicationSecurityGroups@2024-05-01' = {
  name: 'asg-api'
  location: location
  tags: tags
}

resource nsg 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-app-bicep'
  location: location
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'Allow-Web-to-Api-${apiPort}'
        properties: {
          description: 'Only the web tier may call the API tier, on one port.'
          priority: 100
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourcePortRange: '*'
          destinationPortRange: string(apiPort)
          sourceApplicationSecurityGroups: [
            { id: asgWeb.id }
          ]
          destinationApplicationSecurityGroups: [
            { id: asgApi.id }
          ]
        }
      }
      {
        name: 'Allow-AzureLB-Probe-Api-${apiPort}'
        properties: {
          description: 'The VirtualNetwork tag includes the host IP 168.63.129.16, so rule 4000 would also block load balancer probes. Re-allow them, only to the API port.'
          priority: 3900
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourcePortRange: '*'
          destinationPortRange: string(apiPort)
          sourceAddressPrefix: 'AzureLoadBalancer'
          destinationApplicationSecurityGroups: [
            { id: asgApi.id }
          ]
        }
      }
      {
        name: 'Deny-Lateral-VNet-Inbound'
        properties: {
          description: 'Stops the default AllowVnetInBound (65000) from allowing any VNet or peered source to any port.'
          priority: 4000
          direction: 'Inbound'
          access: 'Deny'
          protocol: '*'
          sourcePortRange: '*'
          destinationPortRange: '*'
          sourceAddressPrefix: 'VirtualNetwork'
          destinationAddressPrefix: 'VirtualNetwork'
        }
      }
    ]
  }
}

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: 'vnet-d07-bicep'
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [
        '10.121.0.0/16'
      ]
    }
    subnets: [
      {
        name: 'snet-app'
        properties: {
          addressPrefix: '10.121.1.0/24'
          networkSecurityGroup: {
            id: nsg.id
          }
          // Lab only: lets the test VMs reach Ubuntu mirrors. Production keeps this false and uses NAT Gateway or Firewall.
          defaultOutboundAccess: true
        }
      }
    ]
  }
}

output subnetId string = vnet.properties.subnets[0].id
output webAsgId string = asgWeb.id
output apiAsgId string = asgApi.id
output nsgName string = nsg.name
