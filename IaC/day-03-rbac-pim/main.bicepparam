using 'main.bicep'

// Object IDs (not secrets). Get them with:
//   az ad group show -g GRP-Cloud-SecOps --query id -o tsv
param secOpsGroupId = '<GRP-Cloud-SecOps object id>'
param platformOpsGroupId = '<GRP-Platform-Ops object id>'
param developersGroupId = '<GRP-Pathfinder-Developers object id>'

// false if your tenant no longer has Entra ID P2 (guide Part 0.2)
param usePimEligibility = true
param eligibilityDuration = 'P1D'
