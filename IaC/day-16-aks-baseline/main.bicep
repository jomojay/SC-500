// Day 16 - ACR + AKS security baseline (Bicep replay of the portal lab).
// Also the end state for Days 17-18: flip enableKeyVaultCsi / enableDefenderSensor and redeploy.
// Deploys into a SEPARATE resource group with its own VNet, so it never touches the portal build.
// Teardown: az group delete -n rg-sc500-aks-bicep-cc --yes --no-wait
targetScope = 'subscription'

@description('Region for every resource.')
param location string = 'canadacentral'

@description('Resource group created for the Bicep replay. Delete it when done.')
param resourceGroupName string = 'rg-sc500-aks-bicep-cc'

@description('Object ID of the user (or group) that gets "Azure Kubernetes Service RBAC Cluster Admin". Get yours with: az ad signed-in-user show --query id -o tsv')
param clusterAdminPrincipalId string

@allowed([
  'User'
  'Group'
])
param clusterAdminPrincipalType string = 'User'

@description('Kubernetes version. Empty = AKS default for the region.')
param kubernetesVersion string = ''

@description('System node size. B-series is not supported for AKS system pools; D2as_v5 (2 vCPU, 8 GiB) is the cheapest size with headroom for Cilium, CSI and the Defender sensor.')
param nodeVmSize string = 'Standard_D2as_v5'

@minValue(1)
@maxValue(3)
param nodeCount int = 1

@description('OS disk size. 32 GB maps to a P4 disk (about USD 5/month) instead of the 128 GB default (P10, about USD 20/month).')
param osDiskSizeGB int = 32

@description('Public IP ranges allowed to reach the API server. Empty = any (Entra auth still required). Example: ["203.0.113.10/32"].')
param apiServerAuthorizedIpRanges array = []

@description('Day 17: enable the Key Vault Secrets Store CSI add-on with 2-minute rotation polling.')
param enableKeyVaultCsi bool = true

@description('Day 18: enable the Defender sensor. Requires the Defender for Containers plan and a workspace ID.')
param enableDefenderSensor bool = false

@description('Day 18: enable the Azure Policy add-on (Gatekeeper) so Defender can assess Kubernetes data-plane hardening.')
param enableAzurePolicy bool = false

@description('Log Analytics workspace resource ID for the Defender sensor (law-sc500-sec-cc). Only used when enableDefenderSensor = true.')
param defenderWorkspaceResourceId string = ''

var tags = {
  project: 'sc500'
  day: '16-18'
  lifetime: 'delete-after-day-18'
  deployedBy: 'bicep'
}
var suffix = take(uniqueString(subscription().id, resourceGroupName), 6)

resource rg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: resourceGroupName
  location: location
  tags: tags
}

module network 'modules/network.bicep' = {
  scope: rg
  name: 'd16-network'
  params: {
    location: location
    tags: tags
  }
}

module acr 'modules/acr.bicep' = {
  scope: rg
  name: 'd16-acr'
  params: {
    location: location
    tags: tags
    name: 'acrsc500b${suffix}'
  }
}

module aks 'modules/aks.bicep' = {
  scope: rg
  name: 'd16-aks'
  params: {
    location: location
    tags: tags
    name: 'aks-sc500-bicep-cc'
    nodeResourceGroup: '${resourceGroupName}-nodes'
    kubernetesVersion: kubernetesVersion
    nodeVmSize: nodeVmSize
    nodeCount: nodeCount
    osDiskSizeGB: osDiskSizeGB
    vnetName: network.outputs.vnetName
    nodeSubnetName: network.outputs.nodeSubnetName
    acrName: acr.outputs.name
    clusterAdminPrincipalId: clusterAdminPrincipalId
    clusterAdminPrincipalType: clusterAdminPrincipalType
    apiServerAuthorizedIpRanges: apiServerAuthorizedIpRanges
    enableKeyVaultCsi: enableKeyVaultCsi
    enableDefenderSensor: enableDefenderSensor
    enableAzurePolicy: enableAzurePolicy
    defenderWorkspaceResourceId: defenderWorkspaceResourceId
  }
}

output resourceGroupName string = rg.name
output acrName string = acr.outputs.name
output acrLoginServer string = acr.outputs.loginServer
output aksName string = aks.outputs.name
output oidcIssuerUrl string = aks.outputs.oidcIssuerUrl
output kubeletObjectId string = aks.outputs.kubeletObjectId
output vnetName string = network.outputs.vnetName
output privateEndpointSubnetName string = network.outputs.privateEndpointSubnetName
