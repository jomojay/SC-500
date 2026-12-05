// Day 29 - Sentinel collection, detection and automation (Bicep replay of the portal lab)
// Deploy into the resource group of an EXISTING Sentinel workspace:
//   - the Day 28 replay (rg-sc500-sec-bicep-cc / law-sc500-sec-bicep-cc)  <- default, safest
//   - or the portal build (rg-sc500-sec-cc / law-sc500-sec-cc) once you have finished the portal steps
// Teardown: delete the rule/automation/DCRs (see the guide, Part 11) or delete the Day 28 replay RG.
targetScope = 'resourceGroup'

param location string = resourceGroup().location

@description('Existing Sentinel-enabled workspace in this resource group.')
param workspaceName string = 'law-sc500-sec-bicep-cc'

@description('Name prefix for the analytics rule, automation rule and DCRs.')
param namePrefix string = 'sc500-d29'

@description('Object ID of the analyst who should own new incidents. Empty = leave unassigned.')
param incidentOwnerObjectId string = ''

@description('Deploy the AMA data collection rules (free). They are not associated with any VM unless vmResourceIds is set.')
param deployCollectionRules bool = true

@description('Resource IDs of Linux VMs to associate with the Syslog/CEF DCR (they need the Azure Monitor Agent).')
param linuxVmResourceIds array = []

@description('Resource IDs of Windows VMs to associate with the Security Events DCR.')
param windowsVmResourceIds array = []

@description('Deploy the managed-identity Logic App playbook (consumption, fractions of a cent per run).')
param deployPlaybook bool = false

@description('Object ID of the "Azure Security Insights" service principal in YOUR tenant (az ad sp show --id 98785600-1bb7-4fb9-b9fa-19afe2c8a360 --query id -o tsv). Needed only when deployPlaybook=true.')
param sentinelServicePrincipalObjectId string = ''

var tags = {
  project: 'sc500-30d'
  day: '29'
  lifetime: 'delete-day-30'
  deployedBy: 'bicep'
}

resource law 'Microsoft.OperationalInsights/workspaces@2023-09-01' existing = {
  name: workspaceName
}

module playbook 'modules/playbook.bicep' = if (deployPlaybook) {
  name: 'd29-playbook'
  params: {
    location: location
    tags: tags
    namePrefix: namePrefix
    sentinelServicePrincipalObjectId: sentinelServicePrincipalObjectId
  }
}

module detection 'modules/detection.bicep' = {
  name: 'd29-detection'
  params: {
    workspaceName: law.name
    namePrefix: namePrefix
    incidentOwnerObjectId: incidentOwnerObjectId
    playbookResourceId: deployPlaybook ? playbook!.outputs.playbookId : ''
  }
}

module dcrs 'modules/collection-rules.bicep' = if (deployCollectionRules) {
  name: 'd29-dcrs'
  params: {
    location: location
    tags: tags
    namePrefix: namePrefix
    workspaceId: law.id
    linuxVmResourceIds: linuxVmResourceIds
    windowsVmResourceIds: windowsVmResourceIds
  }
}

output analyticsRuleId string = detection.outputs.ruleId
output automationRuleName string = detection.outputs.automationRuleName
output playbookId string = deployPlaybook ? playbook!.outputs.playbookId : ''
