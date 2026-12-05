#!/usr/bin/env bash
# Apply the Day 3 PIM activation policy to one role at one scope (idempotent PATCH).
#   bash set-pim-policy.sh <resource-group> <built-in role name> <approver UPN> <notify email>
#   bash set-pim-policy.sh rg-sc500-app-cc Contributor security.operator@<tenant> you@example.com
# Sets: max activation 1 h, MFA + justification on activation, single-stage approval by the
# approver, and an email to <notify email> whenever someone activates.
set -euo pipefail
RG=$1; ROLE=$2; APPROVER_UPN=$3; NOTIFY=$4
SUB=$(az account show --query id -o tsv); API=2020-10-01
SCOPE="/subscriptions/$SUB/resourceGroups/$RG"
ROLE_ID=$(az role definition list --name "$ROLE" --query "[0].name" -o tsv)
RD="$SCOPE/providers/Microsoft.Authorization/roleDefinitions/$ROLE_ID"
APPROVER_ID=$(az ad user show --id "$APPROVER_UPN" --query id -o tsv)
PID=$(az rest --method get --url "https://management.azure.com$SCOPE/providers/Microsoft.Authorization/roleManagementPolicyAssignments?api-version=$API&\$filter=roleDefinitionId eq '$RD'" --query "value[0].properties.policyId" -o tsv)
[ -z "$PID" ] && { echo "No PIM policy for $ROLE on $RG (is Entra ID P2 active?)"; exit 1; }

T='"target":{"caller":"EndUser","operations":["All"],"level":"Assignment"}'
BODY=$(cat <<JSON
{"properties":{"rules":[
 {"id":"Expiration_EndUser_Assignment","ruleType":"RoleManagementPolicyExpirationRule","isExpirationRequired":true,"maximumDuration":"PT1H",$T},
 {"id":"Enablement_EndUser_Assignment","ruleType":"RoleManagementPolicyEnablementRule","enabledRules":["MultiFactorAuthentication","Justification"],$T},
 {"id":"Approval_EndUser_Assignment","ruleType":"RoleManagementPolicyApprovalRule",$T,
  "setting":{"isApprovalRequired":true,"isApprovalRequiredForExtension":false,"isRequestorJustificationRequired":true,"approvalMode":"SingleStage",
   "approvalStages":[{"approvalStageTimeOutInDays":1,"isApproverJustificationRequired":true,"escalationTimeInMinutes":0,"isEscalationEnabled":false,
     "primaryApprovers":[{"id":"$APPROVER_ID","description":"$APPROVER_UPN","isBackup":false,"userType":"User"}]}]}},
 {"id":"Notification_Admin_EndUser_Assignment","ruleType":"RoleManagementPolicyNotificationRule","notificationType":"Email","recipientType":"Admin",
  "isDefaultRecipientsEnabled":true,"notificationLevel":"All","notificationRecipients":["$NOTIFY"],$T}
]}}
JSON
)
az rest --method patch --url "https://management.azure.com$PID?api-version=$API" --headers "Content-Type=application/json" --body "$BODY" \
  --query "properties.rules[?id=='Expiration_EndUser_Assignment' || id=='Enablement_EndUser_Assignment'].{rule:id,max:maximumDuration,enabled:join(',',enabledRules||[''])}" -o table
echo "Policy updated for $ROLE on $RG (approver: $APPROVER_UPN)."
