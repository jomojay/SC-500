using 'day11.bicep'

// No secrets: the server is created Entra-only, so no SQL admin password exists.
param suffix = 'xxxxxx' // CHANGE
param entraAdminLogin = 'GRP-Cloud-SecOps'   // or your admin UPN (then entraAdminType = 'User')
param entraAdminObjectId = '<az ad group show -g GRP-Cloud-SecOps --query id -o tsv>'
param entraAdminType = 'Group'

param allowedIps = [
  // '203.0.113.10'  // Cloud Shell / laptop IP while testing (portal Query editor needs it)
]
param workspaceResourceId = '' // law-sc500-sec-cc resource ID
param useFreeOffer = true

// Cost switches (about US$0.01/h each; delete the RG the same session)
param deployPrivateEndpoint = false
param deployProbeVm = false
