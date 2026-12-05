using 'main.bicep'

// Fill these from your Day 4 / Day 10 / Day 13 portal work. No secrets belong in this file.
param apiClientId = '<Pathfinder-Case-API application (client) ID>'
param keyVaultName = '<your Day 10 Key Vault name>'
param keyVaultResourceGroup = 'rg-sc500-data-cc'
param secretName = 'pathfinder-synthetic-config'
param workspaceResourceId = '/subscriptions/<sub-id>/resourceGroups/rg-sc500-sec-cc/providers/Microsoft.OperationalInsights/workspaces/law-sc500-sec-cc'
param logicAppAllowedCallerIps = [
  '<your public IP>/32'
]

// Cost switches. Leave false unless you are inside the timed window.
param deployWaf = false
param wafMode = 'Detection'
param deployContainerPlatform = false
param containerImage = ''
