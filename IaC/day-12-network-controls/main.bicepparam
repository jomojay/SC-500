using 'main.bicep'

// No secrets in this file.

// Virtual Network Manager: 'existing' adds a group + config to your Day 12 portal manager (one SecurityAdmin
// manager per subscription scope is an Azure rule). Use 'new' only if you have no portal manager.
param avnmMode = 'existing'
param existingNetworkManagerName = 'avnm-sc500-cc'
param existingNetworkManagerResourceGroup = 'rg-sc500-core-cc'

// Optional: firewall diagnostics to the security workspace (Day 13 creates it)
// az monitor log-analytics workspace show -g rg-sc500-sec-cc -n law-sc500-sec-cc --query id -o tsv
param workspaceResourceId = ''

// COST SWITCHES (keep false; turn on only for the timed window in guide 9.3)
param deployFirewall = false      // Azure Firewall Basic + 2 public IPs, about US$0.41/hour
param deployTestClient = false    // ACI curl loop, about US$0.06/hour
