// Tiny ACI test client in the spoke test subnet. Every 30 s it prints its egress IP and an HTTP code per destination.
// Read results with: az container logs -g rg-sc500-net-bicep-cc -n aci-sc500-fwtest-bicep
// 2xx/3xx = reached, 470 = firewall denied an HTTP request, 000 = no connection (HTTPS deny is a reset).
param location string
param tags object
param subnetId string

var script = '''
t(){ printf "%s %-24s %s\n" "$(date -u +%T)" "$1" "$(curl -s -o /dev/null -m 8 -w %{http_code} "${@:3}" "$2")"; }
while true; do
  echo "--- egress IP: $(curl -s -m 8 https://api.ipify.org)"
  t net-allow-1.1.1.1 http://1.1.1.1
  t no-rule-1.0.0.1 http://1.0.0.1
  t app-allow-learn https://learn.microsoft.com/en-us/
  t app-deny-example-http http://www.example.com
  t app-deny-bing-https https://www.bing.com
  t ti-test-domain http://testmaliciousdomain.eastus.cloudapp.azure.com --resolve testmaliciousdomain.eastus.cloudapp.azure.com:80:1.2.3.4
  sleep 30
done
'''

resource aci 'Microsoft.ContainerInstance/containerGroups@2023-05-01' = {
  name: 'aci-sc500-fwtest-bicep'
  location: location
  tags: tags
  properties: {
    osType: 'Linux'
    restartPolicy: 'Never'
    subnetIds: [
      {
        id: subnetId
      }
    ]
    containers: [
      {
        name: 'curl-loop'
        properties: {
          image: 'mcr.microsoft.com/azure-cli:latest'
          command: [
            '/bin/bash'
            '-c'
            script
          ]
          resources: {
            requests: {
              cpu: 1
              memoryInGB: 1
            }
          }
        }
      }
    ]
  }
}

output name string = aci.name
