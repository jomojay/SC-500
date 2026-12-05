// Empty Recovery Services vault + Resource Guard. Both are free until something is protected.
// Immutability is "Unlocked" (reversible) and enhanced (always-on) soft delete is OFF, so teardown stays possible.
param location string
param tags object
param suffix string = substring(uniqueString(resourceGroup().id), 0, 6)

resource vault 'Microsoft.RecoveryServices/vaults@2024-04-01' = {
  name: 'rsv-sc500-bicep-${suffix}'
  location: location
  tags: tags
  sku: { name: 'RS0', tier: 'Standard' }
  properties: {
    publicNetworkAccess: 'Enabled'                    // no private endpoint in a $0 lab; production: Disabled + PE
    securitySettings: {
      immutabilitySettings: { state: 'Unlocked' }     // NEVER 'Locked' in a lab: it is irreversible
      softDeleteSettings: {
        softDeleteState: 'Enabled'
        softDeleteRetentionPeriodInDays: 14
        enhancedSecurityState: 'Enabled'
      }
    }
  }
}

resource guard 'Microsoft.DataProtection/resourceGuards@2024-04-01' = {
  name: 'rg-guard-sc500-bicep-${suffix}'
  location: location
  tags: tags
  properties: {
    vaultCriticalOperationExclusionList: []           // protect every critical operation
  }
}

output vaultName string = vault.name
output resourceGuardId string = guard.id
