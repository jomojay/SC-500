// Azure Firewall Basic + Basic policy (network rule, application rules, threat intel in Alert mode) + resource-specific logs.
// Billing: about US$0.395/hour deployment + US$0.065/GB + 2 x US$0.005/hour public IPs (Canada Central, Dec 2026).
param location string
param tags object
param firewallSubnetId string
param firewallMgmtSubnetId string

@description('Source range allowed through the firewall (the test subnet).')
param testSubnetPrefix string

@description('Optional Log Analytics workspace resource ID. Empty = no diagnostics.')
param workspaceResourceId string = ''

resource pip 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
  name: 'pip-afw-sc500-bicep'
  location: location
  tags: tags
  sku: {
    name: 'Standard'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
  }
}

resource pipMgmt 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
  name: 'pip-afw-sc500-bicep-mgmt'
  location: location
  tags: tags
  sku: {
    name: 'Standard'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
  }
}

resource policy 'Microsoft.Network/firewallPolicies@2024-05-01' = {
  name: 'afwp-sc500-bicep'
  location: location
  tags: tags
  properties: {
    sku: {
      tier: 'Basic'
    }
    // Basic supports Alert only. Alert-and-deny needs Standard or Premium.
    threatIntelMode: 'Alert'
  }
}

resource rcg 'Microsoft.Network/firewallPolicies/ruleCollectionGroups@2024-05-01' = {
  parent: policy
  name: 'rcg-sc500-lab'
  properties: {
    priority: 200
    ruleCollections: [
      {
        // Network rules are processed BEFORE application rules, whatever the priorities say.
        ruleCollectionType: 'FirewallPolicyFilterRuleCollection'
        name: 'net-allow'
        priority: 200
        action: {
          type: 'Allow'
        }
        rules: [
          {
            ruleType: 'NetworkRule'
            name: 'allow-cloudflare-http'
            ipProtocols: [
              'TCP'
            ]
            sourceAddresses: [
              testSubnetPrefix
            ]
            destinationAddresses: [
              '1.1.1.1'
            ]
            destinationPorts: [
              '80'
            ]
          }
        ]
      }
      {
        ruleCollectionType: 'FirewallPolicyFilterRuleCollection'
        name: 'app-allow'
        priority: 300
        action: {
          type: 'Allow'
        }
        rules: [
          {
            ruleType: 'ApplicationRule'
            name: 'allow-learn'
            protocols: [
              {
                protocolType: 'Https'
                port: 443
              }
            ]
            sourceAddresses: [
              testSubnetPrefix
            ]
            targetFqdns: [
              'learn.microsoft.com'
            ]
          }
          {
            ruleType: 'ApplicationRule'
            name: 'allow-egress-ip-check'
            protocols: [
              {
                protocolType: 'Https'
                port: 443
              }
            ]
            sourceAddresses: [
              testSubnetPrefix
            ]
            targetFqdns: [
              'api.ipify.org'
            ]
          }
          {
            // Lets the test client pull its image if the pull path uses the subnet.
            ruleType: 'ApplicationRule'
            name: 'allow-mcr'
            protocols: [
              {
                protocolType: 'Https'
                port: 443
              }
            ]
            sourceAddresses: [
              testSubnetPrefix
            ]
            targetFqdns: [
              'mcr.microsoft.com'
              '*.data.mcr.microsoft.com'
            ]
          }
          {
            // Microsoft's documented threat-intel test FQDN. TI is evaluated before this rule and raises an alert.
            ruleType: 'ApplicationRule'
            name: 'allow-ti-test'
            protocols: [
              {
                protocolType: 'Http'
                port: 80
              }
            ]
            sourceAddresses: [
              testSubnetPrefix
            ]
            targetFqdns: [
              'testmaliciousdomain.eastus.cloudapp.azure.com'
            ]
          }
        ]
      }
    ]
  }
}

resource firewall 'Microsoft.Network/azureFirewalls@2024-05-01' = {
  name: 'afw-sc500-bicep'
  location: location
  tags: tags
  properties: {
    sku: {
      name: 'AZFW_VNet'
      tier: 'Basic'
    }
    firewallPolicy: {
      id: policy.id
    }
    ipConfigurations: [
      {
        name: 'ipconfig'
        properties: {
          subnet: {
            id: firewallSubnetId
          }
          publicIPAddress: {
            id: pip.id
          }
        }
      }
    ]
    managementIpConfiguration: {
      name: 'mgmt-ipconfig'
      properties: {
        subnet: {
          id: firewallMgmtSubnetId
        }
        publicIPAddress: {
          id: pipMgmt.id
        }
      }
    }
  }
  dependsOn: [
    rcg
  ]
}

resource diag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = if (!empty(workspaceResourceId)) {
  name: 'to-law-sc500-sec'
  scope: firewall
  properties: {
    workspaceId: workspaceResourceId
    // Resource-specific tables (AZFW*) instead of the legacy AzureDiagnostics table.
    logAnalyticsDestinationType: 'Dedicated'
    logs: [
      {
        category: 'AZFWNetworkRule'
        enabled: true
      }
      {
        category: 'AZFWApplicationRule'
        enabled: true
      }
      {
        category: 'AZFWThreatIntel'
        enabled: true
      }
      {
        category: 'AZFWNatRule'
        enabled: true
      }
    ]
  }
}

output privateIp string = firewall.properties.ipConfigurations[0].properties.privateIPAddress
output publicIp string = pip.properties.ipAddress
