// Day 5 replay: NCES POC Security Baseline as code, in its own resource group.
// Cost: US$0 with defaults. Policy, initiatives, assignments, locks, an empty Recovery Services vault and a
// Resource Guard are free. The only meter is the optional exception public IP (about US$0.005/hour): delete it.
//
//   az deployment sub what-if  -l canadacentral -f main.bicep -p main.bicepparam
//   az deployment sub create   -l canadacentral -f main.bicep -p main.bicepparam
targetScope = 'subscription'

@description('Region for the resource group, the assignment identity and optional resources.')
param location string = 'canadacentral'

@description('Dedicated replay resource group. Assignments are scoped here, so the replay never touches Days 1-30 resources.')
param rgName string = 'rg-sc500-gov-bicep-cc'

@description('Prefix for policy definition and initiative names, so they sit beside (not over) the portal-built ones.')
param namePrefix string = 'nces-bicep'

@description('Effect for every audit-capable policy in the initiative. Keep Audit for the observation period.')
@allowed([ 'Audit', 'Deny', 'Disabled' ])
param baselineEffect string = 'Audit'

@description('Resource ID of law-sc500-sec-cc. Empty = the Key Vault diagnostics (deployIfNotExists) policy is set to Disabled.')
param logAnalyticsWorkspaceId string = ''

@description('Deploy an empty Recovery Services vault (immutability Unlocked, soft delete on) and a Resource Guard. Free while empty.')
param deployBackup bool = false

@description('Deploy one public IP that satisfies the exception policy. Costs about US$0.005/hour: delete it after the test.')
param deployExceptionPublicIp bool = false

@description('Expiry date (yyyy-mm-dd) written on the exception public IP. Must be in the future.')
param exceptionExpiry string = '2026-12-31'

@description('Apply a CanNotDelete lock to the replay RG. Remove it before teardown.')
param deployLock bool = false

param tags object = {
  project: 'sc500-30d'
  owner: 'student'
  environment: 'lab'
  lab: 'day05-bicep'
}

var locDef = loadJsonContent('policies/nces-allowed-locations-ai-exception.json')
var tagDef = loadJsonContent('policies/nces-require-tags.json')
var pipDef = loadJsonContent('policies/nces-deny-public-ip-without-exception.json')

var builtIn = {
  secureTransfer: '404c3081-a854-4457-ae30-26a93ef643f9'       // Secure transfer to storage accounts should be enabled
  storagePublicAccess: 'b2982f36-99f2-4db5-8eff-283140c09693'  // Storage accounts should disable public network access
  kvPublicAccess: '55615ac9-af46-4a59-874e-391cc3dfb490'       // Azure Key Vault should have firewall enabled or public network access disabled
  sqlPublicAccess: '1b8ca024-1d5c-4dec-8995-b1a932b41780'      // Public network access on Azure SQL Database should be disabled
  kvSoftDelete: '1e66c121-a66a-4b1f-9b83-0fd99bf0fc2d'         // Key vaults should have soft delete enabled
  kvPurgeProtection: '0b60c0b2-2dc2-4e1c-b5c9-abbed971de53'    // Key vaults should have deletion protection enabled
  kvDiagnostics: 'bef3f64c-5290-43b7-85b0-9b254eef4c47'        // Deploy Diagnostic Settings for Key Vault to Log Analytics workspace
}
var hasWorkspace = !empty(logAnalyticsWorkspaceId)

resource rg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: rgName
  location: location
  tags: tags
}

resource locPolicy 'Microsoft.Authorization/policyDefinitions@2023-04-01' = {
  name: '${namePrefix}-allowed-locations-ai-exception'
  properties: union(locDef, { policyType: 'Custom' })
}

resource tagPolicy 'Microsoft.Authorization/policyDefinitions@2023-04-01' = {
  name: '${namePrefix}-require-tags'
  properties: union(tagDef, { policyType: 'Custom' })
}

resource pipPolicy 'Microsoft.Authorization/policyDefinitions@2023-04-01' = {
  name: '${namePrefix}-deny-public-ip-without-exception'
  properties: union(pipDef, { policyType: 'Custom' })
}

resource initiative 'Microsoft.Authorization/policySetDefinitions@2023-04-01' = {
  name: '${namePrefix}-poc-security-baseline'
  properties: {
    displayName: 'NCES POC Security Baseline (Bicep replay)'
    description: 'Day 5 baseline: locations, tags, storage transport and network exposure, Key Vault recoverability, Key Vault diagnostics.'
    policyType: 'Custom'
    metadata: { category: 'Security Center', version: '1.0.0' }
    parameters: {
      effect: { type: 'String', defaultValue: 'Audit', allowedValues: [ 'Audit', 'Deny', 'Disabled' ] }
      diagnosticsEffect: { type: 'String', defaultValue: 'DeployIfNotExists', allowedValues: [ 'DeployIfNotExists', 'Disabled' ] }
      logAnalytics: { type: 'String', defaultValue: '' }
    }
    policyDefinitions: [
      { policyDefinitionReferenceId: 'allowedLocations', policyDefinitionId: locPolicy.id, parameters: { effect: { value: '[parameters(\'effect\')]' } } }
      { policyDefinitionReferenceId: 'requiredTags', policyDefinitionId: tagPolicy.id, parameters: { effect: { value: '[parameters(\'effect\')]' } } }
      { policyDefinitionReferenceId: 'storageSecureTransfer', policyDefinitionId: tenantResourceId('Microsoft.Authorization/policyDefinitions', builtIn.secureTransfer), parameters: { effect: { value: '[parameters(\'effect\')]' } } }
      { policyDefinitionReferenceId: 'storagePublicNetworkAccess', policyDefinitionId: tenantResourceId('Microsoft.Authorization/policyDefinitions', builtIn.storagePublicAccess), parameters: { effect: { value: '[parameters(\'effect\')]' } } }
      { policyDefinitionReferenceId: 'keyVaultPublicNetworkAccess', policyDefinitionId: tenantResourceId('Microsoft.Authorization/policyDefinitions', builtIn.kvPublicAccess), parameters: { effect: { value: '[parameters(\'effect\')]' } } }
      { policyDefinitionReferenceId: 'sqlPublicNetworkAccess', policyDefinitionId: tenantResourceId('Microsoft.Authorization/policyDefinitions', builtIn.sqlPublicAccess), parameters: { effect: { value: '[parameters(\'effect\')]' } } }
      { policyDefinitionReferenceId: 'keyVaultSoftDelete', policyDefinitionId: tenantResourceId('Microsoft.Authorization/policyDefinitions', builtIn.kvSoftDelete), parameters: { effect: { value: '[parameters(\'effect\')]' } } }
      { policyDefinitionReferenceId: 'keyVaultPurgeProtection', policyDefinitionId: tenantResourceId('Microsoft.Authorization/policyDefinitions', builtIn.kvPurgeProtection), parameters: { effect: { value: '[parameters(\'effect\')]' } } }
      { policyDefinitionReferenceId: 'keyVaultDiagnostics', policyDefinitionId: tenantResourceId('Microsoft.Authorization/policyDefinitions', builtIn.kvDiagnostics), parameters: { effect: { value: '[parameters(\'diagnosticsEffect\')]' }, logAnalytics: { value: '[parameters(\'logAnalytics\')]' } } }
    ]
  }
}

module assign 'modules/assignments.bicep' = {
  name: 'day05-assignments'
  scope: rg
  params: {
    location: location
    initiativeId: initiative.id
    pipPolicyId: pipPolicy.id
    baselineEffect: baselineEffect
    diagnosticsEffect: hasWorkspace ? 'DeployIfNotExists' : 'Disabled'
    logAnalyticsWorkspaceId: logAnalyticsWorkspaceId
  }
}

// The deployIfNotExists identity also needs Log Analytics Contributor where the workspace lives.
module workspaceRole 'modules/workspace-role.bicep' = if (hasWorkspace) {
  name: 'day05-dine-workspace-role'
  scope: resourceGroup(hasWorkspace ? split(logAnalyticsWorkspaceId, '/')[4] : rgName)
  params: {
    principalId: assign.outputs.baselinePrincipalId
    workspaceName: hasWorkspace ? last(split(logAnalyticsWorkspaceId, '/')) : 'none'
  }
}

module backup 'modules/backup.bicep' = if (deployBackup) {
  name: 'day05-backup'
  scope: rg
  params: {
    location: location
    tags: tags
  }
}

module exceptionPip 'modules/exception-pip.bicep' = if (deployExceptionPublicIp) {
  name: 'day05-exception-pip'
  scope: rg
  dependsOn: [ assign ]
  params: {
    location: location
    tags: union(tags, { ExceptionApproved: 'true', ExceptionExpiry: exceptionExpiry, ExceptionTicket: 'DR-005-lab' })
  }
}

module lock 'modules/lock.bicep' = if (deployLock) {
  name: 'day05-lock'
  scope: rg
}

output resourceGroup string = rg.name
output initiativeId string = initiative.id
output pipPolicyId string = pipPolicy.id
output baselineAssignmentId string = assign.outputs.baselineAssignmentId
