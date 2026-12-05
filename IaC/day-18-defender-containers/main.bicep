// Day 18 - Defender for Containers plan (subscription scope).
// The sensor itself is turned on per cluster: redeploy IaC/day-16-aks-baseline with
//   enableDefenderSensor=true defenderWorkspaceResourceId=<law id> enableAzurePolicy=true
// Turn the plan off again with: planTier='Free' (or az security pricing create -n Containers --tier free)
targetScope = 'subscription'

@allowed([
  'Standard'
  'Free'
])
@description('Standard = Defender for Containers ON (30-day trial on first enable, then billed per vCore of running nodes). Free = OFF.')
param planTier string = 'Standard'

@description('Agentless VM scanning lets Defender scan node disks and running images without the registry. Small extra signal, no extra charge inside the plan.')
param enableAgentlessVmScanning bool = true

var on = planTier == 'Standard'

resource containersPlan 'Microsoft.Security/pricings@2024-01-01' = {
  name: 'Containers'
  properties: {
    pricingTier: planTier
    extensions: on ? [
      {
        name: 'ContainerRegistriesVulnerabilityAssessments' // portal: Registry access + agentless container vulnerability assessment
        isEnabled: 'True'
      }
      {
        name: 'AgentlessDiscoveryForKubernetes' // portal: K8S API access (agentless posture, inventory, attack-path context)
        isEnabled: 'True'
      }
      {
        name: 'ContainerSensor' // portal: Defender sensor (runtime threat detection; auto-provisioned by policy)
        isEnabled: 'True'
      }
      {
        name: 'AgentlessVmScanning' // portal: Agentless scanning for machines
        isEnabled: enableAgentlessVmScanning ? 'True' : 'False'
        additionalExtensionProperties: {
          ExclusionTags: '[]'
        }
      }
    ] : null
  }
}

output pricingTier string = containersPlan.properties.pricingTier
