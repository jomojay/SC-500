# Day 2 Guided Lab: Microsoft Entra identity foundation

> Companion to [`labs/day-02-entra-foundation.md`](../day-02-entra-foundation.md). Every objective in that lab is covered here as portal steps, verification commands, an IaC replay and production notes.
> **You completed Day 2 on 2026-08-19** ([evidence log](../completed/day-2.md)). The four synthetic users, `James McGill (Global Admin)`, the two emergency-access accounts and the four `GRP-*` groups already exist. Use this guide as a reference or to redo a step. Nothing here deletes a user, group or policy. Every redo step says "if missing".
> Checked against Microsoft Learn on **2026-12-05**. The Entra admin center moves blades often. If a label differs, use the search box at the top of [entra.microsoft.com](https://entra.microsoft.com).

| | |
|---|---|
| **Time** | 40 minutes as a state check (90 minutes as a full redo) |
| **Where** | [Microsoft Entra admin center](https://entra.microsoft.com), signed in as your tenant-native admin (not the consumer account that owns the Azure trial) |
| **Estimated cost** | **US$0 of Azure credit.** Entra features use licenses, not credit. PIM (Day 3) and Conditional Access (Day 4) need **Entra ID P2 / P1**. |
| **Biggest risk** | Two things. First, a **trial license that has expired**. If your P2 came from a 30-day trial started on 2026-08-19, it ended in September, and Day 3's eligible assignments may be gone. Part 0.3 checks this. Second, **emergency accounts that share a password** with other lab accounts (your log's finding 5). |

---

## Contents

0. [Prep and license check (10 min)](#part-0-prep-and-license-check-10-min)
1. [Synthetic identities and the admin split (10 min)](#part-1-synthetic-identities-and-the-admin-split-10-min)
2. [Access groups (5 min)](#part-2-access-groups-5-min)
3. [Authentication methods policy (10 min)](#part-3-authentication-methods-policy-10-min)
4. [Temporary Access Pass bootstrap and expiry (15 min)](#part-4-temporary-access-pass-bootstrap-and-expiry-15-min)
5. [Phishing-resistant authentication strength (5 min)](#part-5-phishing-resistant-authentication-strength-5-min)
6. [Logs and the emergency-account alert design (10 min)](#part-6-logs-and-the-emergency-account-alert-design-10-min)
7. [IaC replay (Graph Bicep + PowerShell)](#part-7-iac-replay)
8. [Failure test matrix](#part-8-failure-test-matrix)
9. [Production notes](#part-9-production-notes)
10. [Troubleshooting](#troubleshooting), [evidence checklist](#evidence-checklist) and [sources](#sources)

---

## Objective map

| Lab objective (from `day-02-entra-foundation.md`) | Your August status | Where it is done here | Evidence |
|---|---|---|---|
| 1. Record license; start P2 trial if offered; note expiry | Done | Part 0.3 | SKU table + expiry date |
| 2. Users: alex, dev, platform, security, 2 emergency accounts | Done (+ tenant-native admin) | Part 1 | User list |
| 3. Groups: four `GRP-*` | Done | Part 2 | Group + members |
| 4. Role groups separate from app groups; no dynamic emergency group | Done | Part 2.3 | Script section 3 and 7 |
| 5. Authenticator, TAP, passkeys for a **pilot group** | Done with variance (All users) | Part 3 | Method table + decision |
| 6. TAP for `security.operator`, register, prove expiry | Done | Part 4 | Registered method + failed reuse |
| 7. Phishing-resistant-only authentication strength | Done | Part 5 | Strength without SMS |
| 8. Registration/audit review + emergency alert decision | Done (alert deferred) | Part 6 | Audit rows + KQL ready for Day 28 |
| Failure tests (ordinary user, expired TAP, SMS) | Done | Part 8 | Test table |

---

## Budget and cost estimate

| Item | Price | Lab usage | Estimate |
|---|---|---|---:|
| Users, groups, authentication methods, TAP, authentication strengths | included in Entra ID Free | all | US$0 |
| Entra ID P2 (needed for PIM on Day 3, risk-based CA) | license (trial or E5), not Azure credit | tenant | US$0 credit |
| Sign-in log export to Log Analytics (optional, Part 6.3, after Day 13) | ingestion inside the 5 GB/month free grant; workspace cap 0.2 GB/day | a few MB | US$0 |
| **Total** | | | **US$0** |

---

## Identity model you control

```mermaid
flowchart LR
  subgraph Admin["Admin plane (Day 3 grants roles)"]
    JM["James McGill (Global Admin)<br/>tenant-native, cloud-only"]
    BG1["Emergency account 1<br/>permanent GA, excluded from CA"]
    BG2["Emergency account 2<br/>different credential, stored offline"]
  end
  subgraph App["Access groups (assigned, not role-assignable)"]
    U[GRP-Pathfinder-Users] --- alex[alex.counsellor]
    D[GRP-Pathfinder-Developers] --- dev[dev.pathfinder]
    P[GRP-Platform-Ops] --- plat[platform.operator]
    S[GRP-Cloud-SecOps] --- sec[security.operator]
  end
  AMP["Auth methods policy<br/>Passkey FIDO2, Authenticator, TAP"] --> sec
  TAP["TAP: 1 h, one-time"] -->|bootstrap| sec
  STR["Strength: NCES Admin Phishing-Resistant<br/>(no SMS/voice/password)"] -.->|Day 4 CA| JM
  BG1 & BG2 -->|any sign-in| ALERT["Sev 0 alert (Day 28/29)"]
```

---

## Part 0: Prep and license check (10 min)

### 0.1 Sign in correctly
Your log's finding 2 still applies. The consumer account that owns the Azure trial cannot use every Microsoft 365/Entra admin surface. Sign in to [entra.microsoft.com](https://entra.microsoft.com) as **James McGill (Global Admin)**, then top-right **Settings** and check that the directory is your SC-500 lab tenant.

### 0.2 Get the scripts into Cloud Shell
```bash
cat > ~/d02.env <<'EOF'
export TENANT_DOMAIN=CHANGE_ME.onmicrosoft.com
export BG1=CHANGE_ME          # emergency account 1 UPN
export BG2=CHANGE_ME          # emergency account 2 UPN
EOF
nano ~/d02.env && source ~/d02.env
cd ~ && (git clone https://github.com/jomojay/SC-500.git 2>/dev/null || (cd SC-500 && git pull))
```

Run the read-only state check. It is PowerShell because the Graph policy APIs need scopes (`Policy.Read.All`, `UserAuthenticationMethod.Read.All`) that the Azure CLI's built-in token does not request:
```bash
pwsh -c "~/SC-500/IaC/day-02-entra-foundation/Verify-EntraFoundation.ps1 -TenantDomain $TENANT_DOMAIN -BreakGlassUpns $BG1,$BG2" | tee ~/d02-verify.txt
```
It prints a device code. Open the URL, sign in as the Global Admin, and consent to the read scopes. Nothing is changed.

### 0.3 License check (do this before Day 3 and Day 4)
Portal: **Entra ID > Overview > Overview tab**. Read **License** (Free, P1 or P2). Then **Billing > Licenses > All products** and record each product, its count, and its **expiration**.

| What you see | Meaning for the next labs |
|---|---|
| Microsoft 365 E5 / EMS E5 / Entra ID P2 (paid or demo), **active** | PIM and CA work. Note the renewal date. |
| `Entra ID P2 trial` **expired** or missing | PIM eligible assignments may have been **removed**, and time-bound active ones may have become permanent. Redo Day 3 Part 0 before relying on them. |
| P1 only | CA works (Day 4); PIM does not. |

Script section 1 prints the same facts (`AAD_PREMIUM_P2` service plan present or not).

---

## Part 1: Synthetic identities and the admin split (10 min)

### 1.1 Check the users exist
Portal: **Entra ID > Users > All users**. Search each name.

| Display name | UPN alias | Job | Notes |
|---|---|---|---|
| Alex Counsellor | `alex.counsellor` | Business user | Never admin |
| Dev Pathfinder | `dev.pathfinder` | Developer | Azure access on Day 3 |
| Platform Operator | `platform.operator` | Platform ops | PIM-eligible on Day 3 |
| Security Operator | `security.operator` | SecOps | PIM approver on Day 3; TAP test user |
| James McGill (Global Admin) | your choice | Tenant-native admin | Cloud-only |
| Emergency account 1 / 2 | non-guessable names | Break-glass | Cloud-only, `*.onmicrosoft.com` domain |

**Redo, only if one is missing:** **+ New user > Create new user**. Set the User principal name (alias plus your `onmicrosoft.com` domain) and Display name, tick **Auto-generate password**, and leave **Account enabled** ticked. On **Properties**, set **Usage location** = Canada (needed later for license assignment). Do not assign roles here. Roles come on Day 3.

### 1.2 Emergency-access accounts (break-glass)
Open each emergency account and check:

1. **Identities**: issuer is your `onmicrosoft.com` domain, not federated or synced. This makes it cloud-only.
2. **Assigned roles**: **Global Administrator**, **permanent active**, not PIM-eligible. Break-glass must work even if PIM, MFA or federation is broken.
3. **Authentication methods**: at least one **passkey (FIDO2 security key)**, stored in a separate physical location from the other account's key. A long random password (64+ characters) stored offline, for example in a sealed envelope in a safe.
4. **Unique credentials (finding 5 in your log).** If either account shares a password with any other lab account, reset it now: **Reset password**, then generate 64+ random characters (`openssl rand -base64 48`), and store it offline. Do not keep it in Cloud Shell history (`history -c`).

> Since the mandatory-MFA rollout that began in October 2024, Microsoft enforces MFA for admin portal sign-ins (Azure portal, Entra, Intune). Emergency accounts therefore need an MFA method, ideally a FIDO2 key. A password alone no longer signs in to the portals.

---

## Part 2: Access groups (5 min)

### 2.1 Check the groups
Portal: **Entra ID > Groups > All groups**, search `GRP-`.

| Group | Type | Membership | Member | Day 3 use |
|---|---|---|---|---|
| `GRP-Pathfinder-Users` | Security | Assigned | alex.counsellor | App access (Day 4 Enterprise app) |
| `GRP-Pathfinder-Developers` | Security | Assigned | dev.pathfinder | Reader on data RG, eligible Contributor on app RG |
| `GRP-Platform-Ops` | Security | Assigned | platform.operator | Eligible Contributor on core/app/vm/aks RGs |
| `GRP-Cloud-SecOps` | Security | Assigned | security.operator | Eligible Security Reader; network diagnostics custom role |

**Redo, only if missing:** **+ New group**: Group type **Security**, name as above, **Microsoft Entra roles can be assigned to the group = No**, Membership type **Assigned**, then **Members > No members selected**, add the user, and **Create**.

### 2.2 Why "Entra roles can be assigned = No"
A role-assignable group (`isAssignableToRole`) can receive directory roles. Only Privileged Role Administrators can then change its membership, and the setting can only be chosen when the group is created. These four groups are **access groups**. If you later need groups that carry Entra roles, create separate `PRG-*` (privileged role group) groups, so that a help-desk "add user to app group" action can never grant an admin role.

### 2.3 No dynamic membership for break-glass
Dynamic rules evaluate attributes such as department or job title. Anyone who can edit those attributes (User Administrator, HR sync) could then pull an account into or out of the group. Emergency accounts must belong only to explicitly assigned groups, if any. Script section 7 flags any dynamic group membership.

---

## Part 3: Authentication methods policy (10 min)

Portal: **Entra ID > Authentication methods > Policies**.

### 3.1 Record the current state

| Method | Expected (your August state) | Lab spec | Action |
|---|---|---|---|
| Passkey (FIDO2) | Enabled, All users | Pilot group | Keep, documented variance |
| Microsoft Authenticator | Enabled, All users | Pilot group | Keep |
| Temporary Access Pass | Enabled, All users | Pilot group | Keep, but check 3.2 |
| SMS | Disabled | | Keep disabled |
| Voice call | Disabled | | Keep disabled |
| Email OTP | Enabled | | OK for guests/SSPR only; never admin MFA |
| Software OATH | Enabled | | Phishable; not in admin strength |

Script section 4 prints the same table from Graph.

### 3.2 Passkey settings (new since August)
Open **Passkey (FIDO2)**. Since early 2026, Microsoft has been moving tenants to **passkey profiles**: group-scoped profiles with up to three per tenant. If your tenant shows a **Default passkey profile**, record:

- **Passkey types**: device-bound only (security keys, Authenticator) or also **synced** (iCloud Keychain, Google Password Manager);
- **Enforce attestation**: Yes or No.

For the admin pilot, the best practice is a second profile, **Admins: device-bound, attestation Yes**, targeted at a group of admins. It is optional for this lab, and it is a one-way opt-in, so read Production note 2 before you opt in.

### 3.3 The pilot-group variance, done right in production
If you were building this from scratch, you would set each method's **Enable and Target > Include** to a pilot group, for example `GRP-Cloud-SecOps`, then widen it to All users after support has handled the first registrations. Your tenant already allowed All users, and changing a working tenant only to recreate a starting state adds risk without teaching anything new. Keep the August decision recorded as a variance.

### 3.4 Legacy policy migration
**Authentication methods > Policies > Manage migration** should read **Migration Complete**. The legacy per-user MFA and SSPR method settings stopped being honored after September 2025. If it does not read Migration Complete, check that every method enabled in the legacy pages is also enabled here, and then select **Migration Complete**.

---

## Part 4: Temporary Access Pass bootstrap and expiry (15 min)

### 4.1 Policy settings
**Authentication methods > Policies > Temporary Access Pass > Configure**.

| Setting | Default | Recommended for this lab |
|---|---|---|
| Minimum lifetime | 1 hour | 1 hour |
| Maximum lifetime | 8 hours | **8 hours** (allowed range 10 min to 30 days) |
| Default lifetime | 1 hour | 1 hour |
| One-time use | No | **Yes** for onboarding. Note: it applies to every TAP in the tenant. |
| Length | 8 | 8 to 12 |

### 4.2 Issue a TAP (redo only; you did this in August)
1. **Entra ID > Users > security.operator > Authentication methods > + Add authentication method > Temporary Access Pass**.
2. Activation **now**, duration **1 hour**, **One-time use = Yes**, then **Add**.
3. Copy the pass and give it to the "user" (here, yourself in an InPrivate window). It is shown only once.

### 4.3 Register a strong method with it
1. In an **InPrivate** window, go to [https://aka.ms/mysecurityinfo](https://aka.ms/mysecurityinfo) and sign in as `security.operator`. Enter the TAP instead of a password.
2. **+ Add sign-in method > Microsoft Authenticator** (or **Passkey**), then follow the QR flow.
3. Sign out.

### 4.4 Prove the TAP is spent or expired
- Sign in again with the same TAP. Expected: **"Your Temporary Access Pass has been used"** (one-time) or **"expired"**.
- In the admin view, refresh the **Authentication methods** list: the TAP shows as **Expired** or disappears. Delete it if it is still listed (**...** > **Delete**).

Script section 5 confirms that a strong method is registered and that no usable TAP is left.

> A TAP expiring does **not** end sessions it already created. Those last until the session or token expires, which Conditional Access sign-in frequency (Day 4) controls.

---

## Part 5: Phishing-resistant authentication strength (5 min)

Portal: **Entra ID > Conditional Access > Authentication strengths** (also reachable from **Authentication methods > Authentication strengths**).

1. Open the built-in **Phishing-resistant MFA** and review the methods. Expected: **Windows Hello for Business / Platform Credential**, **Passkeys (FIDO2)** and **Certificate-based authentication (multifactor)**. No SMS, voice, OATH or push.
2. **Redo, only if your custom strength is missing:** **+ New authentication strength**, Name `NCES Admin Phishing-Resistant`, tick only **Passkeys (FIDO2)**, **Windows Hello for Business / Platform Credential** and **Certificate-based Authentication (Multifactor)**. Optionally, under **Passkeys (FIDO2) > Advanced options**, restrict to your security key's **AAGUID**. Then **Next > Create**. (`Verify-EntraFoundation.ps1 -Apply` creates the same strength.)
3. Check that **SMS** is not in the list. That is failure test 3.

Nothing enforces a strength until a Conditional Access policy uses it on Day 4 ("Require authentication strength" on admin roles).

---

## Part 6: Logs and the emergency-account alert design (10 min)

### 6.1 Registration vs audit vs policy
| Question | Where |
|---|---|
| Which methods *may* users register? | **Authentication methods > Policies** |
| Which methods *has* a user registered? | **Authentication methods > User registration details** (and the user's **Authentication methods** blade) |
| *Who* changed a method and *when*? | **Entra ID > Monitoring & health > Audit logs**, filter **Service = Authentication Methods** |
| Who signed in, with what method? | **Sign-in logs** > a sign-in > **Authentication Details** |

In **Audit logs**, filter Service = **Authentication Methods** and Date = last 7 days (or since your TAP test). Expected activities include **Admin registered security info** (TAP created) and **User registered security info** (Authenticator). Open one and record Initiated by, Target, Result and Correlation ID. Script section 8 lists the same events.

### 6.2 Emergency-account detection, ready for Days 28 and 29
Record each emergency account's **Object ID** (user **Overview**). Detection must use object IDs, because display names and UPNs can be renamed.

KQL to paste into the analytics rule on Day 28/29 (Sentinel on `law-sc500-sec-cc`):

```kusto
// Sev 0: ANY sign-in attempt by an emergency-access account (success or failure)
let BreakGlass = dynamic(["<object-id-1>", "<object-id-2>"]);
union isfuzzy=true SigninLogs, AADNonInteractiveUserSignInLogs
| where UserId in (BreakGlass)
| project TimeGenerated, UserPrincipalName, UserId, ResultType, ResultDescription,
          IPAddress, Location = tostring(LocationDetails.countryOrRegion), AppDisplayName, ConditionalAccessStatus
```
Rule settings: run every 5 minutes, look back 10 minutes, alert on 1 or more results, severity **High** (the lab's "Sev 0"), and incident created. Day 29's playbook can comment the incident.

### 6.3 Optional, after Day 13 creates the workspace: stream sign-ins now
**Entra ID > Monitoring & health > Diagnostic settings > + Add diagnostic setting**: Name `diag-entra-to-sec`, tick **SignInLogs**, **NonInteractiveUserSignInLogs** and **AuditLogs**, destination **Send to Log Analytics workspace** = `law-sc500-sec-cc`, then **Save**. This needs Entra ID P1/P2. A tenant this small produces a few MB per day, well inside the workspace's 0.2 GB daily cap. If you prefer to keep Day 28 as the start point, skip this step.

---

## Part 7: IaC replay

Folder: [`IaC/day-02-entra-foundation`](../../IaC/day-02-entra-foundation)

```
Verify-EntraFoundation.ps1   read-only state check (default); -Apply creates missing groups, members and the custom strength. Never deletes.
main.bicep                   Microsoft Graph Bicep (GA): the four access groups + append-only membership
bicepconfig.json             pins the Graph extension (microsoftgraph/v1.0:1.0.0)
main.bicepparam              tenant domain only
```

**What can be code and what cannot (December 2026):**

| Object | As code | Tool |
|---|---|---|
| Security groups, membership, app registrations | Yes | Graph Bicep (`Microsoft.Graph/groups@v1.0`) |
| Users | Reference only (`existing`) | Portal or Graph PowerShell (`New-MgUser`) |
| Authentication-methods policy, TAP, authentication strengths | No Bicep type | Graph API / PowerShell (script above) |
| Conditional Access (Day 4) | No Bicep type | Graph API, Microsoft365DSC, or Terraform `azuread` |

### 7.1 Safe path: verify, then create only what is missing (free)
```bash
source ~/d02.env
pwsh -c "~/SC-500/IaC/day-02-entra-foundation/Verify-EntraFoundation.ps1 -TenantDomain $TENANT_DOMAIN -BreakGlassUpns $BG1,$BG2"
# only if something is missing:
pwsh -c "~/SC-500/IaC/day-02-entra-foundation/Verify-EntraFoundation.ps1 -TenantDomain $TENANT_DOMAIN -Apply"
```

### 7.2 Graph Bicep path (understand the trap first)
Graph Bicep finds a group by its **`uniqueName`** (client-provided key). Groups made in the portal have none, so deploying `main.bicep` as it is would create **four duplicate groups**. To bring your existing groups under Bicep, back-fill `uniqueName` once. It is **immutable** after that:

```bash
for g in GRP-Pathfinder-Users GRP-Pathfinder-Developers GRP-Platform-Ops GRP-Cloud-SecOps; do
  id=$(az ad group show -g "$g" --query id -o tsv)
  cur=$(az rest --method get --url "https://graph.microsoft.com/v1.0/groups/$id?\$select=uniqueName" --query uniqueName -o tsv)
  [ -z "$cur" ] && az rest --method patch --url "https://graph.microsoft.com/v1.0/groups/$id" \
     --headers "Content-Type=application/json" --body "{\"uniqueName\":\"$g\"}" && echo "backfilled $g" || echo "$g already has uniqueName=$cur"
done
```

Then deploy. The deployment record goes into an existing RG, and no Azure resource is created:
```bash
cd ~/SC-500/IaC/day-02-entra-foundation
nano main.bicepparam                       # tenantDomain
az bicep build --file main.bicep           # pulls the Graph extension from MCR
az deployment group create -g rg-sc500-core-cc -n d02-graph -f main.bicep -p main.bicepparam
az deployment group show -g rg-sc500-core-cc -n d02-graph --query properties.outputs.groupObjectIds.value -o table
```
Expected: the same four object IDs as in the portal (no new groups), and no membership removed (`relationshipSemantics: 'append'`). Re-run the verify script. Section 3 must not report "exists 2 times".

### 7.3 Teardown
None. These identities are kept through Day 30. If a Bicep test **did** create duplicates, delete only the **new** object IDs printed by the deployment, after checking each one in the portal has no members or assignments: `az ad group delete -g <new-object-id>`. Deleted groups stay restorable for 30 days under **Groups > Deleted groups**.

---

## Part 8: Failure test matrix

| # | Test | How | Expected | Actual |
|---|---|---|---|---|
| 1 | Ordinary user cannot administer | InPrivate as `alex.counsellor`: open [entra.microsoft.com](https://entra.microsoft.com) > **Users > New user** (or **Roles & admins > Global Administrator > Add assignments**) | Option missing or "You do not have access" | |
| 2 | Expired/used TAP cannot be reused | Part 4.4 | Sign-in fails | |
| 3 | SMS is not phishing-resistant | Part 5.3 | SMS absent from both strengths | |
| 4 | Access groups cannot carry Entra roles | **Roles & admins > any role > Add assignments**, search `GRP-` | Groups not offered | |
| 5 | Emergency accounts cloud-only, not dynamic | Script section 7 | PASS | |
| 6 | Emergency credentials unique | Part 1.2 step 4 | Reset recorded | |
| 7 | License still valid for Day 3/4 | Part 0.3 | P2 active | |
| 8 | Graph Bicep is idempotent | 7.2 run twice | Same object IDs, no duplicates | |

---

## Part 9: Production notes

1. **Two-plus emergency accounts, monitored, tested.** Use permanent Global Administrator, cloud-only, FIDO2 keys stored apart, excluded from every CA policy except one that requires phishing-resistant MFA for them only, and a Sev 0 alert on any sign-in (6.2). Test them quarterly with a recorded, announced sign-in that should fire the alert. An untested break-glass account is a liability.
2. **Passkeys policy is a one-way door in places.** Opting into passkey profiles cannot be undone, and attestation only applies at registration. Decide before rollout: admins get device-bound keys with attestation (optionally an AAGUID allow-list); everyone else may use synced passkeys. Synced passkeys are phishing-resistant but cannot be attested.
3. **Retire phishable methods for admins first.** Order: (a) a CA policy requiring the phishing-resistant strength for directory roles, (b) a CA "register security info" policy that requires a TAP or a trusted location, (c) turn off SMS/voice tenant-wide once usage reports show nobody depends on them.
4. **TAP is a powerful credential.** Whoever can issue a TAP (Authentication Administrator and above) can take over an account. Keep TAP lifetimes short and one-time, alert on "Admin registered security info" for privileged users, and consider identity-verified TAP issuance (Lifecycle Workflows + Verified ID, preview).
5. **Separate admin identities.** Use cloud-only `adm-*` accounts with no mailbox and no license for productivity apps, used only on a privileged access workstation. This is what "James McGill (Global Admin)" models.
6. **Groups as code, with guardrails.** Graph Bicep or Terraform `azuread` for groups and app registrations in the same pipeline as your Azure IaC, with `append` semantics unless the pipeline is truly the only source of truth. Back-fill `uniqueName` once during adoption.
7. **Workload identities are identities too.** At work, your pipeline service principals and managed identities need the same rigor: federated credentials (OIDC) instead of secrets, owners assigned, and sign-ins monitored (`AADServicePrincipalSignInLogs`). Day 4 continues with app registrations.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| `Connect-MgGraph` consent error | Admin consent needed for Graph PowerShell scopes | Sign in as Global Admin and tick **Consent on behalf of your organization**, or use `-Scopes` with only the read scopes |
| Script: 403 on `authenticationMethodConfigurations` | Missing `Policy.Read.All` | Disconnect (`Disconnect-MgGraph`) and reconnect so the new scope is requested |
| M365 admin center rejects your account | Consumer (MSA) account (your finding 2) | Use the tenant-native admin |
| TAP option missing on a user | TAP method disabled, or the user is not in the include target | Part 3/4.1 |
| TAP sign-in says "not allowed" | The user is in an excluded group, or a CA policy blocks registration | Check the method targets; check **Sign-in logs > Conditional Access** tab |
| Graph Bicep `build` fails to restore extension | No outbound access to `mcr.microsoft.com` | Run in Cloud Shell |
| Bicep deploy creates new groups | `uniqueName` not back-filled | 7.2 back-fill, then delete only the duplicates (7.3) |
| Audit log empty for TAP | Wrong filter or more than 30 days ago (Free/P1 retention) | Filter Service = Authentication Methods; P1/P2 keep 30 days |

---

## Evidence checklist

Update [`labs/completed/day-2.md`](../completed/day-2.md) and attach:

- [ ] License table with expiry dates (0.3)
- [ ] User list (aliases only) and group membership table
- [ ] Emergency accounts: cloud-only, permanent GA, FIDO2 registered, unique credential reset date (no secrets)
- [ ] Authentication methods policy table, passkey profile settings, migration status
- [ ] TAP policy settings, a registered Authenticator/passkey, and the failed TAP reuse
- [ ] Strength list showing no SMS
- [ ] Audit log rows for TAP creation and registration
- [ ] Emergency object IDs stored privately, and KQL saved for Day 28/29
- [ ] `Verify-EntraFoundation.ps1` output with no FAIL

Redact UPN domains, object IDs and tenant ID in anything public.

### Explain before moving on
- **Policy vs registration vs enforcement:** the methods policy says what *may* be used, registration is what a user *has*, and Conditional Access says what *must* be used.
- **Why emergency accounts are excluded from CA and still safe:** the exclusion prevents lockout, and the Sev 0 alert plus offline FIDO2 keys keep the exclusion from becoming a backdoor.
- **Why Authenticator push is MFA but not phishing-resistant:** an attacker-in-the-middle can relay the push. Passkeys are bound to the real site's origin, so a phishing site cannot use them.

---

## Sources

- [Authentication methods](https://learn.microsoft.com/entra/identity/authentication/concept-authentication-methods) · [Manage the authentication methods policy migration](https://learn.microsoft.com/entra/identity/authentication/how-to-authentication-methods-manage)
- [Temporary Access Pass](https://learn.microsoft.com/entra/identity/authentication/howto-authentication-temporary-access-pass)
- [Passkeys (FIDO2)](https://learn.microsoft.com/entra/identity/authentication/how-to-enable-passkey-fido2) · [Passkey profiles](https://learn.microsoft.com/entra/identity/authentication/how-to-authentication-passkey-profiles) · [Passkeys in Authenticator](https://learn.microsoft.com/entra/identity/authentication/how-to-enable-authenticator-passkey)
- [Authentication strengths](https://learn.microsoft.com/entra/identity/authentication/concept-authentication-strengths)
- [Emergency access accounts](https://learn.microsoft.com/entra/identity/role-based-access-control/security-emergency-access) · [Mandatory MFA for Azure and admin portals](https://learn.microsoft.com/entra/identity/authentication/concept-mandatory-multifactor-authentication)
- [Role-assignable groups](https://learn.microsoft.com/entra/identity/role-based-access-control/groups-concept)
- [Microsoft Graph Bicep: groups](https://learn.microsoft.com/graph/templates/reference/groups?view=graph-bicep-1.0) · [Uniquely named resources](https://learn.microsoft.com/graph/templates/concept-uniquely-named-resources) · [Reference existing resources](https://learn.microsoft.com/graph/templates/how-to-reference-existing-resources)
- [Entra diagnostic settings](https://learn.microsoft.com/entra/identity/monitoring-health/howto-configure-diagnostic-settings)
