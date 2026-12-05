// One Standard public IP that satisfies the exception policy (tags carry the approval and expiry).
param location string
param tags object

resource pip 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
  name: 'pip-sc500-d05-exception'
  location: location
  tags: tags
  sku: { name: 'Standard' }
  properties: {
    publicIPAllocationMethod: 'Static'
  }
}

output pipId string = pip.id
