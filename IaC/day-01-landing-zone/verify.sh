#!/usr/bin/env bash
# Day 1 read-only state check. Changes nothing. Run in Cloud Shell (Bash).
#   bash verify.sh            -> prints a PASS/WARN/FAIL line per control
set -uo pipefail

SUB=$(az account show --query id -o tsv)
pass(){ printf '  PASS  %s\n' "$*"; }
warn(){ printf '  WARN  %s\n' "$*"; }
fail(){ printf '  FAIL  %s\n' "$*"; }

echo "== 1. Offer and spending limit"
read -r QUOTA LIMIT < <(az rest --method get \
  --url "https://management.azure.com/subscriptions/$SUB?api-version=2022-12-01" \
  --query "[subscriptionPolicies.quotaId, subscriptionPolicies.spendingLimit]" -o tsv | tr '\n' ' ')
echo "  quotaId=$QUOTA spendingLimit=$LIMIT"
case "$LIMIT" in
  On) pass "Spending limit ON: charges stop when the credit runs out";;
  *)  warn "Spending limit is $LIMIT: budgets are your only early warning. Day 30 teardown is mandatory.";;
esac

echo "== 2. Resource providers"
REQ="Microsoft.Security Microsoft.PolicyInsights Microsoft.Network Microsoft.Storage Microsoft.KeyVault Microsoft.Sql Microsoft.ContainerService Microsoft.ContainerRegistry Microsoft.OperationalInsights Microsoft.Insights Microsoft.CognitiveServices Microsoft.MachineLearningServices"
REG=$(az provider list --query "[?registrationState=='Registered'].namespace" -o tsv | tr '[:upper:]' '[:lower:]')
for p in $REQ; do
  if grep -qx "$(echo "$p" | tr '[:upper:]' '[:lower:]')" <<<"$REG"; then pass "$p"; else fail "$p not registered"; fi
done

echo "== 3. Landing-zone groups and tags"
TODAY=$(date -u +%F)
for rg in rg-sc500-core-cc rg-sc500-data-cc rg-sc500-app-cc rg-sc500-vm-cc rg-sc500-aks-cc rg-sc500-sec-cc rg-sc500-ai-eus2; do
  J=$(az group show -n "$rg" --query "{l:location,p:tags.project,d:tags.DeleteAfter}" -o tsv 2>/dev/null) || { warn "$rg missing (expected after Day 15 for vm, Day 18 for aks)"; continue; }
  read -r L P D <<<"$J"
  msg="$rg location=$L project=$P DeleteAfter=$D"
  if [[ "$P" != "sc500-30d" ]]; then warn "$msg (project tag should be sc500-30d for scripts/teardown.sh)";
  elif [[ -z "$D" || "$D" == "None" || "$D" < "$TODAY" ]]; then warn "$msg (DeleteAfter missing or in the past)";
  else pass "$msg"; fi
done

echo "== 4. Budgets"
az consumption budget list --query "[].{name:name,amount:amount,grain:timeGrain,start:timePeriod.startDate,spent:currentSpend.amount}" -o table 2>/dev/null \
  || warn "Budget list unavailable (offer or permission). Check Cost Management > Budgets."

echo "== 5. Cost anomaly alerts"
az rest --method get --url "https://management.azure.com/subscriptions/$SUB/providers/Microsoft.CostManagement/scheduledActions?api-version=2023-11-01" \
  --query "value[?kind=='InsightAlert'].{name:name,status:properties.status}" -o table 2>/dev/null || warn "No anomaly alert API access"

echo "== 6. Defender for Cloud baseline (do not change anything here)"
az security pricing list --query "value[].{plan:name,tier:pricingTier,trialDaysLeft:freeTrialRemainingTime}" -o table 2>/dev/null
az rest --method get --url "https://management.azure.com/subscriptions/$SUB/providers/Microsoft.Security/secureScores/ascScore?api-version=2020-01-01" \
  --query "{current:properties.score.current,max:properties.score.max,percent:properties.score.percentage}" -o table 2>/dev/null || warn "Secure score not available yet"

echo "== 7. Regional vCPU quota (Canada Central)"
az vm list-usage -l canadacentral --query "[?name.value=='cores' || name.value=='standardBASv2Family' || name.value=='standardDASv5Family'].{family:localName,used:currentValue,limit:limit}" -o table

echo "== 8. Standing root elevation (should be empty after Day 3)"
ME=$(az ad signed-in-user show --query id -o tsv 2>/dev/null)
if [[ -n "$ME" ]]; then
  N=$(az role assignment list --scope / --assignee "$ME" --query "length([?roleDefinitionName=='User Access Administrator'])" -o tsv 2>/dev/null || echo 0)
  [[ "$N" == "0" ]] && pass "No User Access Administrator at root (/) for the signed-in user" || fail "UAA at root is still assigned: Entra ID > Properties > Access management for Azure resources = No"
fi
