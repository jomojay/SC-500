// Dedicated VNet for the Bicep replay. App Gateway v2 needs its own subnet (/24 recommended).
param location string
param tags object
param suffix string

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: 'vnet-sc500-d13-bicep'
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
        name: 'snet-appgw'
        properties: {
          addressPrefix: '10.31.0.0/24'
          // Lets the Web App access restriction allow ONLY this subnet.
          serviceEndpoints: [
            {
              service: 'Microsoft.Web'
            }
          ]
        }
      }
    ]
  }
}

output appGwSubnetId string = vnet.properties.subnets[0].id

// Gateway public IP lives here so the Web App can allow it before the gateway exists.
resource pip 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
  name: 'pip-agw-sc500-d13-${suffix}'
  location: location
  tags: tags
  sku: {
    name: 'Standard'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
  }
}

output publicIpId string = pip.id
output publicIpAddress string = pip.properties.ipAddress
