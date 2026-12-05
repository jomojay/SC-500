#!/usr/bin/env bash
# Day 3 read-only check of your REAL (portal) RBAC + PIM build. Changes nothing.
#   bash verify-rbac.sh
set -uo pipefail
SUB=$(az account show --query id -o tsv)
API=2020-10-01
gid(){ az ad group show -g "$1" --query id -o tsv 2>/dev/null; }
SECOPS=$(gid GRP-Cloud-SecOps); PLAT=$(gid GRP-Platform-Ops); DEV=$(gid GRP-Pathfinder-Developers)
name_of(){ case "$1" in "$SECOPS") echo GRP-Cloud-SecOps;; "$PLAT") echo GRP-Platform-Ops;; "$DEV") echo GRP-Pathfinder-Developers;; *) echo "$1";; esac; }

echo "== 1. Standing privileged roles at SUBSCRIPTION scope (expect only your admin as Owner)"
az role assignment list --scope "/subscriptions/$SUB" --include-inherited \
  --query "[?contains(['Owner','Contributor','User Access Administrator','Role Based Access Control Administrator'], roleDefinitionName)].{role:roleDefinitionName,who:principalName,type:principalType,scope:scope}" -o table

echo "== 2. Root elevation (expect no User Access Administrator at /)"
az role assignment list --scope / --query "[?roleDefinitionName=='User Access Administrator'].{who:principalName,scope:scope}" -o table 2>/dev/null || echo "  (not readable without elevation: that is the expected state)"

echo "== 3. ACTIVE assignments for the three groups, per lab RG"
for rg in $(az group list --query "[?starts_with(name,'rg-sc500-')].name" -o tsv); do
  az role assignment list -g "$rg" --query "[?principalType=='Group'].{rg:'$rg',role:roleDefinitionName,group:principalName}" -o tsv
done | sort | column -t

echo "== 4. ELIGIBLE (PIM) assignments - not visible to 'az role assignment list'"
az rest --method get --url "https://management.azure.com/subscriptions/$SUB/providers/Microsoft.Authorization/roleEligibilityScheduleInstances?api-version=$API&\$filter=atScope()" \
  --query "value[].{p:properties.principalId,role:properties.expandedProperties.roleDefinition.displayName,scope:properties.expandedProperties.scope.displayName,end:properties.endDateTime}" -o tsv \
  | while IFS=$'\t' read -r p role scope end; do printf '  %-26s %-40s %-22s ends=%s\n' "$(name_of "$p")" "$role" "$scope" "${end:-never}"; done

echo "== 5. Custom role"
az role definition list --custom-role-only true --query "[?starts_with(roleName,'NCES')].{name:roleName,scopes:join(', ',assignableScopes)}" -o table
WRITES=$(az role definition list --name "NCES Network Diagnostics Operator" --query "[0].permissions[0].actions[?contains(@,'write') || contains(@,'delete') || @=='*']" -o tsv)
[ -z "$WRITES" ] && echo "  PASS  no write/delete/* actions" || echo "  FAIL  write-capable actions: $WRITES"

echo "== 6. PIM policy for Contributor on rg-sc500-app-cc (expect PT1H, MFA+Justification, approval)"
SCOPE="/subscriptions/$SUB/resourceGroups/rg-sc500-app-cc"
RD="$SCOPE/providers/Microsoft.Authorization/roleDefinitions/b24988ac-6180-42a0-ad2c-20f7382dd24c"
PID=$(az rest --method get --url "https://management.azure.com$SCOPE/providers/Microsoft.Authorization/roleManagementPolicyAssignments?api-version=$API&\$filter=roleDefinitionId eq '$RD'" --query "value[0].properties.policyId" -o tsv 2>/dev/null)
if [ -n "$PID" ]; then
  az rest --method get --url "https://management.azure.com$PID?api-version=$API" --query "{maxActivation: properties.rules[?id=='Expiration_EndUser_Assignment'].maximumDuration | [0], enablement: join(',', properties.rules[?id=='Enablement_EndUser_Assignment'].enabledRules | [0]), approval: properties.rules[?id=='Approval_EndUser_Assignment'].setting.isApprovalRequired | [0], approvers: join(',', properties.rules[?id=='Approval_EndUser_Assignment'].setting.approvalStages[0].primaryApprovers[].description | [0])}" -o table
else echo "  WARN  no policy found (PIM not licensed, or scope never onboarded)"; fi

echo "== 7. Recent PIM activations (last 7 days)"
az rest --method get --url "https://management.azure.com/subscriptions/$SUB/providers/Microsoft.Authorization/roleAssignmentScheduleRequests?api-version=$API&\$filter=atScope()" \
  --query "value[?properties.requestType=='SelfActivate'].{when:properties.createdOn,role:properties.expandedProperties.roleDefinition.displayName,scope:properties.expandedProperties.scope.displayName,status:properties.status,why:properties.justification}" -o table
