// Day 19 - Defender CSPM, regulatory compliance and governance (Bicep replay of the portal lab)
// Subscription scope only: no resource group, no compute. Everything here is a setting.
//
// IMPORTANT: deleting a deployment does NOT turn a Defender plan off. Teardown is:
//   az security pricing create -n CloudPosture --tier free
//   az policy assignment delete -n sc500-d19-pbmm
//   governance rule: delete in the portal or with az rest (guide Part 9.4)
targetScope = 'subscription'

@description('Turn Defender CSPM (paid, ~USD 5 per billable resource per month after the 30-day trial) ON. Leave false to manage only the free settings. When false, this template does not touch the plan at all.')
param enableDefenderCspm bool = false

@description('Defender CSPM components. Serverless protection and serverless containers are intentionally not listed: they add Function Apps, Web Apps and Container Apps as billable resources.')
param cspmExtensions array = [
  {
    name: 'AgentlessVmScanning'
    isEnabled: 'True'
    additionalExtensionProperties: {
      ExclusionTags: '[]'
    }
  }
  {
    name: 'AgentlessDiscoveryForKubernetes'
    isEnabled: 'True'
  }
  {
    name: 'SensitiveDataDiscovery'
    isEnabled: 'True'
  }
  {
    name: 'ContainerRegistriesVulnerabilityAssessments'
    isEnabled: 'True'
  }
  {
    name: 'EntraPermissionsManagement'
    isEnabled: 'True'
  }
]

@description('Email address(es) for Defender for Cloud notifications, semicolon separated. Use a lab mailbox.')
param securityContactEmails string

@description('Assign the Canada Federal PBMM regulatory initiative (audit only, free) so it shows in Regulatory compliance.')
param assignPbmmStandard bool = true

@description('Recommendation (assessment) keys the governance rule covers. Get them with the az graph query in guide step 6.1. Empty = no rule.')
param governanceAssessmentKeys array = []

@description('Owner email for the governance rule (a Day 2 lab user or your own lab account).')
param governanceOwnerEmail string = ''

@description('Days the owner has to remediate the covered recommendations.')
@minValue(1)
@maxValue(90)
param governanceDays int = 14

// Built-in initiative "Canada Federal PBMM" (audit effects only).
var pbmmInitiativeId = tenantResourceId('Microsoft.Authorization/policySetDefinitions', '4c4a5f27-de81-430b-b4e5-9cbd50595a87')

// ---------- Defender CSPM plan ----------
resource cspm 'Microsoft.Security/pricings@2024-01-01' = if (enableDefenderCspm) {
  name: 'CloudPosture'
  properties: {
    pricingTier: 'Standard'
    extensions: cspmExtensions
  }
}

// ---------- Security contact: who hears about alerts and attack paths ----------
resource contact 'Microsoft.Security/securityContacts@2023-12-01-preview' = {
  name: 'default'
  properties: {
    emails: securityContactEmails
    isEnabled: true
    notificationsByRole: {
      state: 'On'
      roles: [
        'Owner'
      ]
    }
    notificationsSources: [
      {
        sourceType: 'Alert'
        minimalSeverity: 'High'
      }
      {
        sourceType: 'AttackPath'
        minimalRiskLevel: 'Critical'
      }
    ]
  }
}

// ---------- Regulatory standard (contractual choice for NCES, not a legal claim) ----------
resource pbmm 'Microsoft.Authorization/policyAssignments@2024-04-01' = if (assignPbmmStandard) {
  name: 'sc500-d19-pbmm'
  properties: {
    displayName: 'SC-500 Day 19 - Canada Federal PBMM (audit, contractual baseline)'
    description: 'Audit-only. NCES adopts PBMM as a contractual control baseline for government-funded programs. It is not a statement that PBMM is legally required.'
    policyDefinitionId: pbmmInitiativeId
    enforcementMode: 'Default'
    metadata: {
      assignedBy: 'sc500-day19-bicep'
    }
  }
}

// ---------- Governance rule: owner + due date for the chosen recommendations ----------
resource govRule 'Microsoft.Security/governanceRules@2022-01-01-preview' = if (!empty(governanceAssessmentKeys) && !empty(governanceOwnerEmail)) {
  name: guid(subscription().id, 'sc500-d19-governance')
  properties: {
    displayName: 'SC-500 D19 - Pathfinder posture owner, ${governanceDays} days'
    description: 'Chosen recommendations get an owner and a due date. Grace period keeps Secure Score unaffected until the due date.'
    rulePriority: 100
    ruleType: 'Integrated'
    sourceResourceType: 'Assessments'
    isDisabled: false
    isGracePeriod: true
    remediationTimeframe: '${governanceDays}.00:00:00'
    conditionSets: [
      {
        conditions: [
          {
            property: '$.AssessmentKey'
            value: string(governanceAssessmentKeys)
            operator: 'In'
          }
        ]
      }
    ]
    ownerSource: {
      type: 'Manually'
      value: governanceOwnerEmail
    }
    governanceEmailNotification: {
      disableManagerEmailNotification: true
      disableOwnerEmailNotification: false
    }
  }
}

output defenderCspmManagedByTemplate bool = enableDefenderCspm
output pbmmAssignmentId string = assignPbmmStandard ? pbmm.id : ''
output governanceRuleName string = (!empty(governanceAssessmentKeys) && !empty(governanceOwnerEmail)) ? govRule.name : ''
