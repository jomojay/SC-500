// Foundry resource (AIServices kind) + project + model deployment + RBAC + diagnostics.
param location string
param tags object
param accountName string
param projectName string
param workspaceResourceId string
param modelName string
param modelVersion string
param modelDeploymentName string
param modelCapacityK int
param labAdminPrincipalId string
param developerGroupPrincipalId string
param projectManagerPrincipalId string
param projectManagerRoleId string
param accountOwnerPrincipalId string
param accountOwnerRoleId string
param applyGuardrail bool
param guardrailName string

// "Foundry User" (formerly Azure AI User). Role IDs did not change with the 2026 rename.
var foundryUserRoleId = '53ca6127-db72-4b80-b1b0-d745d6d5456d'

resource account 'Microsoft.CognitiveServices/accounts@2025-06-01' = {
  name: accountName
  location: location
  tags: tags
  kind: 'AIServices'
  sku: {
    name: 'S0'
  }
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    allowProjectManagement: true // makes this a Foundry resource that can hold projects
    customSubDomainName: accountName // required for Entra ID (token) auth
    disableLocalAuth: true // no API keys: Entra ID only
    publicNetworkAccess: 'Enabled' // lab only; production = private endpoint, see guide Part 7
    networkAcls: {
      defaultAction: 'Allow'
    }
  }
}

resource project 'Microsoft.CognitiveServices/accounts/projects@2025-06-01' = {
  parent: account
  name: projectName
  location: location
  tags: tags
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    displayName: projectName
    description: 'Pathfinder Case Summary Agent purple-team project. Synthetic data only.'
  }
}

// Day 22: custom guardrail (content filter policy). Free. PII, groundedness and task adherence
// controls are configured in the Foundry portal (no stable ARM filter names for them yet).
var harmCategories = [
  'Hate'
  'Sexual'
  'Violence'
  'Selfharm'
]
var harmFilters = flatten(map(harmCategories, c => [
  {
    name: c
    enabled: true
    blocking: true
    severityThreshold: 'Medium' // blocks Medium and High. Day 22 tunes Violence from Low back to Medium.
    source: 'Prompt'
  }
  {
    name: c
    enabled: true
    blocking: true
    severityThreshold: 'Medium'
    source: 'Completion'
  }
]))
var shieldFilters = [
  {
    name: 'Jailbreak' // Prompt Shields: user prompt attack
    enabled: true
    blocking: true
    source: 'Prompt'
  }
  {
    name: 'Indirect Attack' // Prompt Shields: attacks hidden in <documents> content
    enabled: true
    blocking: true
    source: 'Prompt'
  }
  {
    name: 'Protected Material Text'
    enabled: true
    blocking: true
    source: 'Completion'
  }
  {
    name: 'Protected Material Code'
    enabled: true
    blocking: false // annotate only
    source: 'Completion'
  }
]

resource guardrail 'Microsoft.CognitiveServices/accounts/raiPolicies@2025-06-01' = if (applyGuardrail) {
  parent: account
  name: guardrailName
  properties: {
    basePolicyName: 'Microsoft.DefaultV2'
    mode: 'Default'
    contentFilters: concat(harmFilters, shieldFilters)
  }
}

resource deployment 'Microsoft.CognitiveServices/accounts/deployments@2025-06-01' = {
  parent: account
  name: modelDeploymentName
  sku: {
    name: 'GlobalStandard' // pay-per-token. Never ProvisionedManaged in this lab.
    capacity: modelCapacityK
  }
  properties: {
    model: {
      format: 'OpenAI'
      name: modelName
      version: modelVersion
    }
    versionUpgradeOption: 'NoAutoUpgrade'
    raiPolicyName: applyGuardrail ? guardrail.name : 'Microsoft.DefaultV2'
  }
}

resource adminFoundryUser 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: project
  name: guid(project.id, labAdminPrincipalId, foundryUserRoleId)
  properties: {
    principalId: labAdminPrincipalId
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', foundryUserRoleId)
    principalType: 'User'
  }
}

resource devFoundryUser 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(developerGroupPrincipalId)) {
  scope: project
  name: guid(project.id, developerGroupPrincipalId, foundryUserRoleId)
  properties: {
    principalId: developerGroupPrincipalId
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', foundryUserRoleId)
    principalType: 'Group'
  }
}

resource pmRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(projectManagerPrincipalId) && !empty(projectManagerRoleId)) {
  scope: project
  name: guid(project.id, projectManagerPrincipalId, projectManagerRoleId)
  properties: {
    principalId: projectManagerPrincipalId
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', projectManagerRoleId)
    principalType: 'User'
  }
}

resource ownerRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(accountOwnerPrincipalId) && !empty(accountOwnerRoleId)) {
  scope: account
  name: guid(account.id, accountOwnerPrincipalId, accountOwnerRoleId)
  properties: {
    principalId: accountOwnerPrincipalId
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', accountOwnerRoleId)
    principalType: 'User'
  }
}

resource diag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = if (!empty(workspaceResourceId)) {
  scope: account
  name: 'to-law-sc500-sec'
  properties: {
    workspaceId: workspaceResourceId
    logs: [
      {
        categoryGroup: 'allLogs' // Audit, RequestResponse, Trace, AzureOpenAIRequestUsage (no prompt text)
        enabled: true
      }
    ]
  }
}

output accountName string = account.name
output accountId string = account.id
output accountPrincipalId string = account.identity.principalId
output projectEndpoint string = 'https://${accountName}.services.ai.azure.com/api/projects/${projectName}'
output openAiEndpoint string = 'https://${accountName}.openai.azure.com'
output modelDeployment string = deployment.name
output guardrail string = applyGuardrail ? guardrailName : 'Microsoft.DefaultV2'
