using 'day09.bicep'

// No secrets in this file. Object IDs and IPs are identifiers, not credentials.
param suffix = 'xxxxxx' // CHANGE: same 6-char suffix as your portal build (openssl rand -hex 3)
param operatorObjectId = '<az ad user show --id platform.operator@<domain> --query id -o tsv>'
param developerObjectId = '<az ad user show --id dev.pathfinder@<domain> --query id -o tsv>'
param allowedIps = [
  // '203.0.113.10'   // Cloud Shell or laptop IP, only while you test
]
param workspaceResourceId = '' // az monitor log-analytics workspace show -g rg-sc500-sec-cc -n law-sc500-sec-cc --query id -o tsv

param sasExpirationPeriod = '0.01:00:00'
param sasExpirationAction = 'Block'

// Cost switch (pennies if deleted the same day)
param deployKerberosShare = false
param fileShareGroupObjectId = ''
