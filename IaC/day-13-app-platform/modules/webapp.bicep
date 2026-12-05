// Hardened Linux Web App on the FREE (F1) tier:
// HTTPS only, TLS 1.2+, FTPS disabled, basic-auth publishing off, managed identity,
// Key Vault reference, Easy Auth (Entra, 401 for anonymous, /health excluded), diagnostics.
param location string
param tags object
param suffix string
param apiClientId string
param allowedClientAppIds array
param keyVaultName string
param secretName string
param workspaceResourceId string
@description('When set, only this subnet (the App Gateway subnet) may reach the app.')
param appGwSubnetId string = ''
@description('App Gateway public IP. Also allowed, because service endpoints may not apply when the app is in another region than the gateway.')
param appGwPublicIp string = ''

var lockToAppGw = !empty(appGwSubnetId)

resource plan 'Microsoft.Web/serverfarms@2024-04-01' = {
  name: 'asp-sc500-d13-${suffix}'
  location: location
  tags: tags
  kind: 'linux'
  sku: {
    name: 'F1'
    tier: 'Free'
  }
  properties: {
    reserved: true
  }
}

resource site 'Microsoft.Web/sites@2024-04-01' = {
  name: 'app-sc500-pathfinder-${suffix}'
  location: location
  tags: tags
  kind: 'app,linux'
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    serverFarmId: plan.id
    httpsOnly: true
    clientAffinityEnabled: false
    publicNetworkAccess: 'Enabled'
    siteConfig: {
      linuxFxVersion: 'NODE|22-lts'
      appCommandLine: 'node server.js'
      minTlsVersion: '1.2'
      scmMinTlsVersion: '1.2'
      ftpsState: 'Disabled'
      http20Enabled: true
      remoteDebuggingEnabled: false
      healthCheckPath: '/health'
      ipSecurityRestrictionsDefaultAction: lockToAppGw ? 'Deny' : 'Allow'
      ipSecurityRestrictions: lockToAppGw
        ? [
            {
              name: 'allow-appgw-subnet'
              action: 'Allow'
              priority: 100
              vnetSubnetResourceId: appGwSubnetId
            }
            {
              name: 'allow-appgw-public-ip'
              action: 'Allow'
              priority: 110
              ipAddress: '${appGwPublicIp}/32'
            }
          ]
        : []
      scmIpSecurityRestrictionsUseMain: false
      appSettings: [
        {
          // Value is resolved by the platform using the managed identity; never stored in app config.
          name: 'PATHFINDER_SYNTHETIC_CONFIG'
          value: '@Microsoft.KeyVault(VaultName=${keyVaultName};SecretName=${secretName})'
        }
        {
          name: 'SCM_DO_BUILD_DURING_DEPLOYMENT'
          value: 'false'
        }
      ]
    }
  }
}

resource ftpCreds 'Microsoft.Web/sites/basicPublishingCredentialsPolicies@2024-04-01' = {
  parent: site
  name: 'ftp'
  properties: {
    allow: false
  }
}

resource scmCreds 'Microsoft.Web/sites/basicPublishingCredentialsPolicies@2024-04-01' = {
  parent: site
  name: 'scm'
  properties: {
    allow: false
  }
}

resource auth 'Microsoft.Web/sites/config@2024-04-01' = {
  parent: site
  name: 'authsettingsV2'
  properties: {
    platform: {
      enabled: true
    }
    globalValidation: {
      requireAuthentication: true
      unauthenticatedClientAction: 'Return401'
      excludedPaths: [
        '/health'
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

resource diag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  scope: site
  name: 'to-law-sc500-sec'
  properties: {
    workspaceId: workspaceResourceId
    logAnalyticsDestinationType: 'Dedicated'
    logs: [
      {
        categoryGroup: 'allLogs'
        enabled: true
      }
    ]
  }
}

output defaultHostName string = site.properties.defaultHostName
output principalId string = site.identity.principalId
output siteName string = site.name
