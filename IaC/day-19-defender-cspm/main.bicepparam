using 'main.bicep'

// No secrets belong in this file.
param securityContactEmails = '<lab mailbox, e.g. secops@yourtenant.onmicrosoft.com>'
param governanceOwnerEmail = '<Day 2 lab user UPN or your lab account>'
param governanceDays = 14
param assignPbmmStandard = true
// Assessment keys (GUIDs) from guide step 6.1, e.g. [ '<guid>' ]. Empty = no governance rule.
param governanceAssessmentKeys = []

// Cost switch. true = Defender CSPM ON (30-day trial per subscription, then ~USD 5 per billable resource/month).
// Leave false unless you are inside the lab window, and run the teardown in the guide afterwards.
param enableDefenderCspm = false
