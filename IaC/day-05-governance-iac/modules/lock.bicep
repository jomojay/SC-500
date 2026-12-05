// Management-plane delete protection for the replay RG. Remove before teardown.
resource lock 'Microsoft.Authorization/locks@2020-05-01' = {
  name: 'lock-sc500-gov-bicep-nodelete'
  properties: {
    level: 'CanNotDelete'
    notes: 'Day 5 lab: proves update works and delete fails. Remove after evidence.'
  }
}
