// Assigns the baseline initiative (audit) and the public IP deny policy to this resource group only.
param location string
param initiativeId string
param pipPolicyId string
param baselineEffect string
param diagnosticsEffect string
param logAnalyticsWorkspaceId string

var monitoringContributor = '749f88d5-cbae-40b8-bcfc-e573ddc772fa'
var logAnalyticsContributor = '92aaf0da-9dab-42b6-94a3-d43ce8d16293'

resource baseline 'Microsoft.Authorization/policyAssignments@2024-04-01' = {
  name: 'nces-bicep-baseline-audit'
  location: location                       // required because the assignment has a managed identity
  identity: { type: 'SystemAssigned' }     // used only by deployIfNotExists remediation
  properties: {
    displayName: 'NCES POC Security Baseline (Bicep replay) - audit'
    policyDefinitionId: initiativeId
    enforcementMode: 'Default'
    parameters: {
      effect: { value: baselineEffect }
      diagnosticsEffect: { value: diagnosticsEffect }
      logAnalytics: { value: logAnalyticsWorkspaceId }
    }
    nonComplianceMessages: [
      { message: 'NCES baseline: see labs/guided/day-05-guided.md for the control and the exception process.' }
    ]
  }
}

resource pipDeny 'Microsoft.Authorization/policyAssignments@2024-04-01' = {
  name: 'nces-bicep-deny-public-ip'
  properties: {
    displayName: 'NCES - Deny public IP without exception (Bicep replay)'
    policyDefinitionId: pipPolicyId
    nonComplianceMessages: [
      { message: 'Public IPs need tags ExceptionApproved=true and ExceptionExpiry=yyyy-mm-dd (future date) from an approved decision record.' }
    ]
  }
}

// Least privilege for remediation: exactly the roles the deployIfNotExists definition declares, at this RG only.
resource roles 'Microsoft.Authorization/roleAssignments@2022-04-01' = [for roleId in [ monitoringContributor, logAnalyticsContributor ]: {
  name: guid(resourceGroup().id, baseline.id, roleId)
  properties: {
    principalId: baseline.identity.principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleId)
  }
}]

output baselineAssignmentId string = baseline.id
output baselinePrincipalId string = baseline.identity.principalId
