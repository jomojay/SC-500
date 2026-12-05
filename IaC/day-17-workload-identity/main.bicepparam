using 'main.bicep'

// Defaults match the Day 16 replay. No secrets belong in this file: the secret value is generated at deploy time.
param aksName = 'aks-sc500-bicep-cc'
param vnetName = 'vnet-aks-bicep'
param privateEndpointSubnetName = 'snet-aks-pe'
param namespace = 'pathfinder'
param serviceAccountName = 'pathfinder-api'
param secretName = 'pathfinder-synthetic-config'
param enablePurgeProtection = false
