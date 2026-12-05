// Day 9 - Storage authorization, SAS policy, shared-key denial and (optional) Entra Kerberos file share
// Bicep replay of labs/guided/day-09-guided.md. Deploys into its OWN resource group, never the portal build.
// Teardown: az group delete -n rg-sc500-d09-bicep-cc --yes --no-wait
targetScope = 'subscription'

@description('Region for every resource.')
param location string = 'canadacentral'

@description('Resource group created for the replay. Delete it when done.')
param resourceGroupName string = 'rg-sc500-d09-bicep-cc'

@description('6 lowercase letters/digits so global names are unique, e.g. output of: openssl rand -hex 3')
@minLength(3)
@maxLength(8)
param suffix string

@description('Object ID of platform.operator (gets Storage Blob Data Contributor on ONE container).')
param operatorObjectId string

@description('Object ID of dev.pathfinder (gets Reader on the account: management plane only, no data).')
param developerObjectId string

@description('Your public IPv4 address(es) for the storage firewall (Cloud Shell: curl -s https://api.ipify.org). Empty = no public client can reach the data plane.')
param allowedIps array = []

@description('Resource ID of law-sc500-sec-cc (or any workspace). Empty = no diagnostics.')
param workspaceResourceId string = ''

@description('Longest SAS lifetime the account accepts, format d.hh:mm:ss. 1 hour here.')
param sasExpirationPeriod string = '0.01:00:00'

@description('Block = longer SAS tokens are refused. Log = only logged (use Log first in production to find offenders).')
@allowed([
  'Block'
  'Log'
])
param sasExpirationAction string = 'Block'

@description('COST SWITCH (pennies): create the extra Azure Files account with Entra Kerberos. Admin consent + Conditional Access exclusion are still manual (guide 4.3-4.5).')
param deployKerberosShare bool = false

@description('Object ID of the cloud-only group that gets share-level access (Storage File Data SMB Share Contributor). Needed when deployKerberosShare = true.')
param fileShareGroupObjectId string = ''

var tags = {
  project: 'sc500'
  day: '09'
  lifetime: 'delete-after-replay'
  deployedBy: 'bicep'
}

resource rg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: resourceGroupName
  location: location
  tags: tags
}

module storage 'modules/storage-auth.bicep' = {
  scope: rg
  name: 'd09-storage'
  params: {
    location: location
    tags: tags
    accountName: 'stsc500d09${suffix}'
    operatorObjectId: operatorObjectId
    developerObjectId: developerObjectId
    allowedIps: allowedIps
    workspaceResourceId: workspaceResourceId
    sasExpirationPeriod: sasExpirationPeriod
    sasExpirationAction: sasExpirationAction
  }
}

module kerberos 'modules/files-kerberos.bicep' = if (deployKerberosShare) {
  scope: rg
  name: 'd09-files-kerberos'
  params: {
    location: location
    tags: tags
    accountName: 'stsc500kerb${suffix}'
    groupObjectId: fileShareGroupObjectId
  }
}

output resourceGroup string = rg.name
output storageAccountName string = storage.outputs.accountName
output containerName string = storage.outputs.containerName
output kerberosAccountName string = deployKerberosShare ? kerberos!.outputs.accountName : ''
