// ACR Basic with the admin user disabled. Pulls are authorized with Entra (AcrPull) only.
param location string
param tags object
param name string

resource acr 'Microsoft.ContainerRegistry/registries@2023-07-01' = {
  name: name
  location: location
  tags: tags
  sku: {
    name: 'Basic' // Premium is needed for private endpoints, firewall rules and retention policies; see the production notes.
  }
  properties: {
    adminUserEnabled: false
    publicNetworkAccess: 'Enabled'
    zoneRedundancy: 'Disabled'
  }
}

output name string = acr.name
output id string = acr.id
output loginServer string = acr.properties.loginServer
