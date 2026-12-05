// Scheduled analytics rule (privileged Azure role assignments) + automation rule.
param workspaceName string
param namePrefix string
param incidentOwnerObjectId string
param playbookResourceId string

resource law 'Microsoft.OperationalInsights/workspaces@2023-09-01' existing = {
  name: workspaceName
}

var ruleGuid = guid(law.id, '${namePrefix}-role-assignment-rule')

// Severity is decided by scope inside the query: subscription or management-group scope = High.
var query = '''
AzureActivity
| where OperationNameValue =~ "MICROSOFT.AUTHORIZATION/ROLEASSIGNMENTS/WRITE"
| where ActivityStatusValue in~ ("Success", "Succeeded")
| extend Scope = tostring(parse_json(Properties).entity)
| extend ScopeLevel = case(
    isempty(ResourceGroup) or Scope matches regex @"^/subscriptions/[^/]+/providers/Microsoft.Authorization", "Subscription",
    Scope has "/providers/Microsoft.Management/managementGroups/", "ManagementGroup",
    "ResourceGroupOrResource")
| extend DynamicSeverity = iff(ScopeLevel in ("Subscription", "ManagementGroup"), "High", "Medium")
| project TimeGenerated, Caller, CallerIpAddress, ResourceGroup, ActivityStatusValue, CorrelationId, Scope, ScopeLevel, DynamicSeverity, _ResourceId
'''

resource rule 'Microsoft.SecurityInsights/alertRules@2024-09-01' = {
  scope: law
  name: ruleGuid
  kind: 'Scheduled'
  properties: {
    displayName: 'SC500 - Azure role assignment created'
    description: 'Fires when a role assignment is created. Subscription/management-group scope is High, narrower scope Medium. NCES Day 29 lab rule.'
    enabled: true
    severity: 'Medium'
    query: query
    queryFrequency: 'PT5M'
    queryPeriod: 'PT1H' // covers Activity log ingestion delay
    triggerOperator: 'GreaterThan'
    triggerThreshold: 0
    suppressionEnabled: true
    suppressionDuration: 'PT1H' // stops the same event re-alerting on every 5-minute run
    tactics: [
      'PrivilegeEscalation'
      'Persistence'
    ]
    techniques: [
      'T1098'
    ]
    alertDetailsOverride: {
      alertDisplayNameFormat: 'Role assignment by {{Caller}} at {{ScopeLevel}} scope'
      alertDescriptionFormat: 'Caller {{Caller}} from {{CallerIpAddress}} created a role assignment on {{Scope}}.'
      alertSeverityColumnName: 'DynamicSeverity'
    }
    customDetails: {
      Scope: 'Scope'
      ScopeLevel: 'ScopeLevel'
      CorrelationId: 'CorrelationId'
    }
    entityMappings: [
      {
        entityType: 'Account'
        fieldMappings: [
          {
            identifier: 'FullName'
            columnName: 'Caller'
          }
        ]
      }
      {
        entityType: 'IP'
        fieldMappings: [
          {
            identifier: 'Address'
            columnName: 'CallerIpAddress'
          }
        ]
      }
      {
        entityType: 'AzureResource'
        fieldMappings: [
          {
            identifier: 'ResourceId'
            columnName: '_ResourceId'
          }
        ]
      }
    ]
    eventGroupingSettings: {
      aggregationKind: 'AlertPerResult'
    }
    incidentConfiguration: {
      createIncident: true
      groupingConfiguration: {
        enabled: true
        reopenClosedIncident: false
        lookbackDuration: 'PT5H'
        matchingMethod: 'Selected'
        groupByEntities: [
          'Account'
        ]
        groupByAlertDetails: []
        groupByCustomDetails: []
      }
    }
  }
}

var ownerAction = empty(incidentOwnerObjectId) ? [] : [
  {
    order: 2
    actionType: 'ModifyProperties'
    actionConfiguration: {
      owner: {
        objectId: incidentOwnerObjectId
        assignedTo: null
        email: null
        userPrincipalName: null
      }
    }
  }
]

var playbookAction = empty(playbookResourceId) ? [] : [
  {
    order: 6
    actionType: 'RunPlaybook'
    actionConfiguration: {
      logicAppResourceId: playbookResourceId
      tenantId: tenant().tenantId
    }
  }
]

resource automation 'Microsoft.SecurityInsights/automationRules@2024-09-01' = {
  scope: law
  name: guid(law.id, '${namePrefix}-automation')
  properties: {
    displayName: 'SC500 - triage role assignment incidents'
    order: 1
    triggeringLogic: {
      isEnabled: true
      triggersOn: 'Incidents'
      triggersWhen: 'Created'
      conditions: [
        {
          conditionType: 'Property'
          conditionProperties: {
            propertyName: 'IncidentRelatedAnalyticRuleIds'
            operator: 'Contains'
            propertyValues: [
              rule.id
            ]
          }
        }
      ]
    }
    actions: concat([
      {
        order: 1
        actionType: 'ModifyProperties'
        actionConfiguration: {
          labels: [
            {
              labelName: 'privileged-change'
            }
            {
              labelName: 'sc500-lab'
            }
          ]
        }
      }
    ], ownerAction, [
      {
        order: 3
        actionType: 'AddIncidentTask'
        actionConfiguration: {
          title: '1. Confirm the change'
          description: 'Find the change ticket or ask the caller. No ticket = treat as suspicious.'
        }
      }
      {
        order: 4
        actionType: 'AddIncidentTask'
        actionConfiguration: {
          title: '2. Check role and scope'
          description: 'Owner/User Access Administrator/Contributor at subscription scope is critical. Compare with PIM eligible assignments.'
        }
      }
      {
        order: 5
        actionType: 'AddIncidentTask'
        actionConfiguration: {
          title: '3. Contain or close'
          description: 'Remove the assignment if unapproved. Close as BenignPositive - SuspiciousButExpected for approved test changes.'
        }
      }
    ], playbookAction)
  }
}

output ruleId string = rule.id
output automationRuleName string = automation.name
