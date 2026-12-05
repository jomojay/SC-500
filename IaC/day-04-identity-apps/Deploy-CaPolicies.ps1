<#
.SYNOPSIS
  Day 4 replay: create or update the three lab Conditional Access policies from ca-policies/*.json.

.DESCRIPTION
  - Matches existing policies by displayName, so rerunning it never creates duplicates.
  - NEW policies are always created in Report-only (enabledForReportingButNotEnforced).
  - EXISTING policies keep their current state (a pilot you switched On stays On). Pass -ForceReportOnly to reset them.
  - Every policy excludes the emergency-access accounts you pass in. The script refuses to run without two of them.
  - -Plan prints what would change and writes nothing.

.EXAMPLE
  # Azure Cloud Shell (PowerShell)
  Connect-MgGraph -Scopes "Policy.Read.All","Policy.ReadWrite.ConditionalAccess","Application.Read.All" -UseDeviceCode
  ./Deploy-CaPolicies.ps1 -EmergencyAccountIds "<objectId-1>","<objectId-2>" -Plan
  ./Deploy-CaPolicies.ps1 -EmergencyAccountIds "<objectId-1>","<objectId-2>"
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)][ValidateCount(2, 10)][string[]] $EmergencyAccountIds,
  [string] $PolicyFolder = (Join-Path $PSScriptRoot 'ca-policies'),
  [switch] $SkipRiskPolicy,      # use when the tenant has no Entra ID P2
  [switch] $ForceReportOnly,
  [switch] $Plan
)
$ErrorActionPreference = 'Stop'
$base = 'https://graph.microsoft.com/v1.0/identity/conditionalAccess/policies'

if (-not (Get-MgContext)) { throw 'Run Connect-MgGraph first (see .EXAMPLE).' }

# Guard: the emergency accounts must exist, or the exclusion is meaningless.
foreach ($id in $EmergencyAccountIds) {
  $u = Invoke-MgGraphRequest -Method GET -Uri "https://graph.microsoft.com/v1.0/users/$id`?`$select=id,displayName,accountEnabled"
  Write-Host ("Emergency account found: {0} (enabled={1})" -f $u.displayName, $u.accountEnabled)
}

$existing = @{}
$page = Invoke-MgGraphRequest -Method GET -Uri "$base`?`$select=id,displayName,state"
foreach ($p in $page.value) { $existing[$p.displayName] = $p }

foreach ($file in Get-ChildItem -Path $PolicyFolder -Filter '*.json' | Sort-Object Name) {
  $body = Get-Content $file.FullName -Raw | ConvertFrom-Json -AsHashtable
  $name = $body.displayName
  if ($SkipRiskPolicy -and $body.conditions.ContainsKey('signInRiskLevels')) { Write-Host "SKIP  $name (no P2)"; continue }

  $body.conditions.users.excludeUsers = @($EmergencyAccountIds)

  if ($existing.ContainsKey($name)) {
    $id = $existing[$name].id
    if (-not $ForceReportOnly) { $body.Remove('state') }   # keep the state you chose in the portal
    $action = "PATCH $name (keeps state '$($existing[$name].state)')"
    if ($ForceReportOnly) { $action = "PATCH $name (state -> report-only)" }
    if ($Plan) { Write-Host "PLAN  $action"; continue }
    Invoke-MgGraphRequest -Method PATCH -Uri "$base/$id" -Body ($body | ConvertTo-Json -Depth 10) -ContentType 'application/json' | Out-Null
    Write-Host "DONE  $action"
  }
  else {
    $body.state = 'enabledForReportingButNotEnforced'
    if ($Plan) { Write-Host "PLAN  CREATE $name (report-only)"; continue }
    $new = Invoke-MgGraphRequest -Method POST -Uri $base -Body ($body | ConvertTo-Json -Depth 10) -ContentType 'application/json'
    Write-Host "DONE  CREATE $name -> $($new.id) (report-only)"
  }
}

# Evidence: name, state, excluded users per lab policy.
(Invoke-MgGraphRequest -Method GET -Uri "$base`?`$select=displayName,state,conditions").value |
  Where-Object { $_.displayName -like 'CA-*' } |
  ForEach-Object { [pscustomobject]@{ Policy = $_.displayName; State = $_.state; ExcludedUsers = ($_.conditions.users.excludeUsers -join ',') } } |
  Format-Table -AutoSize
