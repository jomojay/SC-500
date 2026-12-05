// Consumption Logic App: alert-shaped HTTP trigger -> sanitize -> write blob with managed identity.
// Inbound trigger restricted to caller IPs; run inputs/outputs hidden (secure inputs/outputs).
param location string
param tags object
param storageAccountName string
param allowedCallerIps array
param workspaceResourceId string

var blobDataContributor = 'ba92f5b4-2d11-453e-a403-e96b0029c9fe'

resource st 'Microsoft.Storage/storageAccounts@2023-05-01' existing = {
  name: storageAccountName

  resource blob 'blobServices' existing = {
    name: 'default'

    resource records 'containers' existing = {
      name: 'records'
    }
  }
}

resource la 'Microsoft.Logic/workflows@2019-05-01' = {
  name: 'logic-sc500-analyst-task'
  location: location
  tags: tags
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    state: 'Enabled'
    accessControl: {
      triggers: {
        allowedCallerIpAddresses: [
          for ip in allowedCallerIps: {
            addressRange: ip
          }
        ]
      }
    }
    definition: {
      '$schema': 'https://schema.management.azure.com/providers/Microsoft.Logic/schemas/2016-06-01/workflowdefinition.json#'
      contentVersion: '1.0.0.0'
      triggers: {
        manual: {
          type: 'Request'
          kind: 'Http'
          inputs: {
            method: 'POST'
            schema: {
              type: 'object'
              properties: {
                alertId: { type: 'string' }
                severity: { type: 'string' }
                title: { type: 'string' }
                caseId: { type: 'string' }
                reporterEmail: { type: 'string' }
                notes: { type: 'string' }
              }
              required: [
                'alertId'
                'severity'
                'title'
              ]
            }
          }
        }
      }
      actions: {
        Sanitize: {
          type: 'Compose'
          // Only allow-listed fields survive. reporterEmail and notes (PII) are dropped.
          inputs: {
            alertId: '@{triggerBody()?[\'alertId\']}'
            severity: '@{toUpper(triggerBody()?[\'severity\'])}'
            title: '@{take(triggerBody()?[\'title\'], 80)}'
            caseId: '@{triggerBody()?[\'caseId\']}'
            createdUtc: '@{utcNow()}'
            source: 'logic-sc500-analyst-task'
          }
        }
        Write_record: {
          type: 'Http'
          runAfter: {
            Sanitize: [
              'Succeeded'
            ]
          }
          inputs: {
            method: 'PUT'
            uri: '${st.properties.primaryEndpoints.blob}records/@{triggerBody()?[\'alertId\']}-@{guid()}.json'
            headers: {
              'x-ms-blob-type': 'BlockBlob'
              'x-ms-version': '2023-11-03'
              'Content-Type': 'application/json'
            }
            body: '@outputs(\'Sanitize\')'
            authentication: {
              type: 'ManagedServiceIdentity'
              audience: 'https://storage.azure.com/'
            }
          }
        }
        Response: {
          type: 'Response'
          kind: 'Http'
          runAfter: {
            Write_record: [
              'Succeeded'
            ]
          }
          inputs: {
            statusCode: 202
            body: {
              status: 'accepted'
            }
          }
        }
      }
      outputs: {}
    }
  }
}

// Least privilege: write access to the 'records' container only.
resource ra 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: st::blob::records
  name: guid(st::blob::records.id, la.id, blobDataContributor)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', blobDataContributor)
    principalId: la.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

resource diag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  scope: la
  name: 'to-law-sc500-sec'
  properties: {
    workspaceId: workspaceResourceId
    logs: [
      {
        category: 'WorkflowRuntime'
        enabled: true
      }
    ]
  }
}

output logicAppName string = la.name
