// Day 1 - Subscription safety and landing zone (Bicep replay of the portal lab)
// Subscription scope. Nothing here has a consumption charge: resource groups, tags,
// budgets and anomaly alerts are free.
//
// SAFE BY DEFAULT
//  - Your Day 1 groups already exist. Run `az deployment sub what-if` first: it shows
//    drift (for example a stale DeleteAfter tag) without changing anything.
//  - A resource group in Bicep REPLACES its tag set on deploy. The tags below must be
//    the full set you want on every group.
//  - The three original budgets (sc500-warning / -stop-build / -final-reserve) are NOT
//    managed here, so their start dates and history are never touched. This template
//    only adds ONE new budget for the Day 13-30 credit window, and only when
//    deployBurnBudget = true.
//  - Deleting a deployment deletes nothing. Resource groups are never deleted by this file.
targetScope = 'subscription'

@description('Primary region for production-design groups.')
param primaryLocation string = 'canadacentral'

@description('Region for the synthetic-only AI group.')
param aiLocation string = 'eastus2'

@description('Canada Central groups to keep under management. Trim this list after Day 15 (vm) and Day 18 (aks) delete those groups, or a deploy will recreate them empty.')
param primaryGroups array = [
  'rg-sc500-core-cc'
  'rg-sc500-data-cc'
  'rg-sc500-app-cc'
  'rg-sc500-vm-cc'
  'rg-sc500-aks-cc'
  'rg-sc500-sec-cc'
]

@description('Synthetic AI group (East US 2).')
param aiGroup string = 'rg-sc500-ai-eus2'

@description('Lifecycle date written to every group. The original 2026-09-16 has passed; use a date after Day 30.')
param deleteAfter string = '2027-01-15'

@description('Tag owner value (bootstrap.sh used "student").')
param ownerTag string = 'student'

@description('Create the sc500-d13-30-burn budget (free). Leave false to only manage groups and tags.')
param deployBurnBudget bool = false

@description('Credit left at the start of Day 13 (USD).')
param burnBudgetAmount int = 180

@description('First day of the month the burn budget starts counting. Must be the 1st of a month and not before the current month.')
param burnBudgetStart string = '2026-12-01'

@description('Recipients for budget and anomaly emails. Use a mailbox you actually read.')
param alertEmails array = []

@description('Create a daily cost anomaly alert (free). Fails if your offer does not support anomaly detection; then leave false.')
param deployAnomalyAlert bool = false

var baseTags = {
  project: 'sc500-30d'
  owner: ownerTag
  DeleteAfter: deleteAfter
}

resource primaryRgs 'Microsoft.Resources/resourceGroups@2024-03-01' = [for rg in primaryGroups: {
  name: rg
  location: primaryLocation
  tags: union(baseTags, {
    environment: 'lab'
  })
}]

resource aiRg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: aiGroup
  location: aiLocation
  tags: union(baseTags, {
    environment: 'synthetic-lab'
    'data-classification': 'synthetic-only'
  })
}

// One budget sized to the remaining credit, with ACTUAL alerts at the planned spend (~40%)
// and a FORECAST alert so you hear about a runaway resource before it lands.
// Annual reset so the Dec -> Jan month boundary does not zero the count mid-lab.
resource burnBudget 'Microsoft.Consumption/budgets@2024-08-01' = if (deployBurnBudget) {
  name: 'sc500-d13-30-burn'
  properties: {
    category: 'Cost'
    amount: burnBudgetAmount
    timeGrain: 'Annually'
    timePeriod: {
      startDate: burnBudgetStart
    }
    notifications: {
      actual40: {
        enabled: true
        operator: 'GreaterThanOrEqualTo'
        threshold: 40
        thresholdType: 'Actual'
        contactEmails: alertEmails
      }
      actual60: {
        enabled: true
        operator: 'GreaterThanOrEqualTo'
        threshold: 60
        thresholdType: 'Actual'
        contactEmails: alertEmails
      }
      actual90: {
        enabled: true
        operator: 'GreaterThanOrEqualTo'
        threshold: 90
        thresholdType: 'Actual'
        contactEmails: alertEmails
      }
      forecast100: {
        enabled: true
        operator: 'GreaterThanOrEqualTo'
        threshold: 100
        thresholdType: 'Forecasted'
        contactEmails: alertEmails
      }
    }
  }
}

// Daily anomaly alert via the Azure Verified/FinOps public registry module.
module anomalyAlert 'br/public:cost/subscription-scheduled-action:1.0.2' = if (deployAnomalyAlert && !empty(alertEmails)) {
  name: 'sc500-anomaly-alert'
  params: {
    name: 'sc500-daily-anomaly'
    kind: 'InsightAlert'
    displayName: 'SC-500 daily cost anomaly'
    notificationEmail: alertEmails[0]
    emailRecipients: alertEmails
    scheduleFrequency: 'Daily'
  }
}

output groups array = [for (rg, i) in primaryGroups: primaryRgs[i].name]
output aiGroupName string = aiRg.name
output burnBudgetDeployed bool = deployBurnBudget
