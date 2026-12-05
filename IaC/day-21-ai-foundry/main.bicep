// Days 21-26 - Microsoft Foundry secure foundation (Bicep replay of the portal lab)
// Day 21: Foundry resource + project + one pay-per-token deployment + least-privilege RBAC + diagnostics.
// Later days switch on more modules in this same folder (guardrail, APIM AI gateway).
// Deploys into a SEPARATE resource group so it never touches the portal build.
// Teardown: az group delete -n rg-sc500-ai-bicep-eus2 --yes --no-wait  (then purge the soft-deleted account, see the guide)
targetScope = 'subscription'

@description('Region. East US 2 supports the broadest evaluation and cloud red-teaming feature set.')
param location string = 'eastus2'

@description('Resource group for the Bicep replay. Delete it when done.')
param resourceGroupName string = 'rg-sc500-ai-bicep-eus2'

@description('Foundry project name.')
param projectName string = 'case-agent-purple'

@description('Resource ID of law-sc500-sec-cc (Day 13). Empty string = no diagnostic setting.')
param workspaceResourceId string = ''

@description('Model to deploy. Must be offered as GlobalStandard in the region (check: az cognitiveservices model list -l eastus2).')
param modelName string = 'gpt-4.1-mini'
param modelVersion string = '2025-04-14'

@description('Deployment name used by the scripts (MODEL_DEPLOYMENT).')
param modelDeploymentName string = 'gpt-41-mini'

@description('Capacity in thousands of tokens per minute. 10 = 10K TPM, a hard cost brake for the lab.')
@minValue(1)
@maxValue(50)
param modelCapacityK int = 10

@description('Object ID of YOU (the lab admin). Gets Foundry User on the project so the scripts can run. Subscription Owner has no data-plane rights.')
param labAdminPrincipalId string

@description('Object ID of GRP-Pathfinder-Developers (Day 2). Gets Foundry User on the project only.')
param developerGroupPrincipalId string = ''

@description('Object ID of the project manager (Day 2 security.operator). Empty = skip.')
param projectManagerPrincipalId string = ''

@description('Role definition GUID of "Foundry Project Manager". Get it with: az role definition list --name "Foundry Project Manager" --query [0].name -o tsv')
param projectManagerRoleId string = ''

@description('Object ID of the account owner (Day 2 platform.operator). Empty = skip.')
param accountOwnerPrincipalId string = ''

@description('Role definition GUID of "Foundry Account Owner". Get it with: az role definition list --name "Foundry Account Owner" --query [0].name -o tsv')
param accountOwnerRoleId string = ''

@description('Day 22: create gr-case-agent-restricted and attach it to the deployment (agents inherit it). Free.')
param applyGuardrail bool = true

param guardrailName string = 'gr-case-agent-restricted'

@description('Day 25: deploy APIM Basic v2 AI gateway. COSTS ~USD 0.21/hour. Set true only inside the timed window, then delete.')
param deployApim bool = false

@description('Day 25: publisher email for APIM (required by the service).')
param apimPublisherEmail string = ''

@description('Day 25: client ID of Pathfinder-Case-API (Day 4); the gateway accepts only tokens for this API with scope Case.Read.')
param apiClientId string = ''

@description('Day 25: add the llm-content-safety block. Set true on a second deployment, after giving the content-safety backend managed-identity credentials in the portal.')
param enableContentSafetyPolicy bool = false

var tags = {
  project: 'sc500'
  days: '21-26'
  dataClass: 'synthetic-only'
  deployedBy: 'bicep'
}
var suffix = take(uniqueString(subscription().id, resourceGroupName), 6)

resource rg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: resourceGroupName
  location: location
  tags: tags
}

module foundry 'modules/foundry.bicep' = {
  scope: rg
  name: 'd21-foundry'
  params: {
    location: location
    tags: tags
    accountName: 'aif-sc500-case-${suffix}'
    projectName: projectName
    workspaceResourceId: workspaceResourceId
    modelName: modelName
    modelVersion: modelVersion
    modelDeploymentName: modelDeploymentName
    modelCapacityK: modelCapacityK
    labAdminPrincipalId: labAdminPrincipalId
    developerGroupPrincipalId: developerGroupPrincipalId
    projectManagerPrincipalId: projectManagerPrincipalId
    projectManagerRoleId: projectManagerRoleId
    accountOwnerPrincipalId: accountOwnerPrincipalId
    accountOwnerRoleId: accountOwnerRoleId
    applyGuardrail: applyGuardrail
    guardrailName: guardrailName
  }
}

module apim 'modules/apim.bicep' = if (deployApim) {
  scope: rg
  name: 'd25-apim'
  params: {
    location: location
    tags: union(tags, { lifetime: 'delete-same-session' })
    apimName: 'apim-sc500-ai-${suffix}'
    publisherEmail: apimPublisherEmail
    foundryAccountName: foundry.outputs.accountName
    modelDeploymentName: foundry.outputs.modelDeployment
    tenantId: tenant().tenantId
    apiClientId: apiClientId
    workspaceResourceId: workspaceResourceId
    contentSafetyName: 'cs-sc500-ai-${suffix}'
    enableContentSafetyPolicy: enableContentSafetyPolicy
  }
}

output resourceGroup string = rg.name
output accountName string = foundry.outputs.accountName
output projectEndpoint string = foundry.outputs.projectEndpoint
output openAiEndpoint string = foundry.outputs.openAiEndpoint
output modelDeployment string = foundry.outputs.modelDeployment
output guardrail string = foundry.outputs.guardrail
output apimChatUrl string = deployApim ? apim!.outputs.chatUrl : ''
