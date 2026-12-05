// AKS Free tier: Entra ID + Azure RBAC, local accounts off, OIDC issuer + Workload Identity,
// Azure CNI Overlay powered by Cilium, one small system node, kubelet identity with AcrPull only.
param location string
param tags object
param name string
param nodeResourceGroup string
param kubernetesVersion string
param nodeVmSize string
param nodeCount int
param osDiskSizeGB int
param vnetName string
param nodeSubnetName string
param acrName string
param clusterAdminPrincipalId string
param clusterAdminPrincipalType string
param apiServerAuthorizedIpRanges array
param enableKeyVaultCsi bool
param enableDefenderSensor bool
param enableAzurePolicy bool
param defenderWorkspaceResourceId string

// Built-in role definition IDs
var networkContributor = '4d97b98b-1d4f-4787-a291-c67834d212e7'
var acrPull = '7f951dda-4ed3-4680-a7ca-43fe172d538d'
var aksRbacClusterAdmin = 'b1ff04bb-8a4e-4dc4-8eb5-8693973ce19b'

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' existing = {
  name: vnetName
}

resource nodeSubnet 'Microsoft.Network/virtualNetworks/subnets@2024-05-01' existing = {
  parent: vnet
  name: nodeSubnetName
}

resource acr 'Microsoft.ContainerRegistry/registries@2023-07-01' existing = {
  name: acrName
}

// Control-plane identity. User-assigned so its subnet permission exists BEFORE the cluster is created.
resource controlPlaneId 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: 'id-${name}-controlplane'
  location: location
  tags: tags
}

resource cpSubnetRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(nodeSubnet.id, controlPlaneId.id, networkContributor)
  scope: nodeSubnet
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', networkContributor)
    principalId: controlPlaneId.properties.principalId
    principalType: 'ServicePrincipal'
    description: 'AKS control plane joins nodes to snet-aks (subnet scope only, not the VNet or RG)'
  }
}

resource aks 'Microsoft.ContainerService/managedClusters@2024-09-01' = {
  name: name
  location: location
  tags: tags
  sku: {
    name: 'Base'
    tier: 'Free' // no control-plane charge and no uptime SLA
  }
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${controlPlaneId.id}': {}
    }
  }
  properties: {
    kubernetesVersion: empty(kubernetesVersion) ? null : kubernetesVersion
    dnsPrefix: name
    nodeResourceGroup: nodeResourceGroup
    enableRBAC: true
    disableLocalAccounts: true // no static admin kubeconfig: every kubectl call is an Entra identity
    aadProfile: {
      managed: true
      enableAzureRBAC: true
      tenantID: tenant().tenantId
    }
    oidcIssuerProfile: {
      enabled: true
    }
    securityProfile: {
      workloadIdentity: {
        enabled: true
      }
      defender: enableDefenderSensor ? {
        logAnalyticsWorkspaceResourceId: defenderWorkspaceResourceId
        securityMonitoring: {
          enabled: true
        }
      } : null
    }
    apiServerAccessProfile: empty(apiServerAuthorizedIpRanges) ? null : {
      authorizedIPRanges: apiServerAuthorizedIpRanges
    }
    autoUpgradeProfile: {
      upgradeChannel: 'patch'
      nodeOSUpgradeChannel: 'NodeImage'
    }
    agentPoolProfiles: [
      {
        name: 'system'
        mode: 'System'
        type: 'VirtualMachineScaleSets'
        count: nodeCount
        vmSize: nodeVmSize
        osType: 'Linux'
        osSKU: 'AzureLinux'
        osDiskType: 'Managed'
        osDiskSizeGB: osDiskSizeGB
        vnetSubnetID: nodeSubnet.id
        enableAutoScaling: false
        maxPods: 60
      }
    ]
    networkProfile: {
      networkPlugin: 'azure'
      networkPluginMode: 'overlay'
      networkDataplane: 'cilium'
      networkPolicy: 'cilium'
      podCidr: '192.168.0.0/16'
      serviceCidr: '172.16.0.0/16'
      dnsServiceIP: '172.16.0.10'
      loadBalancerSku: 'standard'
      outboundType: 'loadBalancer'
    }
    addonProfiles: {
      azurepolicy: {
        enabled: enableAzurePolicy
      }
      azureKeyvaultSecretsProvider: {
        enabled: enableKeyVaultCsi
        config: enableKeyVaultCsi ? {
          enableSecretRotation: 'true'
          rotationPollInterval: '2m'
        } : null
      }
    }
  }
  dependsOn: [
    cpSubnetRole
  ]
}

// Kubelet identity (created by AKS) may only PULL from this one registry.
resource kubeletAcrPull 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(acr.id, name, acrPull)
  scope: acr
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', acrPull)
    principalId: aks.properties.identityProfile.kubeletidentity.objectId
    principalType: 'ServicePrincipal'
    description: 'AKS kubelet pulls images; no push, no admin credentials'
  }
}

// Your kubectl access, through Azure RBAC for Kubernetes.
resource adminRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(aks.id, clusterAdminPrincipalId, aksRbacClusterAdmin)
  scope: aks
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', aksRbacClusterAdmin)
    principalId: clusterAdminPrincipalId
    principalType: clusterAdminPrincipalType
  }
}

output name string = aks.name
output oidcIssuerUrl string = aks.properties.oidcIssuerProfile.issuerURL
output kubeletObjectId string = aks.properties.identityProfile.kubeletidentity.objectId
