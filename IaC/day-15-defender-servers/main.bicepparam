using 'main.bicep'

// No secrets in this file.
param serversPlan = 'P2'            // set 'Off' to tear down (turns Defender for Servers off for the subscription)
param enableAgentlessScanning = true
param fimWorkspaceResourceId = ''   // e.g. '/subscriptions/<sub-id>/resourceGroups/rg-sc500-sec-cc/providers/Microsoft.OperationalInsights/workspaces/law-sc500-sec-cc'
param policyResourceGroup = 'rg-sc500-vm-cc'
param assignMachineConfigurationAudit = true
param arcOnboardingPrincipalId = ''  // object ID of sp-sc500-arc-onboard, only if you want Bicep to grant the role
