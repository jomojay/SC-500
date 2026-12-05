// Logical server with Entra-only authentication (no SQL login exists at all), TLS 1.2,
// free-offer serverless DB, server auditing to Log Analytics, TDE (service-managed) asserted.
param location string
param tags object
param serverName string
param databaseName string
param entraAdminLogin string
param entraAdminObjectId string
param entraAdminType string
param allowedIps array
param privateOnly bool
param workspaceResourceId string
param useFreeOffer bool

resource server 'Microsoft.Sql/servers@2023-08-01' = {
  name: serverName
  location: location
  tags: tags
  properties: {
    minimalTlsVersion: '1.2'
    publicNetworkAccess: privateOnly ? 'Disabled' : 'Enabled'
    restrictOutboundNetworkAccess: 'Disabled'
    administrators: {
      administratorType: 'ActiveDirectory'
      azureADOnlyAuthentication: true // created Entra-only: there is no SQL admin password to leak
      login: entraAdminLogin
      sid: entraAdminObjectId
      principalType: entraAdminType
      tenantId: tenant().tenantId
    }
  }
}

resource fw 'Microsoft.Sql/servers/firewallRules@2023-08-01' = [for (ip, i) in allowedIps: if (!privateOnly) {
  parent: server
  name: 'lab-client-${i}'
  properties: {
    startIpAddress: ip
    endIpAddress: ip
  }
}]

resource db 'Microsoft.Sql/servers/databases@2023-08-01' = {
  parent: server
  name: databaseName
  location: location
  tags: tags
  sku: {
    name: 'GP_S_Gen5'
    tier: 'GeneralPurpose'
    family: 'Gen5'
    capacity: 2
  }
  properties: {
    useFreeLimit: useFreeOffer
    freeLimitExhaustionBehavior: useFreeOffer ? 'AutoPause' : null
    autoPauseDelay: 60
    minCapacity: json('0.5')
    requestedBackupStorageRedundancy: 'Local'
    maxSizeBytes: 34359738368 // 32 GB = free-offer storage
  }
}

resource tde 'Microsoft.Sql/servers/databases/transparentDataEncryption@2023-08-01' = {
  parent: db
  name: 'current'
  properties: {
    state: 'Enabled'
  }
}

// Server-level auditing to Azure Monitor. The diagnostic setting must sit on the master database.
resource auditing 'Microsoft.Sql/servers/auditingSettings@2023-08-01' = if (!empty(workspaceResourceId)) {
  parent: server
  name: 'default'
  properties: {
    state: 'Enabled'
    isAzureMonitorTargetEnabled: true
    auditActionsAndGroups: [
      'SUCCESSFUL_DATABASE_AUTHENTICATION_GROUP'
      'FAILED_DATABASE_AUTHENTICATION_GROUP'
      'BATCH_COMPLETED_GROUP'
    ]
  }
}

resource master 'Microsoft.Sql/servers/databases@2023-08-01' existing = {
  parent: server
  name: 'master'
}

resource auditDiag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = if (!empty(workspaceResourceId)) {
  scope: master
  name: 'sqlaudit-to-law'
  properties: {
    workspaceId: workspaceResourceId
    logs: [
      {
        category: 'SQLSecurityAuditEvents'
        enabled: true
      }
    ]
  }
}

output serverId string = server.id
output serverFqdn string = server.properties.fullyQualifiedDomainName
output databaseName string = db.name
