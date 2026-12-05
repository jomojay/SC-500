using 'main.bicep'

// Default target: the Day 28 replay workspace (deploy into rg-sc500-sec-bicep-cc).
// To deploy onto the portal build instead: workspaceName = 'law-sc500-sec-cc' and deploy into rg-sc500-sec-cc.
param workspaceName = 'law-sc500-sec-bicep-cc'
param namePrefix = 'sc500-d29'

// Optional: your object ID so new incidents are assigned to you.
param incidentOwnerObjectId = ''

// DCRs are free. Associations only when you pass VM IDs (VMs must have the Azure Monitor Agent).
param deployCollectionRules = true
param linuxVmResourceIds = []
param windowsVmResourceIds = []

// Playbook: consumption Logic App, fractions of a cent per run.
param deployPlaybook = false
param sentinelServicePrincipalObjectId = ''
