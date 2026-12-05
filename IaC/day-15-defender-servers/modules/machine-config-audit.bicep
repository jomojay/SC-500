// Built-in Machine Configuration (guest configuration) audit, applied to Azure VMs AND Arc-enabled servers in this RG.
// Policy: "Audit Linux machines that have accounts without passwords" (f6ec09a3-78bf-4f8f-99dc-6c77182d0f99).
// Azure VMs need a system-assigned identity + the ConfigurationforLinux extension (Day 14 Bicep installs both).
// Arc servers have the machine configuration agent built in.

var definitionId = tenantResourceId('Microsoft.Authorization/policyDefinitions', 'f6ec09a3-78bf-4f8f-99dc-6c77182d0f99')

resource assignment 'Microsoft.Authorization/policyAssignments@2024-04-01' = {
  name: 'sc500-d15-linux-nopw-audit'
  properties: {
    displayName: 'SC-500 Day 15: Audit Linux machines that have accounts without passwords'
    policyDefinitionId: definitionId
    enforcementMode: 'Default'
    parameters: {
      IncludeArcMachines: {
        value: 'true'
      }
      effect: {
        value: 'AuditIfNotExists'
      }
    }
    nonComplianceMessages: [
      {
        message: 'A local Linux account has an empty password. Lock it (passwd -l) or delete it.'
      }
    ]
  }
}

output assignmentId string = assignment.id
