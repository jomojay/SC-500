// Isolated VNet for the replay: one VM subnet with an NSG (JIT needs an NSG) and the free Bastion Developer.
param location string
param tags object
param deployBastionDeveloper bool

resource nsg 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: 'nsg-vm-sc500-bicep'
  location: location
  tags: tags
  properties: {
    // No custom rules. Azure's defaults allow VNet + AzureLoadBalancer inbound and deny Internet inbound.
    // JIT inserts its own Deny/Allow rules for port 22.
    securityRules: []
  }
}

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: 'vnet-vm-sc500-bicep'
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [
        '10.31.0.0/16'
      ]
    }
    subnets: [
      {
        name: 'snet-vm'
        properties: {
          addressPrefix: '10.31.5.0/24'
          networkSecurityGroup: {
            id: nsg.id
          }
          // Lab only: lets the VM reach packages.microsoft.com / Defender endpoints without a NAT Gateway (~USD 1/day).
          // Production: set false and egress through NAT Gateway or Azure Firewall.
          defaultOutboundAccess: true
        }
      }
    ]
  }
}

resource bastion 'Microsoft.Network/bastionHosts@2024-05-01' = if (deployBastionDeveloper) {
  name: 'bas-dev-sc500-bicep'
  location: location
  tags: tags
  sku: {
    name: 'Developer'
  }
  properties: {
    virtualNetwork: {
      id: vnet.id
    }
  }
}

output vmSubnetId string = vnet.properties.subnets[0].id
output nsgName string = nsg.name
output bastionName string = deployBastionDeveloper ? bastion.name : ''
