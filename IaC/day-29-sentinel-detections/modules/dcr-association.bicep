param vmName string
param dcrId string
param associationName string

resource vm 'Microsoft.Compute/virtualMachines@2024-07-01' existing = {
  name: vmName
}

resource assoc 'Microsoft.Insights/dataCollectionRuleAssociations@2023-03-11' = {
  scope: vm
  name: associationName
  properties: {
    dataCollectionRuleId: dcrId
  }
}
