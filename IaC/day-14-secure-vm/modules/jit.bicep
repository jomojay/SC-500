// Defender for Cloud just-in-time policy for SSH. Defender writes the NSG Deny rule when the policy is saved,
// and a temporary Allow rule (source = requester's prefix) for each approved request.
param location string
param vmId string
param maxDuration string

resource jit 'Microsoft.Security/locations/jitNetworkAccessPolicies@2020-01-01' = {
  name: '${location}/default'
  kind: 'Basic'
  properties: {
    virtualMachines: [
      {
        id: vmId
        ports: [
          {
            number: 22
            protocol: 'TCP'
            allowedSourceAddressPrefix: '*' // "per request": the requester states the narrow source in each request
            maxRequestAccessDuration: maxDuration
          }
        ]
      }
    ]
  }
}

output policyId string = jit.id
