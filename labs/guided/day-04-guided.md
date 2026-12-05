# Day 4 Guided Lab: Conditional Access, application identity, and consent

> Companion to [`labs/day-04-conditional-access-apps.md`](../day-04-conditional-access-apps.md). Every objective in that lab is covered here as click-by-click portal steps, verification steps, an Infrastructure as Code replay and a cleanup.
> Checked against Microsoft Learn on **2026-12-05**. Entra admin center labels move often. If a label differs, search the blade for the setting name used here.

| | |
|---|---|
| **Time** | 90–120 minutes |
| **Region** | Tenant-wide (Entra ID is not regional). Nothing is deployed to Azure. |
| **Estimated cost** | **US$0 of Azure credit.** Conditional Access needs Entra ID P1, risk-based policy needs P2 (included in a Microsoft 365 E5 demo tenant or the Entra ID P2 trial you started on Day 2). |
| **Biggest risk** | Locking yourself out by switching a Conditional Access policy **On** before the emergency accounts are excluded and before the target admin has a phishing-resistant method. Everything here starts in **Report-only**, and only one small pilot is ever switched on. |

> **You already completed Day 4.** `Pathfinder-Case-API` (scope `Case.Read`) exists, and Days 13 and 25 depend on it. Use this guide to check your build against every objective, fill evidence gaps, or redo a step. **Do not delete or re-create `Pathfinder-Case-API`, the emergency accounts, or the Day 2 groups.** Where a step says *exists*, verify it and move on. The only object this guide creates and removes again is the throwaway consent test app in Part 3.

---

## Contents

0. [Prep and licensing gate (15 min)](#part-0-prep-and-licensing-gate-15-min)
1. [Conditional Access in report-only (35 min)](#part-1-conditional-access-in-report-only-35-min)
2. [Pathfinder-Case-API: app registration and service principal (20 min)](#part-2-pathfinder-case-api-app-registration-and-service-principal-20-min)
3. [Consent governance: user consent, admin consent workflow, grant and revoke (30 min)](#part-3-consent-governance-30-min)
4. [Failure test matrix](#part-4-failure-test-matrix)
5. [Cleanup and what stays for later days](#part-5-cleanup-and-what-stays-for-later-days)
6. [Infrastructure as Code replay (Graph Bicep + Graph PowerShell)](#part-6-infrastructure-as-code-replay)
7. [Production notes](#part-7-production-notes)
8. [Troubleshooting](#troubleshooting), [evidence checklist](#evidence-checklist) and [sources](#sources)

---

## Objective map

| Lab objective (from `day-04-conditional-access-apps.md`) | Where it is done | Evidence |
|---|---|---|
| `CA-Admins-PhishingResistant`: privileged roles, phishing-resistant strength, report-only, emergency accounts excluded | 1.1–1.2 | Policy summary |
| `CA-All-BlockLegacyAuth`: all users, block legacy clients | 1.3 | Policy summary |
| `CA-Lab-RiskySignIn`: MFA for medium/high sign-in risk (P2) | 1.4 | Policy summary, or "no P2" note |
| What If for normal user, admin, emergency user, legacy client | 1.5 | Four What If results |
| Review report-only results, then enable only the safe admin pilot | 1.6–1.7 | Sign-in **Report-only** tab, pilot policy **On** |
| Register `Pathfinder-Case-API`, single tenant | 2.1 | Overview screenshot |
| Delegated scope `Case.Read` and app role `Case.Process` | 2.2–2.3 | Expose an API + App roles |
| Inspect the enterprise application / service principal | 2.4 | Object ID comparison table |
| No client secret; federated credential or managed identity as the production choice | 2.5 | Empty secrets list + decision record |
| User consent blocks unverified/high-impact permissions | 3.1–3.2 | Consent settings |
| Admin consent workflow with `security.operator` as reviewer | 3.3 | Admin consent settings |
| Harmless app permission request, review, grant the minimum, then revoke | 3.4–3.8 | Request, grant, revoke outputs |
| Audit logs for app creation, consent, grant, revocation | 3.9 | Audit log export |
| Failure tests (developer can't admin-consent, legacy blocked in What If, revoked grant gone) | Part 4 | Test table |

---

## Budget and cost estimate

| Item | Price | Lab usage | Estimate |
|---|---|---|---:|
| Conditional Access, report-only mode, What If | Included with Entra ID P1 | 3 policies | US$0 |
| Risk-based Conditional Access (sign-in risk) | Included with Entra ID P2 | 1 policy | US$0 |
| App registrations, enterprise apps, consent settings, admin consent workflow | Included in every Entra tenant (Free tier) | 2 apps | US$0 |
| Audit and sign-in logs in the portal | Included (7 days on Free, 30 days on P1/P2) | read only | US$0 |
| **Total Azure credit** | | | **US$0** |

**Rules for this lab**

1. Never switch a policy to **On** in Part 1 except the pilot in 1.7, and only after its checklist passes.
2. Keep a second browser profile (or an InPrivate window) signed in as an emergency account until you finish Part 1. That is your way back in.
3. Do not create client secrets on any app, not even "just to test".

---

## Architecture you will build

```mermaid
flowchart LR
    subgraph CA["Conditional Access (report-only first)"]
      P1["CA-Admins-PhishingResistant<br/>14 privileged roles<br/>auth strength: phishing-resistant"]
      P2["CA-All-BlockLegacyAuth<br/>All users, EAS + Other clients<br/>Block"]
      P3["CA-Lab-RiskySignIn (P2)<br/>sign-in risk medium/high<br/>MFA + every-time reauth"]
      PP["CA-Pilot-Admins-PhishingResistant<br/>1 pilot admin, ON"]
    end
    EA["Emergency accounts x2"] -. "excluded from every policy" .-> CA
    subgraph APPS["Application identity"]
      API["Pathfinder-Case-API<br/>scope Case.Read, role Case.Process<br/>no secret"] --> SP["Enterprise app (service principal)"]
      TEST["Pathfinder-Consent-Test (throwaway)<br/>asks User.Read + Mail.Read"]
    end
    DEV["dev.pathfinder"] -->|"consent blocked, sends request"| WF["Admin consent workflow<br/>reviewer: security.operator"]
    WF -->|"deny excess, grant User.Read only, then revoke"| TEST
    CA & APPS & WF -.-> AUD["Entra audit + sign-in logs"]
```

---

## Part 0: Prep and licensing gate (15 min)

### 0.1 Cost checkpoint
Open **Cost Management > Cost analysis > Daily costs** and fill in the checkpoint block in your evidence log. Today should add nothing.

### 0.2 Licensing gate
**Microsoft Entra admin center (entra.microsoft.com) > Entra ID > Overview > Overview tab**: read **License**.

| You see | Lane |
|---|---|
| Microsoft Entra ID P2 (or Microsoft 365 E5) | Do every step, including 1.4 |
| Microsoft Entra ID P1 | Skip 1.4 and write "Risk-based CA needs P2: design only" in the evidence |
| Microsoft Entra ID Free | Start the free **Entra ID P2 trial** (**Billing > Licenses > All products > + Try/Buy**), or record Part 1 as a simulation. Parts 2 and 3 work on Free. |

Then **Entra ID > Overview > Properties > Manage security defaults**. It must be **Disabled** for Conditional Access to be in charge. (If it is enabled, you never finished the original Day 4 switch-over: disable it only once 1.2 and 1.3 exist.)

### 0.3 Inventory what you already built
**Entra ID > Conditional Access > Policies.** Write down every policy, its state and whether it is **Microsoft-managed**. Microsoft-managed policies (for example *Multifactor authentication for admins accessing Microsoft Admin Portals*) can appear automatically. Leave them as they are, and note any that overlap with yours.

**Entra ID > App registrations > All applications**: confirm `Pathfinder-Case-API` exists. Note its **Application (client) ID**.

### 0.4 Emergency accounts and Cloud Shell variables
**Entra ID > Users**, open each emergency account and copy its **Object ID**. Conditional Access exclusions should use these immutable IDs (the Day 2 decision), never a display name.

Open **Cloud Shell (Bash)** and save the values. Cloud Shell loses variables when it times out:

```bash
cat > ~/d04.env <<'EOF'
export TENANT_ID=$(az account show --query tenantId -o tsv)
export API_CLIENT_ID=CHANGE_ME     # Pathfinder-Case-API application (client) ID
export EA1_ID=CHANGE_ME            # emergency account 1 object ID
export EA2_ID=CHANGE_ME            # emergency account 2 object ID
export DEV_UPN=CHANGE_ME           # dev.pathfinder@<your-domain>
export SECOPS_UPN=CHANGE_ME        # security.operator@<your-domain>
EOF
nano ~/d04.env && source ~/d04.env
az ad user show --id $EA1_ID --query "{name:displayName,enabled:accountEnabled}" -o table
az ad user show --id $EA2_ID --query "{name:displayName,enabled:accountEnabled}" -o table
```

Both accounts must show `enabled: True`. Sign in to one of them in a separate browser profile now and keep that window open.

---

## Part 1: Conditional Access in report-only (35 min)

Conditional Access is evaluated **after** the first factor. It decides what else the sign-in must satisfy (grant controls) or how the session behaves (session controls). Report-only evaluates every sign-in and logs what *would* have happened, without enforcing it.

### 1.1 Check the phishing-resistant authentication strength
**Entra ID > Authentication methods > Authentication strengths.** Open the built-in **Phishing-resistant MFA** strength. Confirm it allows only **Windows Hello for Business / platform credential**, **Passkeys (FIDO2)** and **Certificate-based authentication (multifactor)**, and that SMS, voice and Authenticator push are **not** listed. You reviewed this on Day 2. Today it becomes a grant control.

> Why not "Require multifactor authentication"? An attacker-in-the-middle phishing kit can relay a push or an OTP. A passkey is bound to the real sign-in origin, so it can't be relayed. That is the difference BR-03 asks for.

### 1.2 `CA-Admins-PhishingResistant` (exists: verify, or create)
**Entra ID > Conditional Access > Policies > + New policy** (or open the existing one).

| Setting | Value |
|---|---|
| Name | `CA-Admins-PhishingResistant` |
| Users > Include | **Select users and groups > Directory roles**: Global Administrator, Privileged Role Administrator, Privileged Authentication Administrator, Security Administrator, Conditional Access Administrator, Application Administrator, Cloud Application Administrator, Authentication Administrator, User Administrator, Helpdesk Administrator, Password Administrator, Exchange Administrator, SharePoint Administrator, Billing Administrator |
| Users > Exclude | **Users and groups**: both emergency accounts |
| Target resources | **Resources (formerly cloud apps) > Include > All resources (formerly 'All cloud apps')** |
| Conditions | none |
| Grant | **Grant access > Require authentication strength > Phishing-resistant MFA**. Do not also tick "Require multifactor authentication". |
| Enable policy | **Report-only** |

**Create.** Directory-role targeting only hits **active** role holders. A PIM-eligible admin is covered once they activate, which is exactly when they become dangerous.

### 1.3 `CA-All-BlockLegacyAuth`
| Setting | Value |
|---|---|
| Name | `CA-All-BlockLegacyAuth` |
| Users > Include | **All users** |
| Users > Exclude | both emergency accounts |
| Target resources | **All resources** |
| Conditions > Client apps | **Configure: Yes**. Tick only **Exchange ActiveSync clients** and **Other clients**. Untick Browser and Mobile apps and desktop clients. |
| Grant | **Block access** |
| Enable policy | **Report-only** |

Legacy protocols (IMAP, POP, SMTP AUTH, older Office clients) can't do MFA, so a stolen password works on them. Blocking them closes the bypass. Before you enforce it anywhere real, check usage: **Entra ID > Monitoring & health > Sign-in logs > Add filters > Client app**, select the legacy values, and check both the **User sign-ins (interactive)** and **(non-interactive)** tabs.

### 1.4 `CA-Lab-RiskySignIn` (P2 only)
| Setting | Value |
|---|---|
| Name | `CA-Lab-RiskySignIn` |
| Users > Include | **All users** |
| Users > Exclude | both emergency accounts |
| Target resources | **All resources** |
| Conditions > Sign-in risk | **Configure: Yes**, tick **High** and **Medium** |
| Grant | **Grant access > Require authentication strength > Multifactor authentication** |
| Session | **Sign-in frequency > Every time** (risk remediation must force a fresh MFA, not reuse a session) |
| Enable policy | **Report-only** |

This mirrors Microsoft's *Require multifactor authentication for risky sign-ins* template. On P1 the **Sign-in risk** condition is greyed out. Skip it and record the gap.

### 1.5 What If: four scenarios
**Entra ID > Conditional Access > Policies > What If.** What If evaluates policies that are **On or Report-only**. Run each row, then read **Policies that will apply** and **Policies that will not apply** (that tab shows the first condition that failed).

| # | Identity | Target resource | Client app | Other | Expected |
|---|---|---|---|---|---|
| 1 | `alex.counsellor` | Office 365 (or **All resources**) | Browser | none | Applies: none of the three (or only BlockLegacyAuth listed as *not applying: client app*) |
| 2 | Your admin account (Global Administrator active) | Microsoft Azure Management / All resources | Browser | none | Applies: **CA-Admins-PhishingResistant** (Require authentication strength) |
| 3 | Emergency account 1 | All resources | Browser | Sign-in risk **High** | Applies: **none**. Every lab policy is listed under *will not apply: Users and groups (excluded)* |
| 4 | `alex.counsellor` | Office 365 Exchange Online | **Exchange ActiveSync clients** (repeat with **Other clients**) | none | Applies: **CA-All-BlockLegacyAuth** with **Block** |
| 5 (P2) | `alex.counsellor` | All resources | Browser | Sign-in risk **Medium** | Applies: **CA-Lab-RiskySignIn** |

Screenshot each result. Row 4 is the lab's failure test "report-only policy predicts the legacy client will be blocked".

> What If needs the device platform and client app filled in. Anything left blank is treated as "none", which is why row 1 can show nothing applying.

### 1.6 Review real report-only results
1. In an InPrivate window, sign in to <https://myaccount.microsoft.com> as `alex.counsellor`, then as your admin account at <https://portal.azure.com>.
2. Wait 5–10 minutes. **Entra ID > Monitoring & health > Sign-in logs**, open each sign-in and select the **Report-only** tab.
3. Expected: for the admin sign-in, `CA-Admins-PhishingResistant` shows **Report-only: Failure** (or *User action required*) if you signed in with a password + Authenticator, and **Report-only: Success** if you used a passkey. For Alex, `CA-All-BlockLegacyAuth` shows **Report-only: Not applied** (browser client).
4. Optional: open the policy and select **Policy impact** (shown on newer tenants) to see a chart of would-be outcomes.

A **Report-only: Failure** on the admin is the key finding: enforcing the policy today would block that admin. That is why the next step pilots only one prepared account.

### 1.7 Enable only the safe admin pilot
Pilot = one admin who already has a phishing-resistant method. **Never pilot on your only Global Administrator.**

**Checklist (all must be true):**
- [ ] The pilot account (for example `security.operator` with a temporary active admin role, or a dedicated `adm-pilot` account) has a **passkey** registered (FIDO2 key, or a passkey in Microsoft Authenticator). Check **Users > (user) > Authentication methods**.
- [ ] Both emergency accounts are excluded and you are signed in as one in another browser profile.
- [ ] Row 2 of the What If (run for the pilot user) shows the policy applying with **Require authentication strength**.

**Steps:**
1. **Groups > + New group**: Security, `GRP-CA-Pilot-PhishRes`, membership **Assigned**, add only the pilot account.
2. **Conditional Access > Policies >** `CA-Admins-PhishingResistant` **> ... > Duplicate**. Name `CA-Pilot-Admins-PhishingResistant`. **Users > Include > Select users and groups > Users and groups**: `GRP-CA-Pilot-PhishRes` (remove the directory roles). Keep the emergency exclusions and the grant.
3. **Enable policy: On > Save.**
4. Test in InPrivate as the pilot: password-only or Authenticator push now gets **"You must use a different sign-in method"**, and signing in with the passkey succeeds. Sign-in log **Conditional Access** tab: `CA-Pilot-Admins-PhishingResistant` = **Success**.

**Rollback:** set the pilot policy to **Off**. If you are locked out, sign in as an emergency account and do it from there.

If nobody has a passkey yet, leave everything in report-only and record "Pilot deferred: no phishing-resistant method registered". That's the correct decision, not a failed lab.

---

## Part 2: Pathfinder-Case-API: app registration and service principal (20 min)

An **application object** (App registrations) is the global definition: scopes, roles, credentials, redirect URIs. A **service principal** (Enterprise applications) is that app's local instance in a tenant. Assignments, consent grants, Conditional Access and sign-ins attach to the service principal.

### 2.1 Registration (exists: verify)
**Entra ID > App registrations > Pathfinder-Case-API > Overview.** Confirm:

| Field | Expected |
|---|---|
| Supported account types | **My organization only** (single tenant) |
| Application ID URI | `api://<client-id>` (set on Day 13 step 0.4 if it was empty) |
| Owners | your admin, optionally `dev.pathfinder` |

*Redo only (the app is missing):* **+ New registration**, Name `Pathfinder-Case-API`, **Accounts in this organizational directory only**, no redirect URI, **Register**. Then redo Day 13 step 0.4, because Days 13 and 25 need the Azure CLI pre-authorization.

### 2.2 Delegated scope `Case.Read` (exists: verify)
**Expose an API.** The scope `api://<client-id>/Case.Read` must be **Enabled**. Note **Who can consent**. If you're building it again, choose **Admins only**: case notes are sensitive, so a user should never be able to grant an app access to them. Leave the existing scope as it is if Days 13 and 25 already work.

### 2.3 Application role `Case.Process`
**App roles > + Create app role** (skip if it exists).

| Field | Value |
|---|---|
| Display name | `Process Pathfinder cases` |
| Allowed member types | **Applications** |
| Value | `Case.Process` |
| Description | `Daemon/worker permission to process case records without a signed-in user.` |
| Enable this app role | ticked |

Scope vs role, in one line: a **scope** (`scp` claim) is what an app may do *on behalf of a signed-in user*. An **app role** granted to an application (`roles` claim) is what the app may do *as itself*, with no user. Application permissions always need admin consent.

### 2.4 Inspect the service principal
Select **Overview > Managed application in local directory: Pathfinder-Case-API** (the link to the enterprise app).

| Check | Where | Record |
|---|---|---|
| Object IDs differ | App registration **Object ID** vs enterprise app **Object ID** | both values; the **Application ID** is the same in both |
| Assignment required? | Enterprise app **Properties > Assignment required?** | Record the value. **Leave it as it is on this live app**: switching it to **Yes** makes Entra refuse tokens to any unassigned user, which breaks the Day 13 and Day 25 token tests for you and `alex.counsellor`. The production setting is **Yes** with groups assigned, and the Part 6 replay app is built that way. |
| Who is assigned | **Users and groups** | Usually empty for this lab API |
| Grants | **Permissions** | Admin and user consent tabs. For an API this is normally empty. |
| Sign-ins | **Sign-in logs** | your Day 13/25 token tests show up here |

```bash
source ~/d04.env
az ad app show --id $API_CLIENT_ID --query "{appObjectId:id, appId:appId, audience:signInAudience, scopes:api.oauth2PermissionScopes[].value, roles:appRoles[].value, secrets:length(passwordCredentials), certs:length(keyCredentials)}" -o jsonc
az ad sp show --id $API_CLIENT_ID --query "{spObjectId:id, appId:appId, assignmentRequired:appRoleAssignmentRequired, type:servicePrincipalType}" -o jsonc
```

Expected: `scopes: ["Case.Read"]`, `roles: ["Case.Process"]`, `secrets: 0`, `certs: 0`.

### 2.5 No client secret: credential decision record
**Certificates & secrets.** The **Client secrets**, **Certificates** and **Federated credentials** tabs should all be empty for the API. An API that only *receives* tokens never needs a credential of its own. A caller that runs as itself (a worker) needs one, and the order of preference is:

| Option | Secret to steal? | Rotation | Where it fits | NCES decision |
|---|---|---|---|---|
| Client secret | **Yes**, a string that works from anywhere | manual, max 24 months, usually forgotten | Never for production | **Rejected** |
| Certificate | Private key (can be non-exportable in Key Vault/HSM) | manual or Key Vault auto-renew | Workloads outside Azure with no federation option | Fallback only |
| Federated identity credential (workload identity federation) | **No.** Entra trusts a token from GitHub Actions, AKS, another cloud, or a managed identity | none | CI/CD (Day 30), AKS workload identity (Day 17), app-to-app | **Chosen for non-Azure callers and CI/CD** |
| Managed identity | **No.** The platform holds the credential | automatic | Code running on Azure (Day 10, 13) | **Chosen for Azure-hosted callers** |

Save it with [`templates/decision-record.md`](../../templates/decision-record.md) as `DR-004 Pathfinder workload credentials`. The IaC replay in Part 6 creates a worker app with **only** a federated credential to prove the pattern.

---

## Part 3: Consent governance (30 min)

### 3.1 Classify low-impact permissions
**Entra ID > Enterprise apps > Consent and permissions > Permission classifications > + Add permissions > Microsoft Graph**. Add these delegated permissions as **Low**: `openid`, `profile`, `email`, `offline_access`, `User.Read`. Only these are what "selected permissions" in 3.2 lets users consent to.

### 3.2 User consent settings
**Enterprise apps > Consent and permissions > User consent settings.**

| Setting | Value |
|---|---|
| User consent for applications | **Allow user consent for apps from verified publishers, for selected permissions (Recommended)** |
| Group owner consent for apps accessing data | **Do not allow group owner consent** |

**Save.** Effect: a user can consent only when the app is from a **verified publisher** (or registered in this tenant) **and** asks only for the low-impact permissions from 3.1. Anything else (unverified multi-tenant apps, `Mail.Read`, `Files.Read.All`, any application permission) needs an admin. If your tenant also offers a **Let Microsoft manage your consent settings** option, record it as the alternative, but pick the explicit option so the control is predictable for the lab.

### 3.3 Admin consent workflow
**Enterprise apps > Consent and permissions > Admin consent settings.**

| Setting | Value |
|---|---|
| Users can request admin consent to apps they are unable to consent to | **Yes** |
| Who can review admin consent requests | `security.operator` (and your admin account) |
| Selected users will receive email notifications for requests | **Yes** |
| Selected users will receive request expiration reminders | **Yes** |
| Consent request expires after (days) | **30** |

**Save.** It can take up to an hour before users see **Request approval**. Being a reviewer does **not** give rights: `security.operator` can see and **deny** requests, but approving needs Cloud Application Administrator, Application Administrator or Privileged Role Administrator, and only a Global Administrator can approve Microsoft Graph **application** permissions. That split is the control: the security analyst triages, and a privileged role (PIM-activated) grants.

### 3.4 Create the harmless test app (throwaway)
**App registrations > + New registration**

| Field | Value |
|---|---|
| Name | `Pathfinder-Consent-Test` |
| Supported account types | **Single tenant** |
| Redirect URI | **Web** `https://jwt.ms` |

Then:
1. **Authentication > Implicit grant and hybrid flows**: tick **ID tokens**, **Save** (lets jwt.ms display the result).
2. **API permissions > + Add a permission > Microsoft Graph > Delegated**: add `Mail.Read`. `User.Read` is already there. Do **not** select Grant admin consent.
3. **Owners > + Add owners**: `dev.pathfinder`.

Note the app's **Application (client) ID**: `export TEST_APP_ID=<id>` and append it to `~/d04.env`.

### 3.5 Failure test: a developer can't grant tenant-wide consent
InPrivate as `dev.pathfinder` > **entra.microsoft.com > App registrations > All applications > Pathfinder-Consent-Test > API permissions.** The **Grant admin consent for <tenant>** button is **greyed out**. Owning an app does not let you consent on behalf of the organization. Screenshot it.

### 3.6 Trigger a consent request as the developer
Still as `dev.pathfinder`, open this URL (build it in Cloud Shell):

```bash
source ~/d04.env
echo "https://login.microsoftonline.com/$TENANT_ID/oauth2/v2.0/authorize?client_id=$TEST_APP_ID&response_type=id_token&redirect_uri=https%3A%2F%2Fjwt.ms&scope=openid%20profile%20User.Read%20Mail.Read&nonce=lab04&prompt=consent"
```

Expected: **Approval required** (not a consent prompt), because `Mail.Read` isn't classified as low. Enter the justification `Lab test: only need to sign in, Mail.Read should be denied` and select **Request approval**.

Then repeat with `scope=openid%20profile%20User.Read` only. The developer now gets a normal consent prompt (low-impact permissions, app registered in your tenant) and can accept it. That proves 3.2 is selective, not a blanket block. If you accept, a **user** grant (`consentType: Principal`) exists for dev.pathfinder only.

### 3.7 Review: deny the excess, grant the minimum
1. As `security.operator` (or your admin): **Enterprise apps > Admin consent requests > My pending**. Open `Pathfinder-Consent-Test`, check **Requested by**, **Reason** and **Permissions**.
2. Don't approve it: approving grants *everything requested*, including `Mail.Read`. Select **Deny** with the reason `Mail.Read not required. Minimum is User.Read.`
3. As your admin: **App registrations > Pathfinder-Consent-Test > API permissions**. Remove `Mail.Read` (**... > Remove permission**). Select **Grant admin consent for <tenant> > Yes**. Only `User.Read` is now granted for all users.

Verify from Cloud Shell:

```bash
source ~/d04.env
SP_ID=$(az ad sp show --id $TEST_APP_ID --query id -o tsv)
az rest --method GET --url "https://graph.microsoft.com/v1.0/oauth2PermissionGrants?\$filter=clientId eq '$SP_ID'" \
  --query "value[].{id:id, type:consentType, scope:scope, principal:principalId}" -o table
```

Expected: one row `AllPrincipals` with scope `User.Read` (plus `openid profile` if listed), and possibly one `Principal` row from 3.6.

### 3.8 Revoke the grant
Portal view: **Enterprise apps > Pathfinder-Consent-Test > Permissions** shows both tabs (**Admin consent**, **User consent**). Revoke from Cloud Shell, because it removes the exact grant objects:

```bash
for G in $(az rest --method GET --url "https://graph.microsoft.com/v1.0/oauth2PermissionGrants?\$filter=clientId eq '$SP_ID'" --query "value[].id" -o tsv); do
  az rest --method DELETE --url "https://graph.microsoft.com/v1.0/oauth2PermissionGrants/$G" && echo "revoked $G"
done
az rest --method GET --url "https://graph.microsoft.com/v1.0/oauth2PermissionGrants?\$filter=clientId eq '$SP_ID'" --query "length(value)"
```

Expected final output: `0`. Refresh **Permissions** in the portal: both tabs are empty. That's the failure test "revoked OAuth grant is absent". Revoking a grant does not kill tokens that were already issued (they live up to about 60–90 minutes). In an incident you also **disable the service principal** (**Properties > Enabled for users to sign-in? No**) and revoke the user's sessions.

### 3.9 Audit trail
**Entra ID > Monitoring & health > Audit logs.** Set **Date: Last 24 hours**, **Service: Core Directory**, **Category: ApplicationManagement**, then add **Activity** filters one at a time:

| Activity | Proves |
|---|---|
| `Add application` / `Add service principal` | 3.4 app creation |
| `Update application` | permission removed, implicit grant set |
| `Consent to application` | 3.6 user consent and 3.7 admin consent (open it: **Modified properties** show `ConsentType` and the scopes) |
| `Add delegated permission grant` | grant objects created |
| `Remove delegated permission grant` | 3.8 revocation |
| Category **UserManagement**/**Policy**, Service **Conditional Access**: `Add conditional access policy`, `Update conditional access policy` | Part 1 changes |

The admin consent request and its denial are listed under **Enterprise apps > Admin consent requests** (the **All** or history view, depending on the tenant). **Download** the filtered list as CSV for evidence.

Optional, the same query from Cloud Shell **PowerShell**:

```powershell
Connect-MgGraph -Scopes "AuditLog.Read.All" -UseDeviceCode
Get-MgAuditLogDirectoryAudit -Filter "category eq 'ApplicationManagement' and activityDateTime ge $((Get-Date).AddDays(-1).ToString('yyyy-MM-ddTHH:mm:ssZ'))" -All |
  Select-Object ActivityDateTime, ActivityDisplayName, Result, @{n='By';e={$_.InitiatedBy.User.UserPrincipalName}}, @{n='Target';e={$_.TargetResources[0].DisplayName}} |
  Sort-Object ActivityDateTime | Format-Table -AutoSize
```

---

## Part 4: Failure test matrix

| # | Test | Expected | Actual | Pass/fail |
|---|---|---|---|---|
| 1 | `dev.pathfinder` opens API permissions on an app they own | **Grant admin consent** greyed out | | |
| 2 | `dev.pathfinder` requests `Mail.Read` | **Approval required**, request created, no grant | | |
| 3 | What If: legacy client (EAS, Other clients) for a normal user | `CA-All-BlockLegacyAuth` **Block** (report-only) | | |
| 4 | What If: emergency account, high risk | No lab policy applies (excluded) | | |
| 5 | Admin sign-in with password + push | Report-only: **Failure** for the phishing-resistant policy | | |
| 6 | Pilot user signs in without a passkey (policy On) | Blocked with "use a different sign-in method" | | |
| 7 | Grants for `Pathfinder-Consent-Test` after revoke | `0` grants | | |
| 8 | `Pathfinder-Case-API` credentials | `secrets: 0`, `certs: 0` | | |

---

## Part 5: Cleanup and what stays for later days

**Remove (burst objects from this session):**

```bash
source ~/d04.env
az ad app delete --id $TEST_APP_ID && echo "Pathfinder-Consent-Test deleted (soft-deleted for 30 days)"
az ad app list --display-name Pathfinder-Consent-Test --query "length(@)"    # expect 0
```

**Keep (persistent, used later):**

| Object | Why it stays |
|---|---|
| `Pathfinder-Case-API` (app + service principal) | Day 13 Easy Auth and Day 25 AI Gateway validate tokens for it |
| `CA-Admins-PhishingResistant`, `CA-All-BlockLegacyAuth`, `CA-Lab-RiskySignIn` (report-only) | Free, and they keep producing report-only evidence. Day 27 adds CA for agents beside them. |
| `CA-Pilot-Admins-PhishingResistant` (On) + `GRP-CA-Pilot-PhishRes` | Free. Turn it **Off** on Day 30 if the pilot account will be deleted. |
| User consent and admin consent workflow settings | Tenant hardening, no cost |
| Emergency accounts, Day 2 groups | Persistent identity foundation. Never delete them in a lab redo. |

---

## Part 6: Infrastructure as Code replay

Bicep deploys Azure Resource Manager resources. Entra objects live in Microsoft Graph, so today's replay uses two tools:

| What | Tool | Folder |
|---|---|---|
| API app, worker app, service principals, app role grant, federated credential | **Microsoft Graph Bicep extension** (v1.0, GA) | [`IaC/day-04-identity-apps/main.bicep`](../../IaC/day-04-identity-apps/main.bicep) |
| The three Conditional Access policies | **Graph PowerShell** (CA is not a Graph Bicep type) | [`Deploy-CaPolicies.ps1`](../../IaC/day-04-identity-apps/Deploy-CaPolicies.ps1) + [`ca-policies/*.json`](../../IaC/day-04-identity-apps/ca-policies) |
| Permission classifications, user consent, admin consent workflow | **Graph PowerShell** | [`Set-ConsentGovernance.ps1`](../../IaC/day-04-identity-apps/Set-ConsentGovernance.ps1) |

### 6.1 Validate (free, changes nothing)
```bash
cd ~ && git clone https://github.com/jomojay/SC-500.git 2>/dev/null || (cd SC-500 && git pull)
cd ~/SC-500/IaC/day-04-identity-apps
az bicep upgrade
az bicep build --file main.bicep && az bicep lint --file main.bicep
az deployment group what-if -g rg-sc500-core-cc -f main.bicep -p main.bicepparam
```

`bicepconfig.json` pins the extension `br:mcr.microsoft.com/bicep/extensions/microsoftgraph/v1.0:1.0.0`. What-if lists the Graph resources it would create. The deploying user needs rights to create applications (your admin has them). The resource group only stores the deployment record. Graph objects are tenant-wide.

### 6.2 Deploy the app replay
```bash
az deployment group create -g rg-sc500-core-cc -n day04-graph -f main.bicep -p main.bicepparam \
  --query properties.outputs -o jsonc
```

Check what it built:

```bash
API=$(az deployment group show -g rg-sc500-core-cc -n day04-graph --query properties.outputs.apiAppId.value -o tsv)
WRK=$(az deployment group show -g rg-sc500-core-cc -n day04-graph --query properties.outputs.workerAppId.value -o tsv)
az ad app show --id $API --query "{scopes:api.oauth2PermissionScopes[].{v:value,who:type}, roles:appRoles[].value, secrets:length(passwordCredentials)}" -o jsonc
az rest --method GET --url "https://graph.microsoft.com/v1.0/servicePrincipals(appId='$WRK')/appRoleAssignments" --query "value[].{role:appRoleId, resource:resourceDisplayName}" -o table
```

Expected: `Case.Read` with `who: Admin`, role `Case.Process`, `secrets: 0`, and the worker holding exactly one app role assignment on `Pathfinder-Case-API-IaC`. That's "grant only the minimum permission" written as code and reviewable in a pull request.

To prove the no-secret pattern end to end, set `workerManagedIdentityPrincipalId` in `main.bicepparam` to the principal ID of a user-assigned managed identity you already have, and deploy again. The worker gets a federated credential and still has zero secrets.

### 6.3 Conditional Access and consent as code
Open **Cloud Shell > PowerShell**:

```powershell
cd ~/SC-500/IaC/day-04-identity-apps
Connect-MgGraph -Scopes "Policy.Read.All","Policy.ReadWrite.ConditionalAccess","Application.Read.All" -UseDeviceCode
./Deploy-CaPolicies.ps1 -EmergencyAccountIds "<EA1 object ID>","<EA2 object ID>" -Plan
```

`-Plan` prints `PATCH` for the three policies you already have (and says it keeps their current state) and `CREATE` only for missing ones. Run it again without `-Plan` to apply. It matches by display name, so it never duplicates, creates new policies only in report-only, refuses to run without two emergency accounts, and won't flip your pilot policy back. Add `-SkipRiskPolicy` on a P1 tenant.

```powershell
Connect-MgGraph -Scopes "Policy.ReadWrite.Authorization","Policy.ReadWrite.PermissionGrant","Policy.ReadWrite.ConsentRequest","Application.ReadWrite.All","Directory.Read.All" -UseDeviceCode
./Set-ConsentGovernance.ps1 -ReviewerUserId "<security.operator object ID>" -Plan
```

On a tenant where you already did Part 3, the plan shows `OK` for every classification and the same consent policy as today.

### 6.4 Remove the replay objects
```bash
az ad app delete --id $API && az ad app delete --id $WRK
az ad app list --filter "startswith(displayName,'Pathfinder-Case-')" --query "[].displayName" -o tsv   # only Pathfinder-Case-API remains
```

The CA and consent scripts manage the same objects as the portal, so there's nothing extra to delete.

---

## Part 7: Production notes

**Conditional Access rollout**
- Start from a **persona** model: admins, internal users, guests, workload identities, agents. Write one policy per persona and control, all in report-only for at least 1–2 weeks, and read the report-only results before **On**.
- Put emergency accounts in an exclusion group that is **not** role-assignable by helpdesk, and alert on any of their sign-ins (the Day 29 Sentinel rule pattern). Test them every quarter.
- For admins, also require **compliant device** or **Privileged Access Workstation** and short **sign-in frequency**. Use **authentication context** to step up for PIM activation of Global Administrator.
- Turn on **Continuous Access Evaluation** (on by default) and pilot **Token protection** for sign-in sessions on Windows to make token theft harder.
- Workload identities: service principals aren't covered by user policies. **Conditional Access for workload identities** (needs Workload Identities Premium) can block a service principal from outside known IPs.

**Application identity at work**
- One app registration per API, per environment (`-dev`, `-prod`). Use app roles for authorization and validate both `aud` and `scp`/`roles` in the API (Day 13 Easy Auth and the Day 25 gateway policy do this).
- Block new password credentials tenant-wide with an **app management policy** (Graph `tenantAppManagementPolicy`), and alert on `Add service principal credentials` / `Update application – Certificates and secrets management` in the audit log.
- Set **Assignment required = Yes** on internal APIs and assign groups, not individual users.
- Use **app instance property lock** on multi-tenant apps so a customer tenant can't add credentials to your service principal.

**Consent**
- Keep user consent at verified publishers + low-impact. Review **Enterprise apps > Usage & insights** and Defender for Cloud Apps **OAuth app governance** for over-privileged or unused apps every month.
- Route all admin consent through the workflow, with reviewers who hold an **eligible** (PIM) Cloud Application Administrator role. Deny by default anything that asks for `.All` application permissions without a decision record.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| **Conditional Access** blade says "security defaults must be disabled" | Security defaults still on | 0.2: disable after the policies exist |
| **Sign-in risk** condition greyed out | No P2 | Record design only; use the P2 trial if eligible |
| What If shows no policy for the admin | Role is **eligible**, not active | Activate the role in PIM first, or test with an active role holder |
| Pilot user can't register a passkey | Passkey (FIDO2) method not enabled for them, or attestation enforced for Authenticator | **Authentication methods > Passkey (FIDO2)**, enable for the pilot group; allow Microsoft Authenticator AAGUIDs |
| Developer gets a consent prompt for `Mail.Read` | User consent still set to "Allow user consent for apps" | 3.2 |
| No **Request approval** button | Admin consent workflow takes up to an hour | Wait, then retry 3.6 |
| Reviewer can't approve | Reviewer role has no consent rights | Expected for `security.operator`: approve with Cloud Application Administrator |
| `az rest` 403 on `oauth2PermissionGrants` | Signed in to Cloud Shell as a non-admin | `az login` as your admin |
| Graph Bicep deploy fails `Authorization_RequestDenied` | Deploying identity can't create apps | Run as a user with Application Administrator or higher |
| `Deploy-CaPolicies.ps1` 403 | Missing `Policy.ReadWrite.ConditionalAccess` consent for Graph PowerShell | Reconnect with the scopes in 6.3 and consent as admin |

---

## Evidence checklist

Copy [`templates/evidence-log.md`](../../templates/evidence-log.md) to `labs/completed/day-4.md` and attach:

- [ ] Cost checkpoint (US$0) and the license lane from 0.2
- [ ] The three policy summaries (name, users incl./excl., resources, conditions, grant, state)
- [ ] Five What If results (rows 1–5)
- [ ] Sign-in **Report-only** tab for an admin sign-in, plus the pilot policy **On** and its successful passkey sign-in (or the "pilot deferred" decision)
- [ ] `Pathfinder-Case-API` app vs service principal table, scope `Case.Read`, role `Case.Process`, `secrets: 0`
- [ ] `DR-004 Pathfinder workload credentials` decision record
- [ ] User consent, permission classifications and admin consent workflow settings
- [ ] Greyed-out **Grant admin consent** for `dev.pathfinder`, the request, the deny reason, the `User.Read` grant, and the `0` after revocation
- [ ] Audit log CSV (app management + CA)
- [ ] Optional: Graph Bicep what-if and the `-Plan` output of both scripts

Redact the tenant ID, UPN domains, object IDs of the emergency accounts and any token.

---

## Sources

- [Plan a Conditional Access deployment](https://learn.microsoft.com/entra/identity/conditional-access/plan-conditional-access) · [Report-only mode](https://learn.microsoft.com/entra/identity/conditional-access/concept-conditional-access-report-only)
- [Require phishing-resistant MFA for administrators](https://learn.microsoft.com/entra/identity/conditional-access/policy-admin-phish-resistant-mfa) · [Authentication strengths](https://learn.microsoft.com/entra/identity/authentication/concept-authentication-strengths)
- [Block legacy authentication](https://learn.microsoft.com/entra/identity/conditional-access/policy-block-legacy-authentication) · [Risk-based policy: require MFA for risky sign-ins](https://learn.microsoft.com/entra/identity/conditional-access/policy-risk-based-sign-in)
- [What If tool](https://learn.microsoft.com/entra/identity/conditional-access/what-if-tool) · [Emergency access accounts](https://learn.microsoft.com/entra/identity/role-based-access-control/security-emergency-access)
- [Application and service principal objects](https://learn.microsoft.com/entra/identity-platform/app-objects-and-service-principals) · [Expose a web API (scopes)](https://learn.microsoft.com/entra/identity-platform/quickstart-configure-app-expose-web-apis) · [App roles](https://learn.microsoft.com/entra/identity-platform/howto-add-app-roles-in-apps)
- [Workload identity federation](https://learn.microsoft.com/entra/workload-id/workload-identity-federation)
- [User and admin consent](https://learn.microsoft.com/entra/identity/enterprise-apps/user-admin-consent-overview) · [Configure user consent](https://learn.microsoft.com/entra/identity/enterprise-apps/configure-user-consent) · [Permission classifications](https://learn.microsoft.com/entra/identity/enterprise-apps/configure-permission-classifications) · [Admin consent workflow](https://learn.microsoft.com/entra/identity/enterprise-apps/configure-admin-consent-workflow)
- [Microsoft Graph Bicep templates](https://learn.microsoft.com/graph/templates/overview-bicep-templates-for-graph) · [Graph Bicep resource reference](https://learn.microsoft.com/graph/templates/reference/overview)
- [conditionalAccessPolicy (Graph)](https://learn.microsoft.com/graph/api/resources/conditionalaccesspolicy) · [authorizationPolicy](https://learn.microsoft.com/graph/api/resources/authorizationpolicy) · [adminConsentRequestPolicy](https://learn.microsoft.com/graph/api/resources/adminconsentrequestpolicy)
