// GPv2 account: Entra-only data plane, no anonymous access, SAS lifetime policy, firewall, blob logs.
param location string
param tags object
param accountName string
param operatorObjectId string
param developerObjectId string
param allowedIps array
param workspaceResourceId string
param sasExpirationPeriod string
param sasExpirationAction string

var roleBlobDataContributor = 'ba92f5b4-2d11-453d-a403-e96b0029c9fe'
var roleReader = 'acdd72a7-3385-48ef-bd42-f606fba81ae7'

resource st 'Microsoft.Storage/storageAccounts@2024-01-01' = {
  name: accountName
  location: location
  tags: tags
  kind: 'StorageV2'
  sku: {
    name: 'Standard_LRS'
  }
  properties: {
    accessTier: 'Hot'
    minimumTlsVersion: 'TLS1_2'
    supportsHttpsTrafficOnly: true
    allowBlobPublicAccess: false
    allowSharedKeyAccess: false // account keys, account SAS and service SAS stop working
    defaultToOAuthAuthentication: true // portal uses your Entra identity, not the key
    allowCrossTenantReplication: false
    publicNetworkAccess: empty(allowedIps) ? 'Disabled' : 'Enabled'
    networkAcls: {
      defaultAction: 'Deny'
      bypass: 'AzureServices'
      ipRules: [for ip in allowedIps: {
        value: ip
        action: 'Allow'
      }]
    }
    sasPolicy: {
      expirationAction: sasExpirationAction
      sasExpirationPeriod: sasExpirationPeriod
    }
  }
}

resource blobSvc 'Microsoft.Storage/storageAccounts/blobServices@2024-01-01' = {
  parent: st
  name: 'default'
  properties: {
    deleteRetentionPolicy: {
      enabled: true
      days: 7
    }
    containerDeleteRetentionPolicy: {
      enabled: true
      days: 7
    }
  }
}

resource container 'Microsoft.Storage/storageAccounts/blobServices/containers@2024-01-01' = {
  parent: blobSvc
  name: 'case-docs'
  properties: {
    publicAccess: 'None'
  }
}

// Data plane: operator may read/write blobs in THIS container only.
resource operatorData 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: container
  name: guid(container.id, operatorObjectId, roleBlobDataContributor)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleBlobDataContributor)
    principalId: operatorObjectId
    principalType: 'User'
  }
}

// Management plane only: developer sees the account but no blob contents.
resource developerReader 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: st
  name: guid(st.id, developerObjectId, roleReader)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleReader)
    principalId: developerObjectId
    principalType: 'User'
  }
}

resource blobDiag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = if (!empty(workspaceResourceId)) {
  scope: blobSvc
  name: 'diag-to-law'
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

output accountName string = st.name
output containerName string = container.name
