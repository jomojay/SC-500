using 'main.bicep'

// No secrets belong in this file.
param ingestionPrincipalId = '<your object id: az ad signed-in-user show --query id -o tsv>'
param ingestionPrincipalType = 'User'

// Optional least-privilege Sentinel role matrix (object IDs of Day 2 synthetic users or groups).
param sentinelReaderIds = []
param sentinelResponderIds = []
param sentinelContributorIds = []
param sentinelPlaybookOperatorIds = []

// Leave false if the portal build already streams the Activity log to law-sc500-sec-cc.
param connectAzureActivity = false
