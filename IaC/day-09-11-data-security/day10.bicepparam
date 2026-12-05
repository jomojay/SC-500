using 'day10.bicep'

// No secrets in this file. The synthetic secret value is generated at deploy time.
param suffix = 'xxxxxx' // CHANGE: 6 lowercase letters/digits
param enablePurgeProtection = true
param softDeleteRetentionInDays = 7

// az ad user show --id <upn> --query id -o tsv   (leave '' to skip a role)
param roleHolders = {
  secretsOfficer: ''      // platform.operator
  cryptoOfficer: ''       // security.operator
  certificatesOfficer: '' // platform.operator
  metadataReader: ''      // dev.pathfinder (Key Vault Reader: metadata, never values)
}

param allowedIps = [
  // '203.0.113.10'   // Cloud Shell IP while you test; remove for private-only
]
param workspaceResourceId = '' // law-sc500-sec-cc resource ID

// Cost switches (about US$0.01/h each; delete the RG the same session)
param deployPrivateEndpoint = false
param deployProbeVm = false
