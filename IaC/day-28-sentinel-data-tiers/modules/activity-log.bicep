// Subscription Activity log -> workspace (the "Azure Activity" connector, done the Azure Policy-free way).
targetScope = 'subscription'

param workspaceId string

resource activityToLaw 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'sc500-activity-to-bicep-law'
  properties: {
    workspaceId: workspaceId
    logs: [for c in [
      'Administrative'
      'Security'
      'Policy'
      'Alert'
      'Recommendation'
      'ServiceHealth'
      'ResourceHealth'
      'Autoscale'
    ]: {
      category: c
      enabled: true
    }]
  }
}
