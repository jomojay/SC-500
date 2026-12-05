// Narrow AMA data collection rules: Linux Syslog (+ CEF), Windows selected Security event IDs.
param location string
param tags object
param namePrefix string
param workspaceId string
param linuxVmResourceIds array
param windowsVmResourceIds array

resource dcrLinux 'Microsoft.Insights/dataCollectionRules@2023-03-11' = {
  name: 'dcr-${namePrefix}-linux-syslog'
  location: location
  tags: tags
  kind: 'Linux'
  properties: {
    description: 'auth/authpriv Warning+ and CEF on local4 only. Nothing verbose.'
    dataSources: {
      syslog: [
        {
          name: 'authWarningPlus'
          streams: [ 'Microsoft-Syslog' ]
          facilityNames: [ 'auth', 'authpriv' ]
          logLevels: [ 'Warning', 'Error', 'Critical', 'Alert', 'Emergency' ]
        }
        {
          name: 'cefLocal4'
          streams: [ 'Microsoft-CommonSecurityLog' ]
          facilityNames: [ 'local4' ]
          logLevels: [ 'Info', 'Notice', 'Warning', 'Error', 'Critical', 'Alert', 'Emergency' ]
        }
      ]
    }
    destinations: {
      logAnalytics: [
        {
          name: 'law'
          workspaceResourceId: workspaceId
        }
      ]
    }
    dataFlows: [
      {
        streams: [ 'Microsoft-Syslog' ]
        destinations: [ 'law' ]
      }
      {
        streams: [ 'Microsoft-CommonSecurityLog' ]
        destinations: [ 'law' ]
      }
    ]
  }
}

resource dcrWindows 'Microsoft.Insights/dataCollectionRules@2023-03-11' = {
  name: 'dcr-${namePrefix}-windows-secevents'
  location: location
  tags: tags
  kind: 'Windows'
  properties: {
    description: 'Selected Security event IDs only (logon, failed logon, special privileges, process creation, account and group changes, log cleared).'
    dataSources: {
      windowsEventLogs: [
        {
          name: 'securitySelected'
          streams: [ 'Microsoft-SecurityEvent' ]
          xPathQueries: [
            'Security!*[System[(EventID=4624 or EventID=4625 or EventID=4672 or EventID=4688 or EventID=4720 or EventID=4728 or EventID=4732 or EventID=4740 or EventID=1102)]]'
          ]
        }
      ]
    }
    destinations: {
      logAnalytics: [
        {
          name: 'law'
          workspaceResourceId: workspaceId
        }
      ]
    }
    dataFlows: [
      {
        streams: [ 'Microsoft-SecurityEvent' ]
        destinations: [ 'law' ]
      }
    ]
  }
}

module linuxAssoc 'dcr-association.bicep' = [for (vmId, i) in linuxVmResourceIds: {
  name: 'd29-linux-assoc-${i}'
  scope: resourceGroup(split(vmId, '/')[2], split(vmId, '/')[4])
  params: {
    vmName: last(split(vmId, '/'))
    dcrId: dcrLinux.id
    associationName: 'dcra-${namePrefix}-syslog'
  }
}]

module windowsAssoc 'dcr-association.bicep' = [for (vmId, i) in windowsVmResourceIds: {
  name: 'd29-windows-assoc-${i}'
  scope: resourceGroup(split(vmId, '/')[2], split(vmId, '/')[4])
  params: {
    vmName: last(split(vmId, '/'))
    dcrId: dcrWindows.id
    associationName: 'dcra-${namePrefix}-secevents'
  }
}]

output linuxDcrId string = dcrLinux.id
output windowsDcrId string = dcrWindows.id
