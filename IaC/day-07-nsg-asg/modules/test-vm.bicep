// Small Ubuntu 24.04 test VM: Trusted Launch, no public IP, SSH key only, NIC in one ASG.
// listenPorts: cloud-init starts a tiny HTTP listener on each port so connection tests have something to hit.
param location string
param tags object
param vmName string
param subnetId string
param asgId string
param adminPublicKey string
param listenPorts int[]

@description('Local admin user name (SSH key only, no password).')
param adminUsername string = 'azureuser'

@description('Cheapest current B-series that runs Ubuntu comfortably for a few hours.')
param vmSize string = 'Standard_B2ats_v2'

// One background HTTP listener per port, started at first boot (no reboot persistence needed for a lab).
var listenCmds = [for p in listenPorts: '- [ sh, -c, "nohup python3 -m http.server ${p} --directory /tmp >/dev/null 2>&1 &" ]\n']
var cloudInit = '#cloud-config\nruncmd:\n- [ sh, -c, "echo sc500-ready" ]\n${join(listenCmds, '')}'

resource nic 'Microsoft.Network/networkInterfaces@2024-05-01' = {
  name: 'nic-${vmName}'
  location: location
  tags: tags
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          privateIPAllocationMethod: 'Dynamic'
          subnet: {
            id: subnetId
          }
          applicationSecurityGroups: [
            { id: asgId }
          ]
        }
      }
    ]
  }
}

resource vm 'Microsoft.Compute/virtualMachines@2024-07-01' = {
  name: vmName
  location: location
  tags: tags
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    hardwareProfile: {
      vmSize: vmSize
    }
    securityProfile: {
      securityType: 'TrustedLaunch'
      uefiSettings: {
        secureBootEnabled: true
        vTpmEnabled: true
      }
    }
    osProfile: {
      computerName: vmName
      adminUsername: adminUsername
      customData: base64(cloudInit)
      linuxConfiguration: {
        disablePasswordAuthentication: true
        ssh: {
          publicKeys: [
            {
              path: '/home/${adminUsername}/.ssh/authorized_keys'
              keyData: adminPublicKey
            }
          ]
        }
      }
    }
    storageProfile: {
      imageReference: {
        publisher: 'Canonical'
        offer: 'ubuntu-24_04-lts'
        sku: 'server'
        version: 'latest'
      }
      osDisk: {
        createOption: 'FromImage'
        deleteOption: 'Delete'
        managedDisk: {
          storageAccountType: 'StandardSSD_LRS'
        }
      }
    }
    networkProfile: {
      networkInterfaces: [
        {
          id: nic.id
          properties: {
            deleteOption: 'Delete'
          }
        }
      ]
    }
    diagnosticsProfile: {
      bootDiagnostics: {
        enabled: true
      }
    }
  }
}

output privateIp string = nic.properties.ipConfigurations[0].properties.privateIPAddress
output principalId string = vm.identity.principalId
