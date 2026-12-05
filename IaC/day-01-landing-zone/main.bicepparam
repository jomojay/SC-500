using 'main.bicep'

// No secrets belong in this file.
param deleteAfter = '2027-01-15'
param ownerTag = 'student'

// Remove 'rg-sc500-vm-cc' after Day 15 and 'rg-sc500-aks-cc' after Day 18.
param primaryGroups = [
  'rg-sc500-core-cc'
  'rg-sc500-data-cc'
  'rg-sc500-app-cc'
  'rg-sc500-vm-cc'
  'rg-sc500-aks-cc'
  'rg-sc500-sec-cc'
]

param alertEmails = [
  '<lab mailbox you read>'
]

// Free switches. Both default off; turn on in guide Part 8.3.
param deployBurnBudget = false
param burnBudgetAmount = 180
param burnBudgetStart = '2026-12-01'
param deployAnomalyAlert = false
