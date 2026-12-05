using 'main.bicep'

// No secrets belong in this file.
param testerPrincipalId = '<az ad signed-in-user show --query id -o tsv>'
param workspaceResourceId = '/subscriptions/<sub-id>/resourceGroups/rg-sc500-sec-cc/providers/Microsoft.OperationalInsights/workspaces/law-sc500-sec-cc'

// Cost switches. Defender for Storage ~USD 10/account/month (hourly) + malware scanning per GB.
param enableDefenderForStorage = false
param enableMalwareScanning = true
param malwareCapGBPerMonth = 10

// Subscription plans: false = this template leaves them alone.
param manageSubscriptionPlans = false
param subscriptionPlanTier = 'Free'
param includeSqlPlan = false
