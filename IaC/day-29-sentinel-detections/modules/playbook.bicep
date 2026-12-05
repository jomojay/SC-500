// Minimal managed-identity playbook: on incident creation, add a triage comment.
param location string
param tags object
param namePrefix string
param sentinelServicePrincipalObjectId string

var roleIds = {
  sentinelResponder: '3e150937-b8fe-4cfb-8069-0eaf05ecd056'
  sentinelAutomationContributor: 'f4c81013-99ee-4d62-a7ee-b3f1f648599a'
}

resource conn 'Microsoft.Web/connections@2016-06-01' = {
  name: 'azuresentinel-${namePrefix}'
  location: location
  tags: tags
  properties: {
    displayName: 'azuresentinel-${namePrefix} (managed identity)'
    // Known gap in the published type definition; the Logic Apps service accepts it (Microsoft's Sentinel playbook templates use it).
    #disable-next-line BCP037
    parameterValueType: 'Alternative' // managed identity authentication, no stored credentials
    api: {
      id: subscriptionResourceId('Microsoft.Web/locations/managedApis', location, 'azuresentinel')
    }
  }
}

resource la 'Microsoft.Logic/workflows@2019-05-01' = {
  name: 'pb-${namePrefix}-triage-comment'
  location: location
  tags: tags
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    state: 'Enabled'
    definition: {
      '$schema': 'https://schema.management.azure.com/providers/Microsoft.Logic/schemas/2016-06-01/workflowdefinition.json#'
      contentVersion: '1.0.0.0'
      parameters: {
        '$connections': {
          type: 'Object'
          defaultValue: {}
        }
      }
      triggers: {
        Microsoft_Sentinel_incident: {
          type: 'ApiConnectionWebhook'
          inputs: {
            host: {
              connection: {
                name: '@parameters(\'$connections\')[\'azuresentinel\'][\'connectionId\']'
              }
            }
            body: {
              callback_url: '@{listCallbackUrl()}'
            }
            path: '/incident-creation'
          }
        }
      }
      actions: {
        Add_comment_to_incident: {
          type: 'ApiConnection'
          runAfter: {}
          inputs: {
            host: {
              connection: {
                name: '@parameters(\'$connections\')[\'azuresentinel\'][\'connectionId\']'
              }
            }
            method: 'post'
            path: '/Incidents/Comment'
            body: {
              incidentArmId: '@triggerBody()?[\'object\']?[\'id\']'
              message: '<p>Playbook ${namePrefix}: incident received at @{utcNow()}. Owner: check tasks. Synthetic lab data only.</p>'
            }
          }
        }
      }
    }
    parameters: {
      '$connections': {
        value: {
          azuresentinel: {
            connectionId: conn.id
            connectionName: conn.name
            id: subscriptionResourceId('Microsoft.Web/locations/managedApis', location, 'azuresentinel')
            connectionProperties: {
              authentication: {
                type: 'ManagedServiceIdentity'
              }
            }
          }
        }
      }
    }
  }
}

// The playbook's identity may comment on incidents in this RG's workspace, nothing else.
resource laResponder 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(resourceGroup().id, la.id, roleIds.sentinelResponder)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleIds.sentinelResponder)
    principalId: la.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

// Lets Sentinel's automation rules run playbooks in this RG (the portal's "Playbook permissions").
resource sentinelRunsPlaybooks 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(sentinelServicePrincipalObjectId)) {
  name: guid(resourceGroup().id, sentinelServicePrincipalObjectId, roleIds.sentinelAutomationContributor)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleIds.sentinelAutomationContributor)
    principalId: sentinelServicePrincipalObjectId
    principalType: 'ServicePrincipal'
  }
}

output playbookId string = la.id
