// Day 3 - Azure RBAC, custom role and PIM eligibility (Bicep replay of the portal lab)
// Subscription scope. Free: role definitions, assignments and PIM requests have no charge
// (PIM itself needs an Entra ID P2 licence).
//
// WHY A SCRATCH RESOURCE GROUP
//  Your portal build already holds the real assignments. Portal-made assignments and the
//  portal-made custom role have random GUID names, so redeploying the same model onto the
//  same scopes fails with RoleAssignmentExists / RoleDefinitionWithSameNameExists. The replay
//  therefore builds the identical model on rg-sc500-iam-bicep-cc, proves it, and is deleted.
//  The read-only verify-rbac.sh checks your real (portal) build.
//
// TEARDOWN (guide Part 9.4): delete the RG (removes its assignments and eligibilities), then
//  az role definition delete --name "NCES Network Diagnostics Operator (Bicep)"
targetScope = 'subscription'

param location string = 'canadacentral'

@description('Scratch resource group for the replay. Deleted the same session.')
param replayGroupName string = 'rg-sc500-iam-bicep-cc'

@description('Object ID of GRP-Cloud-SecOps.')
param secOpsGroupId string

@description('Object ID of GRP-Platform-Ops.')
param platformOpsGroupId string

@description('Object ID of GRP-Pathfinder-Developers.')
param developersGroupId string

@description('true = privileged roles become PIM ELIGIBLE (needs Entra ID P2). false = the same roles are ACTIVE (use when P2 is missing).')
param usePimEligibility bool = true

@description('How long the replay eligibilities live. They expire on their own even if teardown is forgotten.')
param eligibilityDuration string = 'P1D'

@description('Start time for eligibility requests. Leave the default.')
param startTime string = utcNow()

var replayRgId = '${subscription().id}/resourceGroups/${replayGroupName}'

resource replayRg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: replayGroupName
  location: location
  tags: {
    project: 'sc500-30d'
    day: '3'
    lifetime: 'delete-same-session'
  }
}

// Same permissions as scripts/roles/day-03-nces-network-diagnostics-operator.json,
// but assignable ONLY to the scratch group (narrowest possible AssignableScopes).
resource netDiagRole 'Microsoft.Authorization/roleDefinitions@2022-04-01' = {
  name: guid(subscription().id, 'nces-network-diagnostics-operator-bicep')
  properties: {
    roleName: 'NCES Network Diagnostics Operator (Bicep)'
    description: 'Read Azure networking configuration and run Network Watcher verification and troubleshooting without modifying network resources. Day 3 Bicep replay.'
    type: 'CustomRole'
    assignableScopes: [
      replayRgId
    ]
    permissions: [
      {
        actions: [
          'Microsoft.Network/*/read'
          'Microsoft.Compute/virtualMachines/read'
          'Microsoft.Compute/virtualMachineScaleSets/read'
          'Microsoft.Resources/subscriptions/resourceGroups/read'
          'Microsoft.Network/networkWatchers/connectivityCheck/action'
          'Microsoft.Network/networkWatchers/queryTroubleshootResult/action'
          'Microsoft.Network/networkWatchers/troubleshoot/action'
          'Microsoft.Network/networkWatchers/ipFlowVerify/action'
          'Microsoft.Network/networkWatchers/nextHop/action'
          'Microsoft.Network/networkWatchers/securityGroupView/action'
          'Microsoft.Network/networkWatchers/topology/action'
        ]
        notActions: []
        dataActions: []
        notDataActions: []
      }
    ]
  }
  dependsOn: [
    replayRg
  ]
}

module access 'modules/rg-access.bicep' = {
  name: 'd03-rg-access'
  scope: replayRg
  params: {
    secOpsGroupId: secOpsGroupId
    platformOpsGroupId: platformOpsGroupId
    developersGroupId: developersGroupId
    netDiagRoleId: netDiagRole.id
    usePimEligibility: usePimEligibility
    eligibilityDuration: eligibilityDuration
    startTime: startTime
  }
}

output replayGroup string = replayRg.name
output customRoleId string = netDiagRole.id
output assignmentModel array = access.outputs.model
