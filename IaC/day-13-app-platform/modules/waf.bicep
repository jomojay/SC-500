// Application Gateway WAF_v2 + WAF policy (DRS 2.2 + Bot Manager 1.1), custom rules,
// a targeted exclusion, and resource-specific diagnostics to Log Analytics.
// COST: fixed ~USD 0.44-0.50/hour + capacity units while it exists. Delete right after testing.
param location string
param tags object
param suffix string
param subnetId string
param backendFqdn string
@allowed([
  'Detection'
  'Prevention'
])
param wafMode string
param workspaceResourceId string

var agwName = 'agw-sc500-d13-${suffix}'
var agwId = resourceId('Microsoft.Network/applicationGateways', agwName)

resource pip 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
  name: 'pip-${agwName}'
  location: location
  tags: tags
  sku: {
    name: 'Standard'
  }
  properties: {
    publicIPAllocationMethod: 'Static'
  }
}

resource policy 'Microsoft.Network/ApplicationGatewayWebApplicationFirewallPolicies@2024-05-01' = {
  name: 'wafpol-sc500-d13-${suffix}'
  location: location
  tags: tags
  properties: {
    policySettings: {
      state: 'Enabled'
      mode: wafMode
      requestBodyCheck: true
      requestBodyEnforcement: true
      requestBodyInspectLimitInKB: 128
      maxRequestBodySizeInKb: 128
      fileUploadEnforcement: true
      fileUploadLimitInMb: 10
      customBlockResponseStatusCode: 403
    }
    customRules: [
      {
        // Demo deny rule: any request carrying ?lab=blockme is blocked (proves custom rules run first).
        name: 'BlockLabMarker'
        priority: 10
        ruleType: 'MatchRule'
        action: 'Block'
        state: 'Enabled'
        matchConditions: [
          {
            matchVariables: [
              {
                variableName: 'QueryString'
              }
            ]
            operator: 'Contains'
            negationConditon: false
            matchValues: [
              'lab=blockme'
            ]
            transforms: [
              'Lowercase'
              'UrlDecode'
            ]
          }
        ]
      }
      {
        // Per-client-IP throttle: more than 100 requests/minute -> block.
        name: 'RateLimitPerClientIp'
        priority: 20
        ruleType: 'RateLimitRule'
        rateLimitDuration: 'OneMin'
        rateLimitThreshold: 100
        action: 'Block'
        state: 'Enabled'
        groupByUserSession: [
          {
            groupByVariables: [
              {
                variableName: 'ClientAddr'
              }
            ]
          }
        ]
        matchConditions: [
          {
            matchVariables: [
              {
                variableName: 'RequestUri'
              }
            ]
            operator: 'BeginsWith'
            negationConditon: false
            matchValues: [
              '/'
            ]
          }
        ]
      }
    ]
    managedRules: {
      managedRuleSets: [
        {
          ruleSetType: 'Microsoft_DefaultRuleSet'
          ruleSetVersion: '2.2'
        }
        {
          ruleSetType: 'Microsoft_BotManagerRuleSet'
          ruleSetVersion: '1.1'
        }
      ]
      exclusions: [
        {
          // Free-text case notes legitimately contain SQL-ish words. Exclude ONLY that field,
          // ONLY from the SQLI group - never the whole rule set.
          matchVariable: 'RequestArgNames'
          selectorMatchOperator: 'Equals'
          selector: 'notes'
          exclusionManagedRuleSets: [
            {
              ruleSetType: 'Microsoft_DefaultRuleSet'
              ruleSetVersion: '2.2'
              ruleGroups: [
                {
                  ruleGroupName: 'SQLI'
                  rules: []
                }
              ]
            }
          ]
        }
      ]
    }
  }
}

resource agw 'Microsoft.Network/applicationGateways@2024-05-01' = {
  name: agwName
  location: location
  tags: tags
  properties: {
    sku: {
      name: 'WAF_v2'
      tier: 'WAF_v2'
    }
    autoscaleConfiguration: {
      minCapacity: 0
      maxCapacity: 2
    }
    firewallPolicy: {
      id: policy.id
    }
    gatewayIPConfigurations: [
      {
        name: 'gwipc'
        properties: {
          subnet: {
            id: subnetId
          }
        }
      }
    ]
    frontendIPConfigurations: [
      {
        name: 'fe-public'
        properties: {
          publicIPAddress: {
            id: pip.id
          }
        }
      }
    ]
    frontendPorts: [
      {
        name: 'port-80'
        properties: {
          port: 80
        }
      }
    ]
    backendAddressPools: [
      {
        name: 'pool-webapp'
        properties: {
          backendAddresses: [
            {
              fqdn: backendFqdn
            }
          ]
        }
      }
    ]
    probes: [
      {
        name: 'probe-health'
        properties: {
          protocol: 'Https'
          path: '/health'
          interval: 30
          timeout: 30
          unhealthyThreshold: 3
          pickHostNameFromBackendHttpSettings: true
          match: {
            statusCodes: [
              '200-399'
            ]
          }
        }
      }
    ]
    backendHttpSettingsCollection: [
      {
        name: 'bes-webapp-https'
        properties: {
          port: 443
          protocol: 'Https'
          cookieBasedAffinity: 'Disabled'
          pickHostNameFromBackendAddress: true
          requestTimeout: 30
          probe: {
            id: '${agwId}/probes/probe-health'
          }
        }
      }
    ]
    httpListeners: [
      {
        name: 'listener-http'
        properties: {
          frontendIPConfiguration: {
            id: '${agwId}/frontendIPConfigurations/fe-public'
          }
          frontendPort: {
            id: '${agwId}/frontendPorts/port-80'
          }
          protocol: 'Http'
        }
      }
    ]
    requestRoutingRules: [
      {
        name: 'rule-webapp'
        properties: {
          ruleType: 'Basic'
          priority: 100
          httpListener: {
            id: '${agwId}/httpListeners/listener-http'
          }
          backendAddressPool: {
            id: '${agwId}/backendAddressPools/pool-webapp'
          }
          backendHttpSettings: {
            id: '${agwId}/backendHttpSettingsCollection/bes-webapp-https'
          }
        }
      }
    ]
  }
}

resource diag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  scope: agw
  name: 'to-law-sc500-sec'
  properties: {
    workspaceId: workspaceResourceId
    logAnalyticsDestinationType: 'Dedicated' // AGWAccessLogs / AGWFirewallLogs tables
    logs: [
      {
        category: 'ApplicationGatewayAccessLog'
        enabled: true
      }
      {
        category: 'ApplicationGatewayFirewallLog'
        enabled: true
      }
    ]
  }
}

output publicIp string = pip.properties.ipAddress
