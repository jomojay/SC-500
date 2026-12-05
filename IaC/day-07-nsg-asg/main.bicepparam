using 'main.bicep'

param location = 'canadacentral'
param resourceGroupName = 'rg-sc500-d07-bicep-cc'

// Cost switch: leave false for a free, network-only replay.
param deployTestVms = false

// Only needed when deployTestVms = true. Paste the single line from ~/.ssh/id_ed25519.pub.
param adminPublicKey = ''
