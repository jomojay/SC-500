// Day 25: API Management Basic v2 as the AI gateway in front of the Foundry deployment.
// COST: Basic v2 ~USD 0.21/hour (~USD 5/day). Deploy inside a timed window and delete the same day.
param location string
param tags object
param apimName string
param publisherEmail string
param foundryAccountName string
param modelDeploymentName string
param tenantId string
param apiClientId string
param workspaceResourceId string
param contentSafetyName string

@description('Include the llm-content-safety block. Only after the content-safety backend has managed-identity credentials (portal step).')
param enableContentSafetyPolicy bool

var cognitiveServicesOpenAiUser = '5e0bd9bd-7b93-4f28-af87-19fc36ad61bd' // inference only
var cognitiveServicesUser = 'a97b65f3-24c7-4388-baec-2e87135dc908' // needed for Content Safety calls

resource foundry 'Microsoft.CognitiveServices/accounts@2025-06-01' existing = {
  name: foundryAccountName
}

// Separate free-tier Content Safety resource, so APIM never needs broad rights on the Foundry resource.
resource contentSafety 'Microsoft.CognitiveServices/accounts@2025-06-01' = {
  name: contentSafetyName
  location: location
  tags: tags
  kind: 'ContentSafety'
  sku: {
    name: 'F0' // free: 5K text records/month. Only one F0 per subscription; switch to S0 if F0 is taken.
  }
  properties: {
    customSubDomainName: contentSafetyName
    disableLocalAuth: true
    publicNetworkAccess: 'Enabled'
  }
}

resource apim 'Microsoft.ApiManagement/service@2024-05-01' = {
  name: apimName
  location: location
  tags: tags
  sku: {
    name: 'BasicV2'
    capacity: 1
  }
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    publisherEmail: publisherEmail
    publisherName: 'NCES SC-500 lab'
  }
}

resource miOpenAiUser 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: foundry
  name: guid(foundry.id, apim.id, cognitiveServicesOpenAiUser)
  properties: {
    principalId: apim.identity.principalId
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', cognitiveServicesOpenAiUser)
    principalType: 'ServicePrincipal'
  }
}

resource miContentSafetyUser 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: contentSafety
  name: guid(contentSafety.id, apim.id, cognitiveServicesUser)
  properties: {
    principalId: apim.identity.principalId
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', cognitiveServicesUser)
    principalType: 'ServicePrincipal'
  }
}

resource backendFoundry 'Microsoft.ApiManagement/service/backends@2024-05-01' = {
  parent: apim
  name: 'foundry-openai'
  properties: {
    protocol: 'http'
    url: 'https://${foundryAccountName}.openai.azure.com' // operation paths start with /openai/...
    description: 'Foundry Azure OpenAI endpoint (MI auth set in policy)'
  }
}

resource backendContentSafety 'Microsoft.ApiManagement/service/backends@2024-05-01' = {
  parent: apim
  name: 'content-safety'
  properties: {
    protocol: 'http'
    url: 'https://${contentSafetyName}.cognitiveservices.azure.com'
    description: 'Azure AI Content Safety for llm-content-safety. Set Authorization credentials = Managed identity in the portal (not in the ARM schema yet).'
  }
}

resource api 'Microsoft.ApiManagement/service/apis@2024-05-01' = {
  parent: apim
  name: 'case-agent-ai'
  properties: {
    displayName: 'case-agent-ai'
    path: 'ai'
    protocols: [
      'https'
    ]
    subscriptionRequired: false // identity comes from the Entra token, not a shared key
  }
}

resource chatOp 'Microsoft.ApiManagement/service/apis/operations@2024-05-01' = {
  parent: api
  name: 'chat-completions'
  properties: {
    displayName: 'Creates a chat completion'
    method: 'POST'
    urlTemplate: '/openai/deployments/{deployment-id}/chat/completions'
    templateParameters: [
      {
        name: 'deployment-id'
        type: 'string'
        required: true
        values: [
          modelDeploymentName
        ]
      }
    ]
  }
}

var rawPolicy = loadTextContent('../policies/ai-gateway-policy.xml')
var csStart = indexOf(rawPolicy, '<!-- CS-BEGIN -->')
var csEnd = indexOf(rawPolicy, '<!-- CS-END -->')
var selectedPolicy = enableContentSafetyPolicy ? rawPolicy : '${substring(rawPolicy, 0, csStart)}${substring(rawPolicy, csEnd)}'
var policyXml = replace(replace(replace(replace(selectedPolicy,
  '__TENANT_ID__', tenantId),
  '__API_CLIENT_ID__', apiClientId),
  '__BACKEND_ID__', backendFoundry.name),
  '__CS_BACKEND_ID__', backendContentSafety.name)

resource apiPolicy 'Microsoft.ApiManagement/service/apis/policies@2024-05-01' = {
  parent: api
  name: 'policy'
  properties: {
    format: 'rawxml'
    value: policyXml
  }
}

resource logger 'Microsoft.ApiManagement/service/loggers@2024-05-01' = {
  parent: apim
  name: 'azuremonitor'
  properties: {
    loggerType: 'azureMonitor'
    isBuffered: true
  }
}

resource apiDiagnostics 'Microsoft.ApiManagement/service/apis/diagnostics@2024-05-01' = {
  parent: api
  name: 'azuremonitor'
  properties: {
    loggerId: logger.id
    alwaysLog: 'allErrors'
    logClientIp: true
    verbosity: 'information'
    sampling: {
      samplingType: 'fixed'
      percentage: 100
    }
  }
}

resource diag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = if (!empty(workspaceResourceId)) {
  scope: apim
  name: 'to-law-sc500-sec'
  properties: {
    workspaceId: workspaceResourceId
    logAnalyticsDestinationType: 'Dedicated' // resource-specific tables: ApiManagementGatewayLogs, ApiManagementGatewayLlmLog
    logs: [
      {
        categoryGroup: 'allLogs'
        enabled: true
      }
    ]
  }
}

output apimName string = apim.name
output gatewayUrl string = apim.properties.gatewayUrl
output chatUrl string = '${apim.properties.gatewayUrl}/ai/openai/deployments/${modelDeploymentName}/chat/completions?api-version=2024-10-21'
