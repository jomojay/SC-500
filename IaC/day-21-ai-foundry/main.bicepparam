using 'main.bicep'

// No secrets in this file. Object IDs come from: az ad signed-in-user show --query id -o tsv / az ad group show -g <name> --query id -o tsv
param labAdminPrincipalId = '<your object ID>'
param developerGroupPrincipalId = '<GRP-Pathfinder-Developers object ID>'
param workspaceResourceId = '/subscriptions/<sub-id>/resourceGroups/rg-sc500-sec-cc/providers/Microsoft.OperationalInsights/workspaces/law-sc500-sec-cc'

// Optional least-privilege extras (leave empty to skip)
param projectManagerPrincipalId = ''
param projectManagerRoleId = ''
param accountOwnerPrincipalId = ''
param accountOwnerRoleId = ''

param modelName = 'gpt-4.1-mini'
param modelVersion = '2025-04-14'
param modelCapacityK = 10

// Day 22: custom guardrail on the deployment (free)
param applyGuardrail = true

// Day 25: APIM Basic v2 AI gateway (~USD 0.21/hour). Keep false except inside the timed window.
param deployApim = false
param apimPublisherEmail = '<your email>'
param apiClientId = '<Pathfinder-Case-API application (client) ID>'
param enableContentSafetyPolicy = false
