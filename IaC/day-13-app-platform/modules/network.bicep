// Dedicated VNet for the Bicep replay. App Gateway v2 needs its own subnet (/24 recommended).
param location string
param tags object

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
