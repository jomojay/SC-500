#!/usr/bin/env bash
# SC-500 Day 30 final teardown: discovers everything the 30-day labs created, then (only with --execute) removes it.
#
#   ./scripts/day-30-final-teardown.sh                 # PLAN mode (default): read-only inventory of what would be removed
#   CONFIRM_SC500_DELETE=DELETE-SC500-LAB ./scripts/day-30-final-teardown.sh --execute
#   ./scripts/day-30-final-teardown.sh --verify        # read-only sweep after deletion (run again 24h later)
#
# What it covers (Azure control plane only):
#   1. resource locks in rg-sc500-* groups            5. soft-deleted Foundry/Cognitive Services, APIM, Key Vaults (purge where allowed)
#   2. lab policy assignments (name/displayName sc500) 6. Security Copilot capacities (Microsoft.SecurityCopilot/capacities)
#   3. every Defender for Cloud plan set back to Free  7. subscription diagnostic settings named sc500-*
#   4. every rg-sc500-* resource group (+ tag check)    8. orphaned role assignments (deleted principals)
# NOT covered (portal/Graph, see labs/guided/day-30-guided.md Part 6): PIM assignments, M365/Purview/Copilot Studio trials,
# Entra users/app registrations/agent identities, Conditional Access policies, Sentinel data lake offboarding (support case).
set -uo pipefail

MODE=plan
case "${1:-}" in
  --execute) MODE=execute ;;
  --verify)  MODE=verify ;;
  ""|--plan) MODE=plan ;;
  *) echo "usage: $0 [--plan|--execute|--verify]"; exit 2 ;;
esac

SUB_ID="${AZURE_SUBSCRIPTION_ID:-$(az account show --query id -o tsv)}"
az account set --subscription "$SUB_ID"
SUB_NAME=$(az account show --query name -o tsv)
PREFIX="${SC500_RG_PREFIX:-rg-sc500-}"
ALLOW_UNTAGGED="${SC500_ALLOW_UNTAGGED:-false}"   # set true to delete rg-sc500-* groups that lack a project tag starting with sc500

if [[ "$MODE" == "execute" && "${CONFIRM_SC500_DELETE:-}" != "DELETE-SC500-LAB" ]]; then
  echo "Set CONFIRM_SC500_DELETE=DELETE-SC500-LAB to run --execute. Nothing was changed."; exit 1
fi

say()  { printf '\n\033[1m== %s\033[0m\n' "$*"; }
run()  { if [[ "$MODE" == "execute" ]]; then echo "+ $*"; "$@"; else echo "[plan] $*"; fi; }

echo "Subscription: $SUB_NAME   Mode: $MODE   RG prefix: $PREFIX"

# ---------------------------------------------------------------- discovery
mapfile -t RGS < <(az group list --query "[?starts_with(name, '$PREFIX')].name" -o tsv | sort)
DELETE_RGS=()
say "Resource groups matching ${PREFIX}*"
for rg in "${RGS[@]}"; do
  tag=$(az group show -n "$rg" --query "tags.project" -o tsv 2>/dev/null)
  if [[ "$tag" == sc500* || "$ALLOW_UNTAGGED" == "true" ]]; then
    DELETE_RGS+=("$rg"); printf '  %-32s project=%-12s -> delete\n' "$rg" "${tag:-<none>}"
  else
    printf '  %-32s project=%-12s -> SKIPPED (no sc500 tag; set SC500_ALLOW_UNTAGGED=true after checking it)\n' "$rg" "${tag:-<none>}"
  fi
done
[[ ${#RGS[@]} -eq 0 ]] && echo "  none"

if [[ "$MODE" != "verify" ]]; then
  # ------------------------------------------------------------ 1. locks
  say "1. Resource locks"
  for rg in "${DELETE_RGS[@]}"; do
    while IFS=$'\t' read -r id name; do
      [[ -n "$id" ]] && { echo "  $rg: $name"; run az lock delete --ids "$id"; }
    done < <(az lock list -g "$rg" --query "[].[id,name]" -o tsv)
  done

  # ------------------------------------------------------------ 2. policy assignments
  say "2. Lab policy assignments (name or displayName contains sc500)"
  while IFS=$'\t' read -r id dn; do
    [[ -n "$id" ]] && { echo "  $dn"; run az policy assignment delete --ids "$id"; }
  done < <(az policy assignment list --disable-scope-strict-match \
            --query "[?contains(to_lower(name),'sc500') || contains(to_lower(displayName || ''),'sc500')].[id,displayName]" -o tsv)

  # ------------------------------------------------------------ 3. Defender plans
  say "3. Defender for Cloud plans on Standard -> Free"
  while IFS=$'\t' read -r plan tier; do
    [[ "$tier" == "Standard" ]] && { echo "  $plan"; run az security pricing create -n "$plan" --tier free; }
  done < <(az security pricing list --query "value[].[name,pricingTier]" -o tsv)

  # ------------------------------------------------------------ 6. Security Copilot capacity (before RGs, it bills hourly)
  say "6. Security Copilot capacities"
  while read -r id; do [[ -n "$id" ]] && run az resource delete --ids "$id"; done \
    < <(az resource list --resource-type Microsoft.SecurityCopilot/capacities --query "[].id" -o tsv)

  # ------------------------------------------------------------ 7. subscription diagnostic settings
  say "7. Subscription Activity log diagnostic settings named sc500-*"
  while read -r n; do [[ -n "$n" ]] && run az monitor diagnostic-settings subscription delete --name "$n" --yes; done \
    < <(az monitor diagnostic-settings subscription list --query "value[?starts_with(name,'sc500')].name" -o tsv)

  # ------------------------------------------------------------ 4. resource groups
  say "4. Delete resource groups (async)"
  for rg in "${DELETE_RGS[@]}"; do run az group delete -n "$rg" --yes --no-wait; done
  if [[ "$MODE" == "execute" && ${#DELETE_RGS[@]} -gt 0 ]]; then
    echo "  waiting for deletions (AKS/APIM can take 20-45 min)..."
    for rg in "${DELETE_RGS[@]}"; do az group wait -n "$rg" --deleted --timeout 3600 2>/dev/null && echo "  deleted: $rg"; done
  fi

  # ------------------------------------------------------------ 5. soft-deleted resources
  say "5. Soft-deleted resources"
  while IFS=$'\t' read -r name loc did; do
    [[ -z "$name" ]] && continue
    rg=$(sed -E 's#.*/resourceGroups/([^/]+)/.*#\1#' <<<"$did")
    [[ "$rg" == ${PREFIX}* ]] && { echo "  Cognitive Services/Foundry: $name ($rg)"; run az cognitiveservices account purge -n "$name" -g "$rg" -l "$loc"; }
  done < <(az cognitiveservices account list-deleted --query "[].[name,location,id]" -o tsv 2>/dev/null)
  while IFS=$'\t' read -r name loc; do
    [[ -n "$name" ]] && { echo "  APIM: $name"; run az apim deletedservice purge --service-name "$name" --location "$loc"; }
  done < <(az apim deletedservice list --query "[?contains(serviceId,'/resourceGroups/$PREFIX')].[name,location]" -o tsv 2>/dev/null)
  while IFS=$'\t' read -r name loc pp; do
    [[ -z "$name" ]] && continue
    if [[ "$pp" == "true" ]]; then echo "  Key Vault $name has purge protection: it stays soft-deleted (no cost) until its retention ends"
    else echo "  Key Vault: $name"; run az keyvault purge -n "$name" -l "$loc"; fi
  done < <(az keyvault list-deleted --resource-type vault --query "[?contains(properties.vaultId,'/resourceGroups/$PREFIX')].[name,properties.location,properties.purgeProtectionEnabled]" -o tsv 2>/dev/null)

  # ------------------------------------------------------------ 8. orphaned role assignments
  say "8. Orphaned role assignments (principal deleted)"
  while read -r id; do [[ -n "$id" ]] && run az role assignment delete --ids "$id"; done \
    < <(az role assignment list --all --query "[?(principalType=='Unknown' || principalName=='') && contains(scope, '$SUB_ID')].id" -o tsv 2>/dev/null)
fi

# ---------------------------------------------------------------- verification sweep (always runs)
say "VERIFY: billable resource types left in the subscription"
TYPES="Microsoft.Compute/virtualMachines Microsoft.Compute/disks Microsoft.Compute/snapshots Microsoft.Network/publicIPAddresses \
Microsoft.Network/networkInterfaces Microsoft.Network/applicationGateways Microsoft.Network/azureFirewalls Microsoft.Network/bastionHosts \
Microsoft.Network/virtualNetworkGateways Microsoft.Network/vpnGateways Microsoft.Network/virtualHubs Microsoft.Network/privateEndpoints \
Microsoft.Network/natGateways Microsoft.ContainerService/managedClusters Microsoft.ContainerRegistry/registries Microsoft.Sql/servers \
Microsoft.ApiManagement/service Microsoft.CognitiveServices/accounts Microsoft.MachineLearningServices/workspaces \
Microsoft.OperationalInsights/workspaces Microsoft.App/managedEnvironments Microsoft.Web/serverFarms Microsoft.Storage/storageAccounts \
Microsoft.KeyVault/vaults Microsoft.Logic/workflows Microsoft.HybridCompute/machines Microsoft.SecurityCopilot/capacities \
Microsoft.ManagedIdentity/userAssignedIdentities"
left=0
for t in $TYPES; do
  out=$(az resource list --resource-type "$t" --query "[].{name:name, rg:resourceGroup}" -o tsv)
  if [[ -n "$out" ]]; then left=1; echo "  $t"; echo "$out" | sed 's/^/      /'; fi
done
[[ $left -eq 0 ]] && echo "  none of the tracked billable types remain"

say "VERIFY: Defender plans still on Standard"
az security pricing list --query "value[?pricingTier=='Standard'].name" -o tsv | sed 's/^/  /' | grep . || echo "  none"

say "VERIFY: remaining ${PREFIX}* groups"
az group list --query "[?starts_with(name, '$PREFIX')].{name:name, state:properties.provisioningState}" -o tsv | sed 's/^/  /' | grep . || echo "  none"

echo
echo "Next: complete the manual checklist in labs/guided/day-30-guided.md Part 6, then recheck Cost Management in 24-72 hours."
