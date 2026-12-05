// Day 4 replay: Pathfinder-Case-API as code with the Microsoft Graph Bicep extension.
// Creates NO Azure resources and costs nothing. It writes Entra objects only:
//   1. API app registration + service principal (scope Case.Read, app role Case.Process, v2 tokens, no secret)
//   2. A worker (client) app + service principal that is granted ONLY Case.Process (admin consent as code)
//   3. Optional federated identity credential so a managed identity can act as the worker: still no secret
// Names end in "-IaC" so the replay never collides with the portal-built Pathfinder-Case-API that Days 13 and 25 use.
// Deploy to any resource group you own (Graph objects are tenant-wide; the RG only hosts the deployment record):
//   az deployment group create -g rg-sc500-core-cc -f main.bicep -p main.bicepparam

extension microsoftGraphV1

@description('Suffix added to display and unique names so the replay does not collide with the portal objects.')
param nameSuffix string = 'IaC'

@description('Optional: principal (object) ID of a user-assigned managed identity that may act as the worker app through a federated credential. Empty = skip.')
param workerManagedIdentityPrincipalId string = ''

var apiName = 'Pathfinder-Case-API-${nameSuffix}'
var workerName = 'Pathfinder-Case-Worker-${nameSuffix}'
var caseReadScopeId = guid(subscription().id, apiName, 'Case.Read')
var caseProcessRoleId = guid(subscription().id, apiName, 'Case.Process')

resource api 'Microsoft.Graph/applications@v1.0' = {
  uniqueName: toLower(apiName)
  displayName: apiName
  signInAudience: 'AzureADMyOrg'                // single tenant
  identifierUris: [ 'api://${tenant().tenantId}/${toLower(apiName)}' ]
  api: {
    requestedAccessTokenVersion: 2
    oauth2PermissionScopes: [
      {
        id: caseReadScopeId
        value: 'Case.Read'
        type: 'Admin'                           // only an admin can consent: case notes are sensitive
        isEnabled: true
        adminConsentDisplayName: 'Read Pathfinder cases'
        adminConsentDescription: 'Allows the app to read Pathfinder case records on behalf of the signed-in user.'
        userConsentDisplayName: 'Read your Pathfinder cases'
        userConsentDescription: 'Allows the app to read Pathfinder case records you can access.'
      }
    ]
  }
  appRoles: [
    {
      id: caseProcessRoleId
      value: 'Case.Process'
      displayName: 'Process Pathfinder cases'
      description: 'Daemon/worker permission to process case records without a signed-in user.'
      allowedMemberTypes: [ 'Application' ]
      isEnabled: true
    }
  ]
  // No passwordCredentials and no keyCredentials: the API never authenticates as itself.
}

resource apiSp 'Microsoft.Graph/servicePrincipals@v1.0' = {
  appId: api.appId
  appRoleAssignmentRequired: true              // only assigned callers get tokens for the API
}

resource worker 'Microsoft.Graph/applications@v1.0' = {
  uniqueName: toLower(workerName)
  displayName: workerName
  signInAudience: 'AzureADMyOrg'
  requiredResourceAccess: [
    {
      resourceAppId: api.appId
      resourceAccess: [ { id: caseProcessRoleId, type: 'Role' } ]   // least privilege: one app role, no Graph permissions
    }
  ]
}

resource workerSp 'Microsoft.Graph/servicePrincipals@v1.0' = {
  appId: worker.appId
}

// Admin consent for exactly one application permission, granted as code.
resource grantCaseProcess 'Microsoft.Graph/appRoleAssignedTo@v1.0' = {
  appRoleId: caseProcessRoleId
  principalId: workerSp.id
  resourceId: apiSp.id
}

// Production credential choice: workload identity federation with a managed identity (no secret to leak or rotate).
resource workerFic 'Microsoft.Graph/applications/federatedIdentityCredentials@v1.0' = if (!empty(workerManagedIdentityPrincipalId)) {
  name: '${worker.uniqueName}/mi-pathfinder-worker'
  issuer: '${environment().authentication.loginEndpoint}${tenant().tenantId}/v2.0'
  subject: workerManagedIdentityPrincipalId
  audiences: [ 'api://AzureADTokenExchange' ]
  description: 'Lets the Pathfinder worker managed identity act as this app. No client secret exists.'
}

output apiAppId string = api.appId
output apiIdentifierUri string = api.identifierUris[0]
output workerAppId string = worker.appId
output caseReadScopeId string = caseReadScopeId
output caseProcessRoleId string = caseProcessRoleId
