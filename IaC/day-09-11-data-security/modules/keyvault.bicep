// Standard vault, Azure RBAC, soft delete + purge protection, firewall, AuditEvent logs,
// a versioned secret with expiry, an RSA key with a rotation policy, and scoped role assignments.
param location string
param tags object
param vaultName string
param enablePurgeProtection bool
param softDeleteRetentionInDays int
@description('Keys: secretsOfficer, cryptoOfficer, certificatesOfficer, metadataReader (object IDs, empty = skip).')
param roleHolders object
param allowedIps array
param privateOnly bool
param workspaceResourceId string
param secretExpiryEpoch int
@secure()
param syntheticSecretValue string
param workloadPrincipalId string

var roles = {
  secretsOfficer: 'b86a8fe4-44ce-4948-aee5-eccb2c155cd7'
  cryptoOfficer: '14b46e9e-c2b7-41b4-b07b-48a6ebf60603'
  certificatesOfficer: 'a4417e6f-fecd-4de8-b567-7b0420556985'
  reader: '21090545-7ca7-4776-b22c-e363652d74d2'
  secretsUser: '4633458b-17de-408a-b874-0445c86b69e6'
}
var userRoles = filter([
  {
    principalId: roleHolders.?secretsOfficer ?? ''
    role: roles.secretsOfficer
  }
  {
    principalId: roleHolders.?cryptoOfficer ?? ''
    role: roles.cryptoOfficer
  }
  {
    principalId: roleHolders.?certificatesOfficer ?? ''
    role: roles.certificatesOfficer
  }
  {
    principalId: roleHolders.?metadataReader ?? ''
    role: roles.reader
  }
], r => !empty(r.principalId))

resource kv 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: vaultName
  location: location
  tags: tags
  properties: {
    tenantId: tenant().tenantId
    sku: {
      family: 'A'
      name: 'standard' // no HSM requirement in this POC
    }
    enableRbacAuthorization: true
    enableSoftDelete: true
    softDeleteRetentionInDays: softDeleteRetentionInDays
    enablePurgeProtection: enablePurgeProtection ? true : null // null = off; false is rejected by the API
    publicNetworkAccess: privateOnly ? 'Disabled' : 'Enabled'
    networkAcls: {
      defaultAction: 'Deny'
      bypass: 'None' // no "trusted Microsoft services" back door in this design
      ipRules: [for ip in allowedIps: {
        value: ip
      }]
    }
  }
}

resource secret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'pathfinder-day10-synthetic'
  properties: {
    value: syntheticSecretValue
    contentType: 'text/plain; synthetic'
    attributes: {
      enabled: true
      exp: secretExpiryEpoch
    }
  }
}

// Decoy secret: the workload identity must NOT be able to read this one.
resource otherSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'pathfinder-other-secret'
  properties: {
    value: 'synthetic-decoy-${uniqueString(kv.id)}'
    attributes: {
      enabled: true
      exp: secretExpiryEpoch
    }
  }
}

resource key 'Microsoft.KeyVault/vaults/keys@2023-07-01' = {
  parent: kv
  name: 'pathfinder-data-key'
  properties: {
    kty: 'RSA'
    keySize: 2048 // RSA 2048 = cheapest operations meter; 3072/4096 bill as advanced
    keyOps: [
      'wrapKey'
      'unwrapKey'
      'sign'
      'verify'
    ]
    attributes: {
      enabled: true
    }
    rotationPolicy: {
      attributes: {
        expiryTime: 'P1Y'
      }
      lifetimeActions: [
        {
          trigger: {
            timeBeforeExpiry: 'P30D'
          }
          action: {
            type: 'rotate' // US$1 per automated rotation; first one is ~11 months away
          }
        }
        {
          trigger: {
            timeBeforeExpiry: 'P30D'
          }
          action: {
            type: 'notify' // Event Grid "near expiry" event
          }
        }
      ]
    }
  }
}

resource userAssignments 'Microsoft.Authorization/roleAssignments@2022-04-01' = [for r in userRoles: {
  scope: kv
  name: guid(kv.id, r.principalId, r.role)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', r.role)
    principalId: r.principalId
  }
}]

// Workload identity gets Secrets User on ONE secret, not the vault.
resource workloadOnSecret 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(workloadPrincipalId)) {
  scope: secret
  name: guid(secret.id, workloadPrincipalId, roles.secretsUser)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roles.secretsUser)
    principalId: workloadPrincipalId
    principalType: 'ServicePrincipal'
  }
}

resource diag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = if (!empty(workspaceResourceId)) {
  scope: kv
  name: 'diag-to-law'
  properties: {
    workspaceId: workspaceResourceId
    logs: [
      {
        category: 'AuditEvent'
        enabled: true
      }
    ]
  }
}

output vaultName string = kv.name
output vaultId string = kv.id
