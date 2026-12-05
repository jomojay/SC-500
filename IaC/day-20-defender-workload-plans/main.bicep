// Day 20 - Defender workload protection plans (Bicep replay of the portal lab)
// Deploys a dedicated test storage account into its OWN resource group, protects only that account
// with Defender for Storage (resource level, malware scanning capped), and optionally manages
// the subscription-level Key Vault / Resource Manager / SQL plans.
//
// Teardown (see the guide, Part 12.4):
//   az group delete -n rg-sc500-d20-bicep-cc --yes --no-wait      (removes the account AND its resource-level plan)
//   az deployment sub create ... -p manageSubscriptionPlans=true subscriptionPlanTier=Free   (plans off)
targetScope = 'subscription'

@description('Region for the test storage account.')
param location string = 'canadacentral'

@description('Resource group for the Bicep replay. Delete it when done.')
param resourceGroupName string = 'rg-sc500-d20-bicep-cc'

@description('Object ID of the person running the EICAR test (gets Storage Blob Data Owner on the test account only, to upload and read scan tags). az ad signed-in-user show --query id -o tsv')
param testerPrincipalId string

@description('Turn Defender for Storage ON for the test account only (about USD 10/account/month, billed hourly).')
param enableDefenderForStorage bool = false

@description('Turn on-upload malware scanning on. Billed per GB scanned from day one, even inside a trial.')
param enableMalwareScanning bool = true

@description('Monthly malware scanning cap for the account, in GB. Keeps a mistake cheap.')
@minValue(1)
param malwareCapGBPerMonth int = 10

@description('Resource ID of law-sc500-sec-cc. Empty = no diagnostic settings.')
param workspaceResourceId string = ''

@description('Manage the subscription-level Key Vault, Resource Manager and Azure SQL plans from this template. false = leave them as they are.')
param manageSubscriptionPlans bool = false

@description('Tier to set on those plans when manageSubscriptionPlans = true. Standard = on (30-day trial per plan if never used), Free = off.')
@allowed([
  'Standard'
  'Free'
])
param subscriptionPlanTier string = 'Free'

@description('Include Azure SQL (SqlServers) in the managed plans. Only useful while the Day 11 SQL server exists.')
param includeSqlPlan bool = false

var tags = {
  project: 'sc500'
  day: '20'
  lifetime: 'delete-same-session'
  deployedBy: 'bicep'
}

resource rg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: resourceGroupName
  location: location
  tags: tags
}

module storageTest 'modules/storage-defender.bicep' = {
  scope: rg
  name: 'd20-storage-defender'
  params: {
    location: location
    tags: tags
    testerPrincipalId: testerPrincipalId
    enableDefenderForStorage: enableDefenderForStorage
    enableMalwareScanning: enableMalwareScanning
    malwareCapGBPerMonth: malwareCapGBPerMonth
    workspaceResourceId: workspaceResourceId
  }
}

// ---------- Subscription-level plans (fixed pricing models; legacy per-transaction plans are blocked since 2026-07) ----------
resource keyVaultPlan 'Microsoft.Security/pricings@2024-01-01' = if (manageSubscriptionPlans) {
  name: 'KeyVaults'
  properties: subscriptionPlanTier == 'Standard'
    ? {
        pricingTier: 'Standard'
        subPlan: 'PerKeyVault'
      }
    : {
        pricingTier: 'Free'
      }
}

resource armPlan 'Microsoft.Security/pricings@2024-01-01' = if (manageSubscriptionPlans) {
  name: 'Arm'
  dependsOn: [
    keyVaultPlan
  ]
  properties: subscriptionPlanTier == 'Standard'
    ? {
        pricingTier: 'Standard'
        subPlan: 'PerSubscription'
      }
    : {
        pricingTier: 'Free'
      }
}

resource sqlPlan 'Microsoft.Security/pricings@2024-01-01' = if (manageSubscriptionPlans && includeSqlPlan) {
  name: 'SqlServers'
  dependsOn: [
    armPlan
  ]
  properties: {
    pricingTier: subscriptionPlanTier
  }
}

output resourceGroupName string = rg.name
output storageAccountName string = storageTest.outputs.storageAccountName
output testContainer string = storageTest.outputs.containerName
output defenderForStorageEnabled bool = enableDefenderForStorage
