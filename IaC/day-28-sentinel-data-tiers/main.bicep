// Day 28 - Sentinel onboarding, custom ingestion and data tiers (Bicep replay of the portal lab)
// Deploys into a SEPARATE resource group so it never touches law-sc500-sec-cc from the portal build.
// Teardown: az group delete -n rg-sc500-sec-bicep-cc --yes --no-wait
targetScope = 'subscription'

@description('Region. Keep Canada Central (data residency for NCES).')
param location string = 'canadacentral'

@description('Resource group for the replay. Delete it when done.')
param resourceGroupName string = 'rg-sc500-sec-bicep-cc'

@description('Workspace name for the replay.')
param workspaceName string = 'law-sc500-sec-bicep-cc'

@description('Daily ingestion cap in GB. 0.2 GB keeps worst case near USD 1/day even after the Sentinel trial ends.')
param dailyQuotaGb string = '0.2'

@description('Object ID allowed to send records through the Logs Ingestion API (your user: az ad signed-in-user show --query id -o tsv).')
param ingestionPrincipalId string

@allowed([
  'User'
  'ServicePrincipal'
  'Group'
])
param ingestionPrincipalType string = 'User'

@description('Object IDs that get Microsoft Sentinel Reader on the replay RG.')
param sentinelReaderIds array = []

@description('Object IDs that get Microsoft Sentinel Responder on the replay RG.')
param sentinelResponderIds array = []

@description('Object IDs that get Microsoft Sentinel Contributor on the replay RG.')
param sentinelContributorIds array = []

@description('Object IDs that get Microsoft Sentinel Playbook Operator on the replay RG.')
param sentinelPlaybookOperatorIds array = []

@description('Send the subscription Activity log to the replay workspace. Leave false if the portal build already does (AzureActivity is free, but duplicates confuse Day 29).')
param connectAzureActivity bool = false

var tags = {
  project: 'sc500-30d'
  day: '28'
  lifetime: 'delete-day-30'
  deployedBy: 'bicep'
}

resource rg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: resourceGroupName
  location: location
  tags: tags
}

module sentinel 'modules/sentinel-workspace.bicep' = {
  scope: rg
  name: 'd28-sentinel'
  params: {
    location: location
    tags: tags
    workspaceName: workspaceName
    dailyQuotaGb: dailyQuotaGb
    ingestionPrincipalId: ingestionPrincipalId
    ingestionPrincipalType: ingestionPrincipalType
    sentinelReaderIds: sentinelReaderIds
    sentinelResponderIds: sentinelResponderIds
    sentinelContributorIds: sentinelContributorIds
    sentinelPlaybookOperatorIds: sentinelPlaybookOperatorIds
  }
}

module activity 'modules/activity-log.bicep' = if (connectAzureActivity) {
  name: 'd28-activity-log'
  params: {
    workspaceId: sentinel.outputs.workspaceId
  }
}

output resourceGroup string = rg.name
output workspaceId string = sentinel.outputs.workspaceId
output workspaceCustomerId string = sentinel.outputs.workspaceCustomerId
output dcrImmutableId string = sentinel.outputs.dcrImmutableId
output logsIngestionEndpoint string = sentinel.outputs.logsIngestionEndpoint
output streamName string = sentinel.outputs.streamName
