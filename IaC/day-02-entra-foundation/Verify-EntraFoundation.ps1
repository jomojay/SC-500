<#
.SYNOPSIS
  Day 2 Entra identity foundation: read-only state check (default) or create-missing (-Apply).

.DESCRIPTION
  Run in Azure Cloud Shell (type `pwsh`) or any PowerShell 7 with Microsoft.Graph installed.
  Default mode changes nothing. -Apply only CREATES what is missing:
    - the four assigned security groups and their expected members;
    - the custom authentication strength "NCES Admin Phishing-Resistant".
  It never deletes, never edits users, never edits the authentication-methods policy, and
  never issues a Temporary Access Pass (do that in the portal so the pass is seen once).

.EXAMPLE
  ./Verify-EntraFoundation.ps1 -TenantDomain contoso.onmicrosoft.com -BreakGlassUpns bg1@contoso.onmicrosoft.com,bg2@contoso.onmicrosoft.com
.EXAMPLE
  ./Verify-EntraFoundation.ps1 -TenantDomain contoso.onmicrosoft.com -Apply
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)] [string] $TenantDomain,
  [string[]] $BreakGlassUpns = @(),
  [switch] $Apply
)
$ErrorActionPreference = 'Stop'

$expected = [ordered]@{
  'GRP-Pathfinder-Users'      = @('alex.counsellor')
  'GRP-Pathfinder-Developers' = @('dev.pathfinder')
  'GRP-Platform-Ops'          = @('platform.operator')
  'GRP-Cloud-SecOps'          = @('security.operator')
}
$strengthName = 'NCES Admin Phishing-Resistant'
$phishingResistant = @('fido2', 'windowsHelloForBusiness', 'x509CertificateMultiFactor')

$scopes = @('User.Read.All','Group.Read.All','Policy.Read.All','UserAuthenticationMethod.Read.All',
            'AuditLog.Read.All','Organization.Read.All','RoleManagement.Read.Directory')
if ($Apply) { $scopes += @('Group.ReadWrite.All','Policy.ReadWrite.ConditionalAccess') }
Connect-MgGraph -Scopes $scopes -NoWelcome -UseDeviceCode | Out-Null

function Pass($m) { Write-Host "  PASS  $m" -ForegroundColor Green }
function Warn($m) { Write-Host "  WARN  $m" -ForegroundColor Yellow }
function Fail($m) { Write-Host "  FAIL  $m" -ForegroundColor Red }
function G($uri)  { Invoke-MgGraphRequest -Method GET -Uri $uri -OutputType PSObject }

Write-Host "== 1. Licences (PIM and authentication strengths in CA need Entra ID P1/P2)"
$skus = (G 'https://graph.microsoft.com/v1.0/subscribedSkus').value
$skus | ForEach-Object { "  {0,-28} enabled={1} status={2}" -f $_.skuPartNumber, $_.prepaidUnits.enabled, $_.capabilityStatus }
$p2 = $skus | Where-Object { $_.capabilityStatus -eq 'Enabled' -and ($_.servicePlans.servicePlanName -contains 'AAD_PREMIUM_P2') }
if ($p2) { Pass "Entra ID P2 present via $($p2.skuPartNumber -join ', ')" } else { Fail 'No enabled Entra ID P2: Day 3 PIM eligible assignments may have been removed when a trial ended' }

Write-Host "== 2. Synthetic users"
$userIds = @{}
foreach ($alias in ($expected.Values | ForEach-Object { $_ } | Select-Object -Unique)) {
  $upn = "$alias@$TenantDomain"
  try { $u = G "https://graph.microsoft.com/v1.0/users/$upn`?`$select=id,accountEnabled,userType"; $userIds[$alias] = $u.id
        if ($u.accountEnabled) { Pass "$alias enabled ($($u.userType))" } else { Warn "$alias disabled" } }
  catch { Fail "$alias missing: create it in Entra ID > Users > New user (guide 2.1)" }
}

Write-Host "== 3. Access groups (assigned, security, not role-assignable)"
foreach ($name in $expected.Keys) {
  $g = (G "https://graph.microsoft.com/v1.0/groups?`$filter=displayName eq '$name'&`$select=id,securityEnabled,groupTypes,isAssignableToRole,uniqueName").value
  if (-not $g) {
    if ($Apply) {
      $g = Invoke-MgGraphRequest -Method POST -Uri 'https://graph.microsoft.com/v1.0/groups' -OutputType PSObject -Body (@{
        displayName = $name; mailNickname = $name; mailEnabled = $false; securityEnabled = $true; uniqueName = $name } | ConvertTo-Json)
      Pass "$name created"
    } else { Fail "$name missing (re-run with -Apply, or guide 2.2)"; continue }
  }
  if (@($g).Count -gt 1) { Fail "$name exists $(@($g).Count) times (duplicate from a Bicep deploy without uniqueName back-fill?)"; $g = @($g)[0] }
  $issues = @()
  if (-not $g.securityEnabled) { $issues += 'not security-enabled' }
  if ($g.groupTypes -contains 'DynamicMembership') { $issues += 'dynamic membership' }
  if ($g.isAssignableToRole) { $issues += 'role-assignable (privileged groups belong in Day 3 design)' }
  if ($issues) { Warn "$name : $($issues -join '; ')" } else { Pass "$name assigned security group (uniqueName=$($g.uniqueName))" }
  $members = (G "https://graph.microsoft.com/v1.0/groups/$($g.id)/members?`$select=id,userPrincipalName").value
  foreach ($alias in $expected[$name]) {
    if (-not $userIds[$alias]) { continue }
    if ($members.id -contains $userIds[$alias]) { Pass "  member $alias" }
    elseif ($Apply) {
      Invoke-MgGraphRequest -Method POST -Uri "https://graph.microsoft.com/v1.0/groups/$($g.id)/members/`$ref" -Body (@{ '@odata.id' = "https://graph.microsoft.com/v1.0/directoryObjects/$($userIds[$alias])" } | ConvertTo-Json)
      Pass "  member $alias added"
    } else { Fail "  $alias is not a member" }
  }
}

Write-Host "== 4. Authentication methods policy"
foreach ($m in 'fido2','microsoftAuthenticator','temporaryAccessPass','sms','voice','email') {
  $c = G "https://graph.microsoft.com/v1.0/policies/authenticationMethodsPolicy/authenticationMethodConfigurations/$m"
  $targets = ($c.includeTargets | ForEach-Object { if ($_.id -eq 'all_users') { 'All users' } else { $_.id } }) -join ', '
  $line = "{0,-24} state={1,-8} include={2}" -f $m, $c.state, $targets
  if ($m -in 'fido2','microsoftAuthenticator','temporaryAccessPass') { if ($c.state -eq 'enabled') { Pass $line } else { Fail $line } }
  elseif ($m -in 'sms','voice') { if ($c.state -eq 'disabled') { Pass $line } else { Warn "$line (phishable; keep out of admin strength)" } }
  else { Write-Host "  INFO  $line" }
}
$tap = G 'https://graph.microsoft.com/v1.0/policies/authenticationMethodsPolicy/authenticationMethodConfigurations/temporaryAccessPass'
"  TAP: default={0}m min={1}m max={2}m oneTime={3} length={4}" -f $tap.defaultLifetimeInMinutes, $tap.minimumLifetimeInMinutes, $tap.maximumLifetimeInMinutes, $tap.isUsableOnce, $tap.defaultLength
if ($tap.maximumLifetimeInMinutes -gt 480) { Warn 'TAP maximum lifetime above 8 h; keep onboarding passes short' }

Write-Host "== 5. security.operator registered methods"
if ($userIds['security.operator']) {
  $methods = (G "https://graph.microsoft.com/v1.0/users/$($userIds['security.operator'])/authentication/methods").value
  $types = $methods.'@odata.type' | ForEach-Object { $_ -replace '#microsoft.graph.','' -replace 'AuthenticationMethod','' }
  "  methods: $($types -join ', ')"
  if ($types -contains 'microsoftAuthenticator' -or $types -contains 'fido2' -or $types -contains 'passkey') { Pass 'strong method registered' } else { Fail 'no Authenticator/passkey registered' }
  $activeTap = (G "https://graph.microsoft.com/v1.0/users/$($userIds['security.operator'])/authentication/temporaryAccessPassMethods").value | Where-Object { $_.isUsable }
  if ($activeTap) { Warn 'a usable TAP still exists for security.operator; delete it after onboarding' } else { Pass 'no usable TAP left' }
}

Write-Host "== 6. Authentication strengths"
$strengths = (G 'https://graph.microsoft.com/v1.0/policies/authenticationStrengthPolicies').value
$strengths | ForEach-Object { "  {0,-34} type={1,-8} combos={2}" -f $_.displayName, $_.policyType, ($_.allowedCombinations -join ',') }
$custom = $strengths | Where-Object displayName -eq $strengthName
if (-not $custom -and $Apply) {
  $custom = Invoke-MgGraphRequest -Method POST -Uri 'https://graph.microsoft.com/v1.0/policies/authenticationStrengthPolicies' -OutputType PSObject -Body (@{
    displayName = $strengthName; description = 'Admins: phishing-resistant methods only (Day 2).'; allowedCombinations = $phishingResistant } | ConvertTo-Json)
  Pass "$strengthName created"
}
if ($custom) {
  if (($custom.allowedCombinations -join ',') -match 'sms|voice|password') { Fail "$strengthName allows a phishable method" } else { Pass "$strengthName has no SMS/voice/password combination" }
} else { Warn "$strengthName not found (built-in 'Phishing-resistant MFA' is the fallback; -Apply creates it)" }

Write-Host "== 7. Emergency-access accounts"
foreach ($bg in $BreakGlassUpns) {
  try {
    $u = G "https://graph.microsoft.com/v1.0/users/$bg`?`$select=id,accountEnabled,onPremisesSyncEnabled"
    $roles = (G "https://graph.microsoft.com/v1.0/roleManagement/directory/roleAssignments?`$filter=principalId eq '$($u.id)'&`$expand=roleDefinition").value.roleDefinition.displayName
    $grp = (G "https://graph.microsoft.com/v1.0/users/$($u.id)/memberOf?`$select=displayName,groupTypes").value
    $dyn = $grp | Where-Object { $_.groupTypes -contains 'DynamicMembership' }
    "  $bg objectId=$($u.id) enabled=$($u.accountEnabled) roles=$($roles -join ',')"
    if ($u.onPremisesSyncEnabled) { Fail "  $bg is synced from on-premises; must be cloud-only" } else { Pass '  cloud-only' }
    if ($roles -contains 'Global Administrator') { Pass '  permanent Global Administrator' } else { Warn '  no permanent Global Administrator (break-glass must not depend on PIM)' }
    if ($dyn) { Fail "  member of dynamic group(s): $($dyn.displayName -join ', ')" } else { Pass '  no dynamic group membership' }
  } catch { Fail "$bg not found" }
}
if (-not $BreakGlassUpns) { Warn 'pass -BreakGlassUpns to check the emergency accounts' }

Write-Host "== 8. Recent authentication-method audit events (7 days)"
$since = (Get-Date).ToUniversalTime().AddDays(-7).ToString('yyyy-MM-ddTHH:mm:ssZ')
$aud = (G "https://graph.microsoft.com/v1.0/auditLogs/directoryAudits?`$filter=loggedByService eq 'Authentication Methods' and activityDateTime ge $since&`$top=15").value
if ($aud) { $aud | ForEach-Object { "  {0:u} {1,-45} {2}" -f [datetime]$_.activityDateTime, $_.activityDisplayName, $_.result } } else { Write-Host '  INFO  none in 7 days' }
