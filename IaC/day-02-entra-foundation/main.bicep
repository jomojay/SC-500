// Day 2 - Entra identity foundation: the four access groups as code (Microsoft Graph Bicep, GA).
// Deploy with a RESOURCE GROUP deployment (it only stores the deployment record; no Azure
// resource is created and nothing is billed):
//   az deployment group create -g rg-sc500-core-cc -n d02-graph -f main.bicep -p main.bicepparam
//
// READ BEFORE DEPLOYING AGAINST YOUR EXISTING TENANT
//  - Graph Bicep matches groups by `uniqueName`. Groups made in the portal have none, so a
//    deploy CREATES DUPLICATES unless you first back-fill uniqueName on the existing groups
//    (guide Part 7.2, one-way and immutable). The safe default is the read-only
//    Verify-EntraFoundation.ps1.
//  - Users are referenced with `existing` (Graph Bicep cannot create users). Create users in
//    the portal or with Microsoft Graph PowerShell.
//  - Membership uses 'append', so a deploy never removes a member you added by hand.
//  - Authentication-method policy, TAP and authentication strengths are not Bicep types;
//    the PowerShell script covers them.
extension microsoftGraphV1

@description('Your tenant domain, e.g. contoso.onmicrosoft.com. Not a secret, but keep it out of public evidence.')
param tenantDomain string

@description('Group definitions. uniqueName must equal what you back-filled (guide 7.2).')
param groups array = [
  {
    uniqueName: 'GRP-Pathfinder-Users'
    description: 'Pathfinder application users (app access, not privileged).'
    members: ['alex.counsellor']
  }
  {
    uniqueName: 'GRP-Pathfinder-Developers'
    description: 'Pathfinder developers. Azure RBAC on data/app RGs is assigned on Day 3.'
    members: ['dev.pathfinder']
  }
  {
    uniqueName: 'GRP-Platform-Ops'
    description: 'Platform operations. PIM-eligible Contributor on infra RGs (Day 3).'
    members: ['platform.operator']
  }
  {
    uniqueName: 'GRP-Cloud-SecOps'
    description: 'Cloud security operations. Security Reader + network diagnostics (Day 3).'
    members: ['security.operator']
  }
]

// Every distinct alias, looked up once.
var aliases = union(flatten(map(groups, g => g.members)), [])

resource users 'Microsoft.Graph/users@v1.0' existing = [for a in aliases: {
  userPrincipalName: '${a}@${tenantDomain}'
}]

resource accessGroups 'Microsoft.Graph/groups@v1.0' = [for g in groups: {
  uniqueName: g.uniqueName
  displayName: g.uniqueName
  mailNickname: g.uniqueName
  description: g.description
  mailEnabled: false
  securityEnabled: true
  // isAssignableToRole is left unset on purpose: it can only be chosen at creation,
  // and access groups must never be role-assignable (Day 2 design).
  members: {
    relationshipSemantics: 'append'
    relationships: [for m in g.members: users[indexOf(aliases, m)].id]
  }
}]

output groupObjectIds array = [for (g, i) in groups: {
  name: g.uniqueName
  id: accessGroups[i].id
}]
