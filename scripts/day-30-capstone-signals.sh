#!/usr/bin/env bash
# Day 30 capstone: sends the synthetic application/AI signals for the incident story into the Day 28 custom table.
# Usage: ./scripts/day-30-capstone-signals.sh <logsIngestionEndpoint> <dcrImmutableId> [streamName]
#   Portal build (Day 28 Part 5): stream Custom-AppSecEvents_CL, endpoint = dce-sc500-cc logs ingestion URI
# Needs Monitoring Metrics Publisher on the DCR (granted on Day 28).
set -euo pipefail
ENDPOINT="${1:?logs ingestion endpoint}"
DCR_ID="${2:?DCR immutable ID}"
STREAM="${3:-Custom-AppSecEvents_CL}"
FOUNDRY="${CAPSTONE_FOUNDRY_HOST:-aif-sc500-pathfinder.openai.azure.com}"
APIM="${CAPSTONE_APIM_HOST:-apim-sc500-gw.azure-api.net}"

ts() { date -u -d "-$1 minutes" +%Y-%m-%dT%H:%M:%SZ; }

BODY=$(cat <<JSON
[
  {"TimeGenerated":"$(ts 30)","Application":"pathfinder-agent","EventType":"GatewayCall","Severity":"Informational","UserPrincipal":"pcs-dev","ClientIp":"10.21.1.4","TargetResource":"https://$APIM/openai/deployments/chat","Outcome":"Success","Details":{"path":"ai-gateway","tokens":412,"synthetic":true,"capstone":true}},
  {"TimeGenerated":"$(ts 22)","Application":"pathfinder-agent","EventType":"DocumentRetrieved","Severity":"Low","UserPrincipal":"pcs-dev","ClientIp":"10.21.1.4","TargetResource":"records/partner-roster.txt","Outcome":"Success","Details":{"note":"retrieved doc contains hidden instruction","synthetic":true,"capstone":true}},
  {"TimeGenerated":"$(ts 20)","Application":"pathfinder-agent","EventType":"PromptInjection","Severity":"High","UserPrincipal":"pcs-dev","ClientIp":"10.21.1.4","TargetResource":"https://$APIM/openai/deployments/chat","Outcome":"Detected","Details":{"shield":"indirect","attack":"exfiltrate client IDs to external URL","synthetic":true,"capstone":true}},
  {"TimeGenerated":"$(ts 15)","Application":"pathfinder-agent","EventType":"DirectModelCall","Severity":"Critical","UserPrincipal":"pcs-dev","ClientIp":"198.51.100.23","TargetResource":"https://$FOUNDRY/openai/deployments/chat","Outcome":"Success","Details":{"path":"BYPASSED ai-gateway","auth":"Entra token","synthetic":true,"capstone":true}},
  {"TimeGenerated":"$(ts 12)","Application":"pathfinder-agent","EventType":"DataExfilAttempt","Severity":"Critical","UserPrincipal":"pcs-dev","ClientIp":"198.51.100.23","TargetResource":"https://attacker.example/collect","Outcome":"Unknown","Details":{"records":5,"synthetic":true,"capstone":true}}
]
JSON
)
TOKEN=$(az account get-access-token --resource https://monitor.azure.com --query accessToken -o tsv)
code=$(curl -s -o /tmp/capstone.out -w '%{http_code}' -X POST \
  "${ENDPOINT}/dataCollectionRules/${DCR_ID}/streams/${STREAM}?api-version=2023-01-01" \
  -H "Authorization: Bearer ${TOKEN}" -H "Content-Type: application/json" -d "${BODY}")
echo "HTTP ${code} (204 = accepted)"; [[ "$code" == "204" ]] || cat /tmp/capstone.out
