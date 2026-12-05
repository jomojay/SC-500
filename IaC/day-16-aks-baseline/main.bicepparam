using 'main.bicep'

// No secrets belong in this file.
param clusterAdminPrincipalId = '<output of: az ad signed-in-user show --query id -o tsv>'

// Cost-relevant defaults (leave as is for the lab).
param nodeVmSize = 'Standard_D2as_v5'
param nodeCount = 1
param osDiskSizeGB = 32

// Day 17 switch (CSI add-on). On by default because the add-on is free.
param enableKeyVaultCsi = true

// Day 18 switches. Turn on only after the Defender for Containers plan is enabled.
param enableDefenderSensor = false
param enableAzurePolicy = false
param defenderWorkspaceResourceId = ''
