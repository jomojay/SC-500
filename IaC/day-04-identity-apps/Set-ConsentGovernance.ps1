<#
.SYNOPSIS
  Day 4 replay: user consent, permission classifications and the admin consent workflow as code.

.DESCRIPTION
  1. Classifies openid, profile, email, offline_access and User.Read (Microsoft Graph, delegated) as Low impact.
  2. Sets user consent to "Allow user consent for apps from verified publishers, for selected permissions"
     (policy microsoft-user-default-low) and keeps any other assigned policies (for example owned-resource policies).
  3. Turns on the admin consent workflow with the reviewer you pass (a user object ID), 30-day expiry, notifications on.
  -Plan prints the current and target values and writes nothing.

.EXAMPLE
  Connect-MgGraph -Scopes "Policy.ReadWrite.Authorization","Policy.ReadWrite.PermissionGrant","Policy.ReadWrite.ConsentRequest","Application.ReadWrite.All","Directory.Read.All" -UseDeviceCode
  ./Set-ConsentGovernance.ps1 -ReviewerUserId "<security.operator objectId>" -Plan
  ./Set-ConsentGovernance.ps1 -ReviewerUserId "<security.operator objectId>"
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string] $ReviewerUserId,
  [int] $RequestExpiryDays = 30,
  [switch] $Plan
)
$ErrorActionPreference = 'Stop'
$g = 'https://graph.microsoft.com/v1.0'
if (-not (Get-MgContext)) { throw 'Run Connect-MgGraph first (see .EXAMPLE).' }

# --- 1. Permission classifications on the Microsoft Graph service principal ---
$graphSp = (Invoke-MgGraphRequest -Method GET -Uri "$g/servicePrincipals?`$filter=appId eq '00000003-0000-0000-c000-000000000000'&`$select=id,oauth2PermissionScopes").value[0]
$current = (Invoke-MgGraphRequest -Method GET -Uri "$g/servicePrincipals/$($graphSp.id)/delegatedPermissionClassifications").value
foreach ($scope in 'openid','profile','email','offline_access','User.Read') {
  if ($current | Where-Object { $_.permissionName -eq $scope }) { Write-Host "OK    $scope already classified"; continue }
  $perm = $graphSp.oauth2PermissionScopes | Where-Object { $_.value -eq $scope }
  if ($Plan) { Write-Host "PLAN  classify $scope as low"; continue }
  Invoke-MgGraphRequest -Method POST -Uri "$g/servicePrincipals/$($graphSp.id)/delegatedPermissionClassifications" `
    -Body (@{ permissionId = $perm.id; permissionName = $scope; classification = 'low' } | ConvertTo-Json) -ContentType 'application/json' | Out-Null
  Write-Host "DONE  classify $scope as low"
}

# --- 2. User consent policy ---
$auth = Invoke-MgGraphRequest -Method GET -Uri "$g/policies/authorizationPolicy"
$assigned = @($auth.defaultUserRolePermissions.permissionGrantPoliciesAssigned)
Write-Host "Current user consent policies: $($assigned -join ', ')"
$target = @($assigned | Where-Object { $_ -notlike 'managePermissionGrantsForSelf.*' }) + 'managePermissionGrantsForSelf.microsoft-user-default-low'
if ($Plan) { Write-Host "PLAN  set permissionGrantPoliciesAssigned = $($target -join ', ')" }
else {
  Invoke-MgGraphRequest -Method PATCH -Uri "$g/policies/authorizationPolicy" -ContentType 'application/json' `
    -Body (@{ defaultUserRolePermissions = @{ permissionGrantPoliciesAssigned = $target } } | ConvertTo-Json -Depth 5) | Out-Null
  Write-Host "DONE  user consent -> verified publishers + low-impact permissions"
}

# --- 3. Admin consent workflow ---
$body = @{
  isEnabled             = $true
  notifyReviewers       = $true
  remindersEnabled      = $true
  requestDurationInDays = $RequestExpiryDays
  reviewers             = @(@{ query = "/users/$ReviewerUserId"; queryType = 'MicrosoftGraph' })
}
if ($Plan) { Write-Host "PLAN  admin consent workflow on, reviewer /users/$ReviewerUserId, expiry $RequestExpiryDays days" }
else {
  Invoke-MgGraphRequest -Method PUT -Uri "$g/policies/adminConsentRequestPolicy" -Body ($body | ConvertTo-Json -Depth 5) -ContentType 'application/json' | Out-Null
  Write-Host "DONE  admin consent workflow enabled (can take up to an hour to show for users)"
}

Invoke-MgGraphRequest -Method GET -Uri "$g/policies/adminConsentRequestPolicy" | ConvertTo-Json -Depth 5
