// Dedicated malware-test storage account: Entra-only, no public blob access, TLS 1.2,
// soft delete on (needed for automated soft-delete remediation), Defender for Storage at resource scope.
param location string
param tags object
param testerPrincipalId string
param enableDefenderForStorage bool
param enableMalwareScanning bool
param malwareCapGBPerMonth int
param workspaceResourceId string

var suffix = take(uniqueString(resourceGroup().id), 6)
var containerName = 'malware-test'
// Storage Blob Data Owner (needed to read blob index tags with the scan result)
var blobDataOwner = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', 'b7e6dc6d-f1e8-4753-8033-0f276bb0955b')

resource st 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: 'stsc500d20${suffix}'
  location: location
  tags: tags
  kind: 'StorageV2'
  sku: {
    name: 'Standard_LRS'
  }
  properties: {
    minimumTlsVersion: 'TLS1_2'
    supportsHttpsTrafficOnly: true
    allowBlobPublicAccess: false
    allowSharedKeyAccess: false
    defaultToOAuthAuthentication: true
    publicNetworkAccess: 'Enabled' // lab: Cloud Shell must reach it. Production: private endpoint.
    accessTier: 'Hot'
  }
}

resource blobSvc 'Microsoft.Storage/storageAccounts/blobServices@2023-05-01' = {
  parent: st
  name: 'default'
  properties: {
    deleteRetentionPolicy: {
      enabled: true
      days: 1
    }
  }
}

resource container 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  parent: blobSvc
  name: containerName
  properties: {
    publicAccess: 'None'
  }
}

resource testerRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(st.id, testerPrincipalId, blobDataOwner)
  scope: st
  properties: {
    roleDefinitionId: blobDataOwner
    principalId: testerPrincipalId
    principalType: 'User'
  }
}

resource defender 'Microsoft.Security/defenderForStorageSettings@2025-06-01' = if (enableDefenderForStorage) {
  name: 'current'
  scope: st
  properties: {
    isEnabled: true
    overrideSubscriptionLevelSettings: true
    malwareScanning: {
      onUpload: {
        isEnabled: enableMalwareScanning
        capGBPerMonth: malwareCapGBPerMonth
      }
      blobScanResultsOptions: 'BlobIndexTags'
    }
    sensitiveDataDiscovery: {
      isEnabled: false
    }
  }
}

resource blobDiag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = if (!empty(workspaceResourceId)) {
  name: 'to-law-sc500-sec'
  scope: blobSvc
  properties: {
    workspaceId: workspaceResourceId
    logs: [
      {
        category: 'StorageRead'
        enabled: true
      }
      {
        category: 'StorageWrite'
        enabled: true
      }
      {
        category: 'StorageDelete'
        enabled: true
      }
    ]
  }
}

output storageAccountName string = st.name
output containerName string = container.name
