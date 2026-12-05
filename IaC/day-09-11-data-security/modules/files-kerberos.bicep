// Short-lived Azure Files account with Microsoft Entra Kerberos (cloud-only identities supported since GA, May 2026).
// Standard (HDD) is enough: Entra-only identities work on HDD and SSD shares.
// Manual steps that ARM cannot do: admin consent on the generated app, cloud-only group SIDs claim, CA MFA exclusion.
param location string
param tags object
param accountName string
param groupObjectId string

var roleSmbShareContributor = '0c867c2a-1d8c-454a-a3db-ab2ea1bdc8bb'

resource st 'Microsoft.Storage/storageAccounts@2024-01-01' = {
  name: accountName
  location: location
  tags: union(tags, {
    lifetime: 'delete-same-session'
  })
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
    azureFilesIdentityBasedAuthentication: {
      directoryServiceOptions: 'AADKERB'
      defaultSharePermission: 'None' // access only through share-level RBAC below
    }
  }
}

resource fileSvc 'Microsoft.Storage/storageAccounts/fileServices@2024-01-01' = {
  parent: st
  name: 'default'
  properties: {
    protocolSettings: {
      smb: {
        versions: 'SMB3.1.1'
        authenticationMethods: 'Kerberos'
        kerberosTicketEncryption: 'AES-256'
        channelEncryption: 'AES-256-GCM'
      }
    }
  }
}

resource share 'Microsoft.Storage/storageAccounts/fileServices/shares@2024-01-01' = {
  parent: fileSvc
  name: 'pilot'
  properties: {
    shareQuota: 5
    accessTier: 'TransactionOptimized'
  }
}

resource shareRbac 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(groupObjectId)) {
  scope: share
  name: guid(share.id, groupObjectId, roleSmbShareContributor)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleSmbShareContributor)
    principalId: groupObjectId
    principalType: 'Group'
  }
}

output accountName string = st.name
