// Day 15 - Defender for Servers plan, Machine Configuration audit and Arc onboarding permission (Bicep replay)
// Subscription-scope. Arc agent installation itself is a guest-OS action and cannot be done by Bicep (see the guide).
// Teardown: redeploy with serversPlan='Off', or run the az commands in the guide's teardown section.
targetScope = 'subscription'

@description('Defender for Servers plan for the whole subscription. Off = Free tier (turns Defender for Servers off).')
@allowed([
  'P2'
  'P1'
  'Off'
])
param serversPlan string = 'P2'

@description('P2 only: agentless VM scanning (disk snapshots, no agent).')
param enableAgentlessScanning bool = true

@description('P2 only: resource ID of the Log Analytics workspace for File Integrity Monitoring (law-sc500-sec-cc). Empty = leave FIM unmanaged by Bicep.')
param fimWorkspaceResourceId string = ''

@description('Resource group whose Linux machines (Azure VMs and Arc servers) get the Machine Configuration audit.')
param policyResourceGroup string = 'rg-sc500-vm-cc'

@description('Assign the Machine Configuration audit policy.')
param assignMachineConfigurationAudit bool = true

@description('Object ID of an Arc onboarding service principal to grant "Azure Connected Machine Onboarding" on the policy RG. Empty = skip.')
param arcOnboardingPrincipalId string = ''

var p2Extensions = concat(
  [
    {
      name: 'MdeDesignatedSubscription'
      isEnabled: 'False'
    }
    {
      name: 'AgentlessVmScanning'
      isEnabled: enableAgentlessScanning ? 'True' : 'False'
      additionalExtensionProperties: {
        ExclusionTags: '[]'
      }
    }
  ],
  empty(fimWorkspaceResourceId)
    ? []
    : [
        {
          name: 'FileIntegrityMonitoring'
          isEnabled: 'True'
          additionalExtensionProperties: {
            DefinedWorkspaceId: fimWorkspaceResourceId
          }
        }
      ]
)

resource servers 'Microsoft.Security/pricings@2024-01-01' = {
  name: 'VirtualMachines'
  properties: serversPlan == 'Off'
    ? {
        pricingTier: 'Free'
      }
    : serversPlan == 'P1'
        ? {
            pricingTier: 'Standard'
            subPlan: 'P1'
          }
        : {
            pricingTier: 'Standard'
            subPlan: 'P2'
            extensions: p2Extensions
          }
}

module machineConfig 'modules/machine-config-audit.bicep' = if (assignMachineConfigurationAudit) {
  scope: resourceGroup(policyResourceGroup)
  name: 'd15-machine-config'
}

module arcRole 'modules/arc-onboarding-role.bicep' = if (!empty(arcOnboardingPrincipalId)) {
  scope: resourceGroup(policyResourceGroup)
  name: 'd15-arc-onboarding-role'
  params: {
    principalId: arcOnboardingPrincipalId
  }
}

output defenderForServers string = serversPlan
output machineConfigAssignment string = assignMachineConfigurationAudit ? machineConfig!.outputs.assignmentId : 'not assigned'
