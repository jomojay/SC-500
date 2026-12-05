// Workspace + Sentinel onboarding + three custom tables on different tiers + a Direct DCR that routes by tier.
param location string
param tags object
param workspaceName string
param dailyQuotaGb string
param ingestionPrincipalId string
param ingestionPrincipalType string
param sentinelReaderIds array
param sentinelResponderIds array
param sentinelContributorIds array
param sentinelPlaybookOperatorIds array

// Built-in role definition IDs
var roleIds = {
  sentinelReader: '8d289c81-5878-46d4-8554-54e1e3d8b5cb'
  sentinelResponder: '3e150937-b8fe-4cfb-8069-0eaf05ecd056'
  sentinelContributor: 'ab8e14d6-4a74-4a29-9ba8-549422addade'
  sentinelPlaybookOperator: '51d6186e-6489-4900-b93f-92e23144cca5'
  monitoringMetricsPublisher: '3913510d-42f4-4e42-8a64-420c390055eb'
}

var streamName = 'Custom-AppSecInput'

// One schema shared by the three tables and the input stream.
var columns = [
  { name: 'TimeGenerated', type: 'datetime' }
  { name: 'Application', type: 'string' }
  { name: 'EventType', type: 'string' }
  { name: 'Severity', type: 'string' }
  { name: 'UserPrincipal', type: 'string' }
  { name: 'ClientIp', type: 'string' }
  { name: 'TargetResource', type: 'string' }
  { name: 'Outcome', type: 'string' }
  { name: 'Details', type: 'dynamic' }
]

resource law 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: workspaceName
  location: location
  tags: tags
  properties: {
    sku: {
      name: 'PerGB2018'
    }
    retentionInDays: 90 // free for Sentinel-enabled workspaces
    workspaceCapping: {
      dailyQuotaGb: json(dailyQuotaGb)
    }
    publicNetworkAccessForIngestion: 'Enabled'
    publicNetworkAccessForQuery: 'Enabled'
    features: {
      disableLocalAuth: true // no shared keys: Entra-only ingestion and query
    }
  }
}

resource sentinelOnboarding 'Microsoft.SecurityInsights/onboardingStates@2024-09-01' = {
  scope: law
  name: 'default'
  properties: {}
}

// Critical detections: Analytics tier, 90 days hot, nothing beyond.
resource tCritical 'Microsoft.OperationalInsights/workspaces/tables@2023-09-01' = {
  parent: law
  name: 'AppSecEvents_CL'
  properties: {
    plan: 'Analytics'
    retentionInDays: 90
    totalRetentionInDays: 90
    schema: {
      name: 'AppSecEvents_CL'
      columns: columns
    }
  }
}

// Verbose investigation data: Basic plan (cheap ingestion, 30 days interactive), 13 months total.
resource tVerbose 'Microsoft.OperationalInsights/workspaces/tables@2023-09-01' = {
  parent: law
  name: 'AppSecVerbose_CL'
  properties: {
    plan: 'Basic'
    totalRetentionInDays: 395
    schema: {
      name: 'AppSecVerbose_CL'
      columns: columns
    }
  }
}

// Audit evidence: Analytics 90 days, 7 years total (long-term retention).
resource tAudit 'Microsoft.OperationalInsights/workspaces/tables@2023-09-01' = {
  parent: law
  name: 'AuditEvidence_CL'
  properties: {
    plan: 'Analytics'
    retentionInDays: 90
    totalRetentionInDays: 2556
    schema: {
      name: 'AuditEvidence_CL'
      columns: columns
    }
  }
}

// kind Direct gives the DCR its own logs ingestion endpoint, so no DCE is needed.
resource dcr 'Microsoft.Insights/dataCollectionRules@2023-03-11' = {
  name: 'dcr-sc500-appsec-bicep'
  location: location
  tags: tags
  kind: 'Direct'
  properties: {
    description: 'Day 28 replay: one input stream routed to three tables by severity/type.'
    streamDeclarations: {
      '${streamName}': {
        columns: columns
      }
    }
    destinations: {
      logAnalytics: [
        {
          name: 'law'
          workspaceResourceId: law.id
        }
      ]
    }
    dataFlows: [
      {
        streams: [ streamName ]
        destinations: [ 'law' ]
        transformKql: 'source | where Severity in ("High", "Critical")'
        outputStream: 'Custom-AppSecEvents_CL'
      }
      {
        streams: [ streamName ]
        destinations: [ 'law' ]
        transformKql: 'source'
        outputStream: 'Custom-AppSecVerbose_CL'
      }
      {
        streams: [ streamName ]
        destinations: [ 'law' ]
        transformKql: 'source | where EventType == "Audit"'
        outputStream: 'Custom-AuditEvidence_CL'
      }
    ]
  }
  dependsOn: [
    tCritical
    tVerbose
    tAudit
  ]
}

resource ingestRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: dcr
  name: guid(dcr.id, ingestionPrincipalId, roleIds.monitoringMetricsPublisher)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleIds.monitoringMetricsPublisher)
    principalId: ingestionPrincipalId
    principalType: ingestionPrincipalType
  }
}

// Sentinel roles at resource-group scope (where playbooks, rules and the workspace live).
resource readers 'Microsoft.Authorization/roleAssignments@2022-04-01' = [for id in sentinelReaderIds: {
  name: guid(resourceGroup().id, id, roleIds.sentinelReader)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleIds.sentinelReader)
    principalId: id
  }
}]

resource responders 'Microsoft.Authorization/roleAssignments@2022-04-01' = [for id in sentinelResponderIds: {
  name: guid(resourceGroup().id, id, roleIds.sentinelResponder)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleIds.sentinelResponder)
    principalId: id
  }
}]

resource contributors 'Microsoft.Authorization/roleAssignments@2022-04-01' = [for id in sentinelContributorIds: {
  name: guid(resourceGroup().id, id, roleIds.sentinelContributor)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleIds.sentinelContributor)
    principalId: id
  }
}]

resource playbookOperators 'Microsoft.Authorization/roleAssignments@2022-04-01' = [for id in sentinelPlaybookOperatorIds: {
  name: guid(resourceGroup().id, id, roleIds.sentinelPlaybookOperator)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleIds.sentinelPlaybookOperator)
    principalId: id
  }
}]

output workspaceId string = law.id
output workspaceCustomerId string = law.properties.customerId
output dcrImmutableId string = dcr.properties.immutableId
output logsIngestionEndpoint string = dcr.properties.endpoints.logsIngestion
output streamName string = streamName
output sentinelOnboarded string = sentinelOnboarding.name
