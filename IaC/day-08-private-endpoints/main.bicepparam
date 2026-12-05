using 'main.bicep'

param location = 'canadacentral'
param resourceGroupName = 'rg-sc500-d08-bicep-cc'

// End state of the lab: private endpoint only.
param publicNetworkAccess = 'Disabled'

// Set to false (and redeploy) to replay the DNS failure exercise.
param linkDnsZone = true

// Cost switch: one small VM inside the VNet to prove private resolution and Entra access.
param deployTestVm = false
param adminPublicKey = ''
