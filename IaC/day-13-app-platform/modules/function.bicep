// Flex Consumption Function App with NO storage account keys:
// shared-key auth disabled on storage, host + deployment storage via managed identity,
// App Insights with Entra-only ingestion, Easy Auth for HTTP routes.
param location string
param tags object
param suffix string
param apiClientId string
param allowedClientAppIds array
param workspaceResourceId string

var roles = {
  blobDataOwner: 'b7e6dc6d-f1e8-4753-8033-0f276bb0955b'
  queueDataContributor: '974c5e8b-45b9-4653-ba55-5f855dd0fb88'
  tableDataContributor: '0a9a7e1f-b9d0-4cc4-a60d-0319b160aaa3'
  monitoringMetricsPublisher: '3913510d-42f4-4e42-8a64-420c390055eb'
}

resource st 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: 'stsc500d13${suffix}'
  location: location
  tags: tags
  kind: 'StorageV2'
  sku: {
    name: 'Standard_LRS'
  }
  properties: {
    allowSharedKeyAccess: false
    defaultToOAuthAuthentication: true
    allowBlobPublicAccess: false
    minimumTlsVersion: 'TLS1_2'
    supportsHttpsTrafficOnly: true
  }
}

resource blobSvc 'Microsoft.Storage/storageAccounts/blobServices@2023-05-01' = {
  parent: st
  name: 'default'
}

resource containers 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = [
  for c in [
    'deployments'
    'intake'
    'records'
  ]: {
    parent: blobSvc
    name: c
  }
]

resource appi 'Microsoft.Insights/components@2020-02-02' = {
  name: 'appi-sc500-d13-${suffix}'
  location: location
  tags: tags
  kind: 'web'
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: workspaceResourceId
    DisableLocalAuth: true
  }
}

resource plan 'Microsoft.Web/serverfarms@2024-04-01' = {
  name: 'asp-sc500-d13-func-${suffix}'
  location: location
  tags: tags
  kind: 'functionapp'
  sku: {
    name: 'FC1'
    tier: 'FlexConsumption'
  }
  properties: {
    reserved: true
  }
}

resource fn 'Microsoft.Web/sites@2024-04-01' = {
  name: 'func-sc500-docs-${suffix}'
  location: location
  tags: tags
  kind: 'functionapp,linux'
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    serverFarmId: plan.id
    httpsOnly: true
    functionAppConfig: {
      deployment: {
        storage: {
          type: 'blobContainer'
          value: '${st.properties.primaryEndpoints.blob}deployments'
          authentication: {
            type: 'SystemAssignedIdentity'
          }
        }
      }
      scaleAndConcurrency: {
        maximumInstanceCount: 40
        instanceMemoryMB: 2048
      }
      runtime: {
        name: 'python'
        version: '3.12'
      }
    }
    siteConfig: {
      minTlsVersion: '1.2'
      ftpsState: 'Disabled'
      appSettings: [
        {
          name: 'AzureWebJobsStorage__accountName'
          value: st.name
        }
        {
          name: 'APPLICATIONINSIGHTS_CONNECTION_STRING'
          value: appi.properties.ConnectionString
        }
        {
          name: 'APPLICATIONINSIGHTS_AUTHENTICATION_STRING'
          value: 'Authorization=AAD'
        }
      ]
    }
  }
}

resource ftpCreds 'Microsoft.Web/sites/basicPublishingCredentialsPolicies@2024-04-01' = {
  parent: fn
  name: 'ftp'
  properties: {
    allow: false
  }
}

resource scmCreds 'Microsoft.Web/sites/basicPublishingCredentialsPolicies@2024-04-01' = {
  parent: fn
  name: 'scm'
  properties: {
    allow: false
  }
}

resource stRoles 'Microsoft.Authorization/roleAssignments@2022-04-01' = [
  for r in [
    roles.blobDataOwner
    roles.queueDataContributor
    roles.tableDataContributor
  ]: {
    scope: st
    name: guid(st.id, fn.id, r)
    properties: {
      roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', r)
      principalId: fn.identity.principalId
      principalType: 'ServicePrincipal'
    }
  }
]

resource appiRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: appi
  name: guid(appi.id, fn.id, roles.monitoringMetricsPublisher)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roles.monitoringMetricsPublisher)
    principalId: fn.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

// HTTP routes need an Entra token. Event Grid webhook path stays key-protected (excluded from Easy Auth).
resource auth 'Microsoft.Web/sites/config@2024-04-01' = {
  parent: fn
  name: 'authsettingsV2'
  properties: {
    platform: {
      enabled: true
    }
    globalValidation: {
      requireAuthentication: true
      unauthenticatedClientAction: 'Return401'
      excludedPaths: [
        '/runtime/webhooks/eventgrid'
      ]
    }
    httpSettings: {
      requireHttps: true
    }
    identityProviders: {
      azureActiveDirectory: {
        enabled: true
        registration: {
          clientId: apiClientId
          openIdIssuer: '${environment().authentication.loginEndpoint}${tenant().tenantId}/v2.0'
        }
        validation: {
          allowedAudiences: [
            'api://${apiClientId}'
            apiClientId
          ]
          defaultAuthorizationPolicy: {
            allowedApplications: allowedClientAppIds
          }
        }
      }
    }
  }
}

output functionAppName string = fn.name
output storageAccountName string = st.name
