#!/usr/bin/env bash
# Sends five synthetic application-security records through the Logs Ingestion API.
# Usage: ./send-records.sh <logsIngestionEndpoint> <dcrImmutableId> [streamName]
# Needs: Monitoring Metrics Publisher on the DCR for the signed-in identity (role propagation can take ~10 min).
set -euo pipefail
ENDPOINT="${1:?logs ingestion endpoint (DCR > JSON view > endpoints.logsIngestion)}"
DCR_ID="${2:?DCR immutable ID (dcr-...)}"
STREAM="${3:-Custom-AppSecInput}"

now() { date -u -d "-$1 minutes" +%Y-%m-%dT%H:%M:%SZ; }

BODY=$(cat <<JSON
[
  {"TimeGenerated":"$(now 5)","Application":"pathfinder-web","EventType":"AuthFailure","Severity":"Medium","UserPrincipal":"test.user1@nces.example","ClientIp":"203.0.113.10","TargetResource":"/api/cases","Outcome":"Denied","Details":{"reason":"invalid token audience","synthetic":true}},
  {"TimeGenerated":"$(now 4)","Application":"pathfinder-web","EventType":"WafBlock","Severity":"High","UserPrincipal":"","ClientIp":"198.51.100.7","TargetResource":"/health?id=1' OR '1'='1","Outcome":"Blocked","Details":{"ruleId":"942100","synthetic":true}},
  {"TimeGenerated":"$(now 3)","Application":"pathfinder-agent","EventType":"PromptInjection","Severity":"Critical","UserPrincipal":"pcs-dev","ClientIp":"10.21.1.4","TargetResource":"foundry-endpoint","Outcome":"Detected","Details":{"shield":"indirect","synthetic":true}},
  {"TimeGenerated":"$(now 2)","Application":"pathfinder-admin","EventType":"Audit","Severity":"Low","UserPrincipal":"lab.agentadmin@nces.example","ClientIp":"203.0.113.20","TargetResource":"records-container","Outcome":"RoleAssigned","Details":{"role":"Storage Blob Data Reader","synthetic":true}},
  {"TimeGenerated":"$(now 1)","Application":"pathfinder-web","EventType":"PageView","Severity":"Informational","UserPrincipal":"test.user2@nces.example","ClientIp":"203.0.113.11","TargetResource":"/cases/123","Outcome":"Success","Details":{"latencyMs":84,"synthetic":true}}
]
JSON
)

TOKEN=$(az account get-access-token --resource https://monitor.azure.com --query accessToken -o tsv)
code=$(curl -s -o /tmp/ingest.out -w '%{http_code}' -X POST \
  "${ENDPOINT}/dataCollectionRules/${DCR_ID}/streams/${STREAM}?api-version=2023-01-01" \
  -H "Authorization: Bearer ${TOKEN}" -H "Content-Type: application/json" -d "${BODY}")
echo "HTTP ${code} (204 = accepted)"; [[ "$code" == "204" ]] || cat /tmp/ingest.out
