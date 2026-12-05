// Day 3 role model on one resource group: active where standing access is acceptable,
// PIM-eligible (or active when usePimEligibility = false) for anything privileged.
param secOpsGroupId string
param platformOpsGroupId string
param developersGroupId string
param netDiagRoleId string
param usePimEligibility bool
param eligibilityDuration string
param startTime string

// Built-in role definition IDs (identical in every tenant)
var roles = {
  reader: 'acdd72a7-3385-48ef-bd42-f606fba81ae7'
  contributor: 'b24988ac-6180-42a0-ad2c-20f7382dd24c'
  securityReader: '39bc4728-0917-49c7-9d2c-d95423bc2eb4'
}
var readerId = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roles.reader)
var contributorId = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roles.contributor)
var securityReaderId = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roles.securityReader)

// Standing (active) access: developers can read data-plane-free metadata only.
var activeModel = [
  { principalId: developersGroupId, roleId: readerId, label: 'Developers: Reader (active)' }
]

// Privileged access: eligible in PIM, never standing.
var privilegedModel = [
  { principalId: platformOpsGroupId, roleId: contributorId, label: 'Platform Ops: Contributor' }
  { principalId: developersGroupId, roleId: contributorId, label: 'Developers: Contributor' }
  { principalId: secOpsGroupId, roleId: securityReaderId, label: 'SecOps: Security Reader' }
  { principalId: secOpsGroupId, roleId: netDiagRoleId, label: 'SecOps: NCES Network Diagnostics Operator (Bicep)' }
]

resource active 'Microsoft.Authorization/roleAssignments@2022-04-01' = [for a in concat(activeModel, usePimEligibility ? [] : privilegedModel): {
  name: guid(resourceGroup().id, a.principalId, a.roleId)
  properties: {
    principalId: a.principalId
    principalType: 'Group'
    roleDefinitionId: a.roleId
    description: a.label
  }
}]

resource eligible 'Microsoft.Authorization/roleEligibilityScheduleRequests@2022-04-01-preview' = [for a in (usePimEligibility ? privilegedModel : []): {
  // Name includes the start time so a re-run makes a new request instead of colliding.
  name: guid(resourceGroup().id, a.principalId, a.roleId, startTime)
  properties: {
    principalId: a.principalId
    roleDefinitionId: a.roleId
    requestType: 'AdminAssign'
    justification: 'Day 3 Bicep replay: ${a.label}'
    scheduleInfo: {
      startDateTime: startTime
      expiration: {
        type: 'AfterDuration'
        duration: eligibilityDuration
      }
    }
  }
}]

output model array = concat(
  map(activeModel, a => '${a.label}'),
  map(privilegedModel, a => '${a.label} -> ${usePimEligibility ? 'ELIGIBLE (${eligibilityDuration})' : 'ACTIVE'}')
)
