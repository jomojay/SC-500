// Day 17 - AKS Workload Identity + Key Vault CSI (Bicep replay of the portal lab).
// Deploys INTO the Day 16 replay resource group (rg-sc500-aks-bicep-cc), next to aks-sc500-bicep-cc.
// Creates its own private-only lab Key Vault so the Day 10 vault is never touched.
// Teardown: deleted together with the Day 16 replay RG; then purge the soft-deleted vault (see the guide).
targetScope = 'resourceGroup'

param location string = resourceGroup().location

@description('Day 16 replay cluster name.')
param aksName string = 'aks-sc500-bicep-cc'

@description('Day 16 replay VNet and private endpoint subnet.')
param vnetName string = 'vnet-aks-bicep'
param privateEndpointSubnetName string = 'snet-aks-pe'

@description('Kubernetes namespace and service account that may use the identity (federated subject).')
param namespace string = 'pathfinder'
param serviceAccountName string = 'pathfinder-api'

@description('Name of the synthetic secret.')
param secretName string = 'pathfinder-synthetic-config'

@description('Synthetic value. Defaults to a random GUID generated at deploy time, so no value is ever written in a file.')
@secure()
param syntheticSecretValue string = newGuid()

@description('Lab default false so the vault name can be purged and reused. Production: true.')
param enablePurgeProtection bool = false

@description('Deploy time; used to set the secret expiry 30 days out.')
param deployTime string = utcNow()

var tags = {
  project: 'sc500'
  day: '17'
  lifetime: 'delete-after-day-18'
  deployedBy: 'bicep'
}
var suffix = take(uniqueString(resourceGroup().id), 6)
var kvName = 'kv-sc500-b${suffix}'
var keyVaultSecretsUser = '4633458b-17de-408a-b874-0445c86b69e6'

resource aks 'Microsoft.ContainerService/managedClusters@2024-09-01' existing = {
  name: aksName
}

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' existing = {
  name: vnetName
}

resource peSubnet 'Microsoft.Network/virtualNetworks/subnets@2024-05-01' existing = {
  parent: vnet
  name: privateEndpointSubnetName
}

// 1. Identity for the API pod
resource apiId 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: 'id-sc500-pathfinder-api'
  location: location
  tags: tags
}

// 2. Trust ONLY tokens issued by this cluster for this namespace/service account
resource fic 'Microsoft.ManagedIdentity/userAssignedIdentities/federatedIdentityCredentials@2023-01-31' = {
  parent: apiId
  name: 'fic-${aksName}-${serviceAccountName}'
  properties: {
    issuer: aks.properties.oidcIssuerProfile.issuerURL
    subject: 'system:serviceaccount:${namespace}:${serviceAccountName}'
    audiences: [
      'api://AzureADTokenExchange'
    ]
  }
}

// 3. Private-only Key Vault with Azure RBAC
resource kv 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: kvName
  location: location
  tags: tags
  properties: {
    tenantId: tenant().tenantId
    sku: {
      family: 'A'
      name: 'standard'
    }
    enableRbacAuthorization: true
    enableSoftDelete: true
    softDeleteRetentionInDays: 7
    enablePurgeProtection: enablePurgeProtection ? true : null
    publicNetworkAccess: 'Disabled'
    networkAcls: {
      defaultAction: 'Deny'
      bypass: 'None'
    }
  }
}

resource secret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: secretName
  properties: {
    value: syntheticSecretValue
    contentType: 'synthetic-lab-value'
    attributes: {
      exp: dateTimeToEpoch(dateTimeAdd(deployTime, 'P30D'))
    }
  }
}

// 4. Least privilege: read THIS secret only (not every secret in the vault)
resource secretReader 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(secret.id, apiId.id, keyVaultSecretsUser)
  scope: secret
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', keyVaultSecretsUser)
    principalId: apiId.properties.principalId
    principalType: 'ServicePrincipal'
    description: 'pathfinder-api pod reads one synthetic secret via Workload Identity'
  }
}

// 5. Private endpoint + private DNS so nodes resolve the vault to a private IP
resource zone 'Microsoft.Network/privateDnsZones@2024-06-01' = {
  name: 'privatelink.vaultcore.azure.net'
  location: 'global'
  tags: tags
}

resource zoneLink 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2024-06-01' = {
  parent: zone
  name: 'link-${vnetName}'
  location: 'global'
  properties: {
    virtualNetwork: {
      id: vnet.id
    }
    registrationEnabled: false
  }
}

resource pe 'Microsoft.Network/privateEndpoints@2024-05-01' = {
  name: 'pe-${kvName}'
  location: location
  tags: tags
  properties: {
    subnet: {
      id: peSubnet.id
    }
    privateLinkServiceConnections: [
      {
        name: 'vault'
        properties: {
          privateLinkServiceId: kv.id
          groupIds: [
            'vault'
          ]
        }
      }
    ]
  }
}

resource peDns 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2024-05-01' = {
  parent: pe
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'vaultcore'
        properties: {
          privateDnsZoneId: zone.id
        }
      }
    ]
  }
}

output keyVaultName string = kv.name
output secretName string = secret.name
output uamiClientId string = apiId.properties.clientId
output uamiPrincipalId string = apiId.properties.principalId
output tenantId string = tenant().tenantId
output federatedSubject string = fic.properties.subject
