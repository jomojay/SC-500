// Day 14 - Trusted Launch VM, encryption at host, Bastion Developer and JIT (Bicep replay of the portal lab)
// Deploys into a SEPARATE resource group (own VNet) so it never touches the portal build.
// Teardown: az group delete -n rg-sc500-vm-bicep-cc --yes --no-wait
targetScope = 'subscription'

@description('Region for every Day 14 resource. Bastion Developer must be available here (Canada Central is).')
param location string = 'canadacentral'

@description('Resource group created for the Bicep replay. Delete it when done.')
param resourceGroupName string = 'rg-sc500-vm-bicep-cc'

@description('VM name.')
param vmName string = 'vm-sc500-conv01'

@description('VM size. Must support Trusted Launch (Gen2) and, if enabled, encryption at host.')
param vmSize string = 'Standard_B2als_v2'

@description('Linux admin user name.')
param adminUsername string = 'azureuser'

@description('SSH public key (contents of ~/.ssh/id_ed25519.pub or id_rsa.pub). Password auth is disabled.')
param sshPublicKey string

@description('Encrypt temp disk, caches and compute-to-storage flow at the host. Requires: az feature register --namespace Microsoft.Compute --name EncryptionAtHost')
param enableEncryptionAtHost bool = true

@description('Deploy the free Bastion Developer (shared pool, one session, no public IP).')
param deployBastionDeveloper bool = true

@description('Create a JIT policy for SSH. Requires Defender for Servers Plan 2 on the subscription (Day 14 step 0.4).')
param enableJit bool = true

@description('JIT: longest window a requester can ask for (ISO 8601). Keep it short.')
param jitMaxDuration string = 'PT1H'

@description('Install the Machine Configuration (guest configuration) extension now so Day 15 policy assignments evaluate this VM.')
param installMachineConfiguration bool = true

var tags = {
  project: 'sc500'
  day: '14'
  lifetime: 'delete-after-day-15'
  deployedBy: 'bicep'
}

resource rg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: resourceGroupName
  location: location
  tags: tags
}

module network 'modules/network.bicep' = {
  scope: rg
  name: 'd14-network'
  params: {
    location: location
    tags: tags
    deployBastionDeveloper: deployBastionDeveloper
  }
}

module vm 'modules/vm.bicep' = {
  scope: rg
  name: 'd14-vm'
  params: {
    location: location
    tags: tags
    vmName: vmName
    vmSize: vmSize
    adminUsername: adminUsername
    sshPublicKey: sshPublicKey
    subnetId: network.outputs.vmSubnetId
    enableEncryptionAtHost: enableEncryptionAtHost
    installMachineConfiguration: installMachineConfiguration
  }
}

module jit 'modules/jit.bicep' = if (enableJit) {
  scope: rg
  name: 'd14-jit'
  params: {
    location: location
    vmId: vm.outputs.vmId
    maxDuration: jitMaxDuration
  }
}

output resourceGroup string = rg.name
output vmName string = vm.outputs.vmName
output vmPrivateIp string = vm.outputs.privateIp
output nsgName string = network.outputs.nsgName
output bastion string = deployBastionDeveloper ? network.outputs.bastionName : 'not deployed'
output jitPolicyId string = enableJit ? jit!.outputs.policyId : 'not created'
