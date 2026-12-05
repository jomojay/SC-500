using 'main.bicep'

// Everything here is free except deployExceptionPublicIp (about US$0.005/hour).
param location = 'canadacentral'
param rgName = 'rg-sc500-gov-bicep-cc'
param baselineEffect = 'Audit'

// Paste the output of: az monitor log-analytics workspace show -g rg-sc500-sec-cc -n law-sc500-sec-cc --query id -o tsv
param logAnalyticsWorkspaceId = ''

param deployBackup = false
param deployExceptionPublicIp = false
param exceptionExpiry = '2026-12-31'
param deployLock = false
