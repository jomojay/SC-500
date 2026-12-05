# Day 5 Guided Lab: Policy, compliance, backup security, and IaC

> Companion to [`labs/day-05-governance-iac.md`](../day-05-governance-iac.md). Every objective in that lab is covered here as click-by-click portal steps, verification commands, a Bicep replay and a teardown.
> Checked against Microsoft Learn on **2026-12-05**. Portal labels drift over time. If a label differs, search the blade for the setting name used here.

| | |
|---|---|
| **Time** | 2 hours (plus up to 30 minutes waiting for the first compliance scan; do Part 3 while you wait) |
| **Region** | Canada Central (`canadacentral`). Policy objects are subscription-wide. |
| **Estimated cost** | **Under US$0.05.** Policy, locks, an empty Recovery Services vault and a Resource Guard are free. The only meter is a Standard public IP that lives for a few minutes. |
| **Biggest risk** | Not money: a **Deny** assignment at subscription scope breaking later labs, or **locking** immutability on a vault (irreversible). This guide assigns the baseline in **Audit**, scopes Deny to one test resource group, and never locks immutability. |

> **You already completed Day 5**, and your Days 6–29 resources exist. Use this guide to check your build, fill evidence gaps or redo a step. **Never delete persistent resource groups (`rg-sc500-*-cc`), the Day 10 Key Vault, the Day 11 SQL server or `law-sc500-sec-cc`.** If your original `NCES POC Security Baseline` initiative and assignment exist, open and verify them instead of creating duplicates. The only things this guide creates and removes again are the policy test resource group, a few-minutes public IP, a lock, a throwaway managed identity and (if you didn't keep one) an empty backup vault and Resource Guard.

---

## Contents

0. [Prep (15 min)](#part-0-prep-15-min)
1. [The `NCES POC Security Baseline` initiative in audit mode (35 min)](#part-1-the-nces-poc-security-baseline-initiative-in-audit-mode-35-min)
2. [Custom deny policy for public IPs, with an exception (20 min)](#part-2-custom-deny-policy-for-public-ips-with-an-exception-20-min)
3. [Resource lock on the security resource group (10 min)](#part-3-resource-lock-on-the-security-resource-group-10-min)
4. [Microsoft cloud security benchmark in Defender for Cloud (10 min)](#part-4-microsoft-cloud-security-benchmark-in-defender-for-cloud-10-min)
5. [Azure Backup security: soft delete, immutability, Resource Guard (25 min)](#part-5-azure-backup-security-25-min)
6. [Failure test matrix](#part-6-failure-test-matrix)
7. [Teardown and cost check](#part-7-teardown-and-cost-check)
8. [Bicep replay](#part-8-bicep-replay)
9. [Production notes](#part-9-production-notes)
10. [Troubleshooting](#troubleshooting), [evidence checklist](#evidence-checklist) and [sources](#sources)

---

## Objective map

| Lab objective (from `day-05-governance-iac.md`) | Where it is done | Evidence |
|---|---|---|
| Custom initiative `NCES POC Security Baseline` with locations (East US 2 only for tagged synthetic AI), required tags, secure transfer, public network access audit (Storage, Key Vault, SQL), Key Vault soft delete + purge protection, diagnostics via deployIfNotExists | 1.1–1.2 | Initiative JSON |
| Assign in audit mode, review compliance and remediation permissions | 1.3–1.5 | Compliance view, remediation task, managed identity roles |
| Custom policy: deny public IP unless `ExceptionApproved=true` and an expiry tag, scoped to a test RG | 2.1–2.2 | Policy JSON + assignment scope |
| Denied public-IP deployment, then an approved exception | 2.3–2.5 | `RequestDisallowedByPolicy` output, successful create, deletion |
| `CanNotDelete` lock on the security RG: update works, delete fails, lock removed | Part 3 | `ScopeLocked` error, lock removal |
| Microsoft cloud security benchmark in Defender for Cloud | Part 4 | Regulatory compliance screenshot + CSV |
| Backup: soft delete, immutability, Resource Guard/MUA, protected operations; vault only if negligible cost | Part 5 | Vault security settings, MUA denial |
| Export the initiative/policy, recreate one low-cost resource with Bicep, `what-if` first | 1.6 + Part 8 | Exported JSON, what-if output |
| Explain audit / deny / modify / deployIfNotExists, lock vs data plane, IaC vs Policy | 1.0, 3.4, 8.0 | Written answers |
| Exception decision record | 2.6 | `DR-005` |

---

## Budget and cost estimate

| Item | Price | Lab usage | Estimate |
|---|---|---|---:|
| Azure Policy definitions, initiatives, assignments, compliance, remediation | Free for Azure resources | 1 initiative, 3 custom policies | US$0 |
| Resource locks | Free | 1 lock | US$0 |
| Defender for Cloud regulatory compliance (MCSB) | Free with foundational CSPM | view only | US$0 |
| Recovery Services vault | You pay per protected instance + backup storage. **An empty vault costs nothing.** | 1 vault, nothing protected | US$0 |
| Resource Guard | No charge | 1 guard | US$0 |
| Standard public IP (static) | about US$0.005/hour | 2 × a few minutes | < US$0.01 |
| Key Vault diagnostic logs to `law-sc500-sec-cc` | First 5 GB/month per billing account free; daily cap 0.2 GB | a few KB | US$0 |
| **Total** | | | **< US$0.05** |

**Rules for this lab**

1. The baseline initiative is **Audit** only. Deny lives only on `rg-sc500-policytest-cc`.
2. Delete every public IP the same minute you've screenshotted it.
3. Never select **Lock** on vault immutability and never turn on **always-on** soft delete. Both are irreversible.
4. Run the [cost checkpoint](../../docs/cost-control.md#daily-cost-checkpoint) at the start and end.

---

## Architecture you will build

```mermaid
flowchart TB
    subgraph SUB["Subscription (lab)"]
      INIT["Initiative: NCES POC Security Baseline<br/>assignment: Audit + system-assigned identity"]
      subgraph RGT["rg-sc500-policytest-cc (temporary)"]
        PIP["Public IP<br/>denied unless ExceptionApproved=true<br/>+ future ExceptionExpiry"]
      end
      DENY["Assignment: NCES deny public IP<br/>(scope = test RG only)"] --> RGT
      subgraph RGS["rg-sc500-sec-cc"]
        LOCK["Lock: CanNotDelete (removed after test)"]
        LAW["law-sc500-sec-cc"]
        GUARD["Resource Guard rg-guard-sc500-d05"]
      end
      subgraph RGD["rg-sc500-data-cc"]
        RSV["Recovery Services vault rsv-sc500-d05<br/>soft delete 14 d, immutability Unlocked, MUA"]
      end
      KV["Day 10 Key Vault"]
    end
    INIT -->|"audit"| KV & RSV & PIP
    INIT -->|"deployIfNotExists remediation"| KV -->|"diagnostic setting"| LAW
    RSV -->|"critical operations need"| GUARD
    MDC["Defender for Cloud<br/>MCSB regulatory compliance"] -.-> SUB
```

---

## Part 0: Prep (15 min)

### 0.1 Cost checkpoint
Open **Cost Management > Cost analysis > Daily costs** and fill in the checkpoint block in your evidence log.

### 0.2 Cloud Shell variables
Open **Cloud Shell (Bash)** and save the variables (Cloud Shell forgets them when it times out):

```bash
cat > ~/d05.env <<'EOF'
export LOC=canadacentral
export SUB_ID=$(az account show --query id -o tsv)
export RG_SEC=rg-sc500-sec-cc
export RG_DATA=rg-sc500-data-cc
export RG_TEST=rg-sc500-policytest-cc
export KV=CHANGE_ME                       # your Day 10 Key Vault name
export LAW_ID=$(az monitor log-analytics workspace show -g rg-sc500-sec-cc -n law-sc500-sec-cc --query id -o tsv 2>/dev/null)
export PLATFORM_UPN=CHANGE_ME             # platform.operator@<your-domain>
EOF
nano ~/d05.env && source ~/d05.env
echo "LAW_ID=${LAW_ID:-MISSING}"
cd ~ && git clone https://github.com/jomojay/SC-500.git 2>/dev/null || (cd SC-500 && git pull)
```

If `LAW_ID` prints `MISSING`, create the workspace exactly as in [Day 13 step 0.3](day-13-guided.md#03-security-log-analytics-workspace-reused-on-day-28) (free, daily cap 0.2 GB). It's the security workspace that Days 13–29 reuse.

### 0.3 Inventory what you already have
```bash
az policy set-definition list --query "[?policyType=='Custom'].{name:name, display:displayName}" -o table
az policy definition list --query "[?policyType=='Custom'].{name:name, display:displayName}" -o table
az policy assignment list --scope /subscriptions/$SUB_ID --query "[].{name:name, display:displayName, enforcement:enforcementMode}" -o table
az lock list --query "[].{name:name, level:level, rg:resourceGroup}" -o table
az backup vault list --query "[].{name:name, rg:resourceGroup}" -o table
```

If you see your original `NCES POC Security Baseline`, verify it against 1.2 instead of creating a second one. Two assignments of the same initiative double every compliance result. Also note **ASC Default** / **Microsoft cloud security benchmark**: Defender for Cloud assigned that one automatically, and Part 4 uses it.

### 0.4 Preflight: confirm every built-in policy ID
Built-in IDs are stable, but a typo means a failed assignment. Print the display name and parameter names for each one:

```bash
for ID in 404c3081-a854-4457-ae30-26a93ef643f9 b2982f36-99f2-4db5-8eff-283140c09693 55615ac9-af46-4a59-874e-391cc3dfb490 \
          1b8ca024-1d5c-4dec-8995-b1a932b41780 1e66c121-a66a-4b1f-9b83-0fd99bf0fc2d 0b60c0b2-2dc2-4e1c-b5c9-abbed971de53 \
          bef3f64c-5290-43b7-85b0-9b254eef4c47; do
  az policy definition show -n $ID --query "{id:name, name:displayName, params:join(',', keys(parameters))}" -o tsv
done
```

You should get seven lines: secure transfer, storage public network access, Key Vault firewall/public access, SQL public network access, Key Vault soft delete, Key Vault deletion (purge) protection and *Deploy Diagnostic Settings for Key Vault to Log Analytics workspace*. Every audit policy should list an `effect` parameter. The diagnostics one should list `logAnalytics` and `effect`. If a name differs from this list, search **Policy > Definitions** for the display name used in 1.2 and use the ID you find.

---

## Part 1: The `NCES POC Security Baseline` initiative in audit mode (35 min)

### 1.0 Effects in one table (the "required explanation")

| Effect | When it acts | What it does | Needs a managed identity? | NCES use |
|---|---|---|---|---|
| `audit` | create/update + every compliance scan | Logs non-compliance, changes nothing | No | Observation period for the whole baseline |
| `deny` | create/update (request time) | Rejects the ARM request (`RequestDisallowedByPolicy`) and flags existing resources as non-compliant | No | Public IPs (Part 2), later the baseline after the audit period |
| `modify` | create/update + remediation task | Adds/changes tags or properties *in the request* (for example inherit a tag) | Yes | Tag inheritance |
| `deployIfNotExists` | after create/update + remediation task | Deploys a related resource if it's missing (for example a diagnostic setting) | Yes | Key Vault diagnostics |
| `auditIfNotExists` | same as above | Logs when the related resource is missing | No | Diagnostics on services you don't auto-fix |

### 1.1 Create the three custom definitions
The JSON lives in [`IaC/day-05-governance-iac/policies/`](../../IaC/day-05-governance-iac/policies). The same files feed the Bicep replay, so the portal build and the code build are identical.

**Portal:** **Policy > Authoring > Definitions > + Policy definition**

| Field | Value |
|---|---|
| Definition location | your subscription |
| Name | the file's `displayName` (for example `NCES - Allowed locations (Canada, East US 2 for synthetic AI only)`) |
| Category | **Use existing**: General / Tags / Network (from the file's `metadata.category`) |
| Policy rule | paste the output of the `jq` command below |

```bash
cd ~/SC-500/IaC/day-05-governance-iac/policies
jq '{mode, parameters, policyRule}' nces-allowed-locations-ai-exception.json   # copy into the editor, Save
jq '{mode, parameters, policyRule}' nces-require-tags.json
jq '{mode, parameters, policyRule}' nces-deny-public-ip-without-exception.json
```

**Or CLI** (same result, faster):

```bash
for f in nces-allowed-locations-ai-exception nces-require-tags nces-deny-public-ip-without-exception; do
  az policy definition create --name $f --display-name "$(jq -r .displayName $f.json)" --description "$(jq -r .description $f.json)" \
    --mode Indexed --rules "$(jq -c .policyRule $f.json)" --params "$(jq -c .parameters $f.json)" \
    --metadata category="$(jq -r .metadata.category $f.json)" --query name -o tsv
done
```

What the location policy does: **Canada Central / Canada East** always pass, `global` resources pass, and **East US 2** passes only when the resource has the tag `data-classification=synthetic-only` (the tag Day 1 put on `rg-sc500-ai-eus2`). Everything else is non-compliant.

### 1.2 Build the initiative
**Policy > Authoring > Definitions > + Initiative definition**

**Basics:** location = subscription, Name `NCES POC Security Baseline`, Category **Use existing > Security Center**, Version `1.0.0`.

**Policies tab > Add policy definition(s)**, add these nine:

| # | Definition (search by name) | Type | Default effect in the initiative |
|---|---|---|---|
| 1 | NCES - Allowed locations (Canada, East US 2 for synthetic AI only) | Custom | Audit |
| 2 | NCES - Required tags on resources | Custom | Audit |
| 3 | Secure transfer to storage accounts should be enabled | Built-in | Audit |
| 4 | Storage accounts should disable public network access | Built-in | Audit |
| 5 | Azure Key Vault should have firewall enabled or public network access disabled | Built-in | Audit |
| 6 | Public network access on Azure SQL Database should be disabled | Built-in | Audit |
| 7 | Key vaults should have soft delete enabled | Built-in | Audit |
| 8 | Key vaults should have deletion protection enabled | Built-in | Audit |
| 9 | Deploy Diagnostic Settings for Key Vault to Log Analytics workspace | Built-in | DeployIfNotExists |

**Initiative parameters tab > + Create initiative parameter:**

| Name | Type | Allowed values | Default |
|---|---|---|---|
| `effect` | String | Audit, Deny, Disabled | Audit |
| `logAnalytics` | String | (none) | (none) |

**Policy parameters tab:** for definitions 1–8 set **effect** to **Use Initiative Parameter > effect**. For definition 9 set **logAnalytics** to **Use Initiative Parameter > logAnalytics** and leave its effect at **DeployIfNotExists**.

**Review + create > Create.** One `effect` parameter is the lever for the whole lifecycle: Audit today, Deny after the observation period, with no edit to the definitions.

### 1.3 Assign it in audit mode
Open the initiative > **Assign initiative**.

| Tab | Setting | Value |
|---|---|---|
| Basics | Scope | your subscription (no resource group) |
| Basics | Exclusions | none |
| Basics | Assignment name | `NCES POC Security Baseline - audit` |
| Basics | Policy enforcement | **Enabled** |
| Parameters | effect | **Audit** |
| Parameters | logAnalytics | `law-sc500-sec-cc` (pick the workspace) |
| Remediation | Create a Managed Identity | ticked, **System assigned**, location **Canada Central** |
| Remediation | Create a remediation task | **unticked** (you do it deliberately in 1.5) |
| Non-compliance messages | Default | `NCES baseline: see labs/guided/day-05-guided.md for the control and the exception process.` |

**Review + create > Create.**

Two "audit modes" exist. This guide uses **effect = Audit** with enforcement **Enabled**, which logs and changes nothing. The other is **Policy enforcement = Disabled** (`DoNotEnforce`), which keeps a Deny/DINE effect in the definition but doesn't act on requests. That's the safer way to rehearse a Deny rollout because compliance results already show what *would* be denied.

### 1.4 Review compliance
A new assignment is evaluated within about 30 minutes. Start a scan now and do Part 3 while you wait:

```bash
source ~/d05.env
az policy state trigger-scan --no-wait
```

Then **Policy > Compliance > NCES POC Security Baseline - audit**. Record overall compliance and, per policy, the non-compliant resources. The same view from Resource Graph (paste into **Resource Graph Explorer** or run in Cloud Shell):

```bash
az graph query -q "policyresources
| where type == 'microsoft.policyinsights/policystates'
| where properties.policyAssignmentName == '$(az policy assignment list --query "[?displayName=='NCES POC Security Baseline - audit'].name | [0]" -o tsv)'
| where properties.complianceState == 'NonCompliant'
| summarize nonCompliant = count() by policy = tostring(properties.policyDefinitionReferenceId), type = tostring(properties.resourceType)
| order by nonCompliant desc" -o table
```

Expected findings on your lab and why they're useful:

| Finding | Why | What NCES does |
|---|---|---|
| Required tags: many resources | Day 1 tagged the **resource groups**; resources don't inherit tags automatically | Add the built-in *Inherit a tag from the resource group if missing* (`modify`) for `project`, `owner`, `environment` |
| Allowed locations: resources in `rg-sc500-ai-eus2` | Same reason: the `data-classification` tag is on the RG, not on each resource | Same `modify` inheritance for `data-classification`, then they pass |
| Storage public network access: Day 9/13/20 accounts | Some lab accounts are public by design (Day 13 Event Grid, demos) | Exemption with category **Waiver** and an expiry date, or fix |
| Key Vault public access, soft delete, purge protection | Day 10 vault should be **compliant** (private only, purge protection on) | Evidence that Day 10 met the baseline |
| SQL public network access | Day 11 server compliant if public access is disabled | Evidence |

### 1.5 Remediation and its permissions
**Remediation permissions first.** Open the assignment > **Managed Identity** (or **Properties**) and copy the principal ID, then:

```bash
MI=$(az policy assignment list --query "[?displayName=='NCES POC Security Baseline - audit'].identity.principalId | [0]" -o tsv)
az role assignment list --assignee $MI --all --query "[].{role:roleDefinitionName, scope:scope}" -o table
```

Expected: **Monitoring Contributor** and **Log Analytics Contributor** at the **subscription** scope. The portal granted them automatically because the deployIfNotExists definition lists them in `roleDefinitionIds`. That's the remediation trust boundary: the identity can write diagnostic settings on *any* resource in the subscription. Record it, and note that the Bicep replay narrows it to one resource group plus the workspace.

**Run one remediation task:**
1. **Policy > Remediation > Policies to remediate**. Select *Deploy Diagnostic Settings for Key Vault to Log Analytics workspace* in your assignment.
2. Leave **Re-evaluate resource compliance before remediating** ticked, scope to `rg-sc500-sec-cc` and the RG that holds your Day 10 vault, then **Remediate**.
3. **Remediation tasks** tab: wait for **Complete**.

```bash
KV_ID=$(az keyvault show -n $KV --query id -o tsv)
az monitor diagnostic-settings list --resource $KV_ID --query "[].{name:name, workspace:workspaceId, logs:logs[?enabled].category}" -o jsonc
```

Expected: a setting (named `setByPolicy` by default) that points at `law-sc500-sec-cc`. If the vault already had a matching setting from Day 10 or 13, the policy reports **Compliant** and the task touches **0** resources. That's also a pass: write it down. Day 10's vault is private only, but diagnostic settings are a management-plane write, so the private endpoint doesn't block them.

### 1.6 Export the initiative for evidence
```bash
mkdir -p ~/d05-evidence
INIT=$(az policy set-definition list --query "[?displayName=='NCES POC Security Baseline'].name | [0]" -o tsv)
az policy set-definition show -n $INIT > ~/d05-evidence/nces-poc-security-baseline.json
for f in nces-allowed-locations-ai-exception nces-require-tags nces-deny-public-ip-without-exception; do az policy definition show -n $f > ~/d05-evidence/$f.json; done
ls -l ~/d05-evidence
```

Download them with **Manage files > Download**. These exports are what you'd check into Git as policy as code.

---

## Part 2: Custom deny policy for public IPs, with an exception (20 min)

### 2.1 The test resource group
```bash
source ~/d05.env
az group create -n $RG_TEST -l $LOC --tags project=sc500-30d owner=student environment=lab DeleteAfter=$(date -d '+1 day' +%F) -o table
```

### 2.2 Assign the deny policy to that resource group only
**Policy > Definitions > NCES - Deny public IP without an approved, unexpired exception > Assign policy.**

| Setting | Value |
|---|---|
| Scope | subscription **/ `rg-sc500-policytest-cc`** |
| Assignment name | `NCES - Deny public IP without exception (test RG)` |
| Parameters > Effect | **Deny** |
| Non-compliance message | `Public IPs need tags ExceptionApproved=true and ExceptionExpiry=yyyy-mm-dd (future date) from an approved decision record.` |

**Review + create.** A new assignment can take a few minutes (rarely up to 30) before it starts denying. Wait 5 minutes.

How the rule works (from the JSON): it denies a public IP when **any** of these are true: `ExceptionApproved` isn't `true`; `ExceptionExpiry` is missing; it isn't in `yyyy-mm-dd` form; or it sorts before `utcNow()` (the date has passed. Expiry *today* already counts as expired).

### 2.3 Three denied attempts
```bash
source ~/d05.env
# a) no tags
az network public-ip create -g $RG_TEST -n pip-d05-a --sku Standard -o none
# b) approved but expired
az network public-ip create -g $RG_TEST -n pip-d05-b --sku Standard --tags ExceptionApproved=true ExceptionExpiry=2026-01-31 -o none
# c) approved, wrong date format
az network public-ip create -g $RG_TEST -n pip-d05-c --sku Standard --tags ExceptionApproved=true ExceptionExpiry=31/12/2026 -o none
```

Each one must fail with `RequestDisallowedByPolicy` and your non-compliance message. Nothing was created, so nothing bills.

### 2.4 The approved exception (create, screenshot, delete)
```bash
EXP=$(date -d '+7 days' +%F)
az network public-ip create -g $RG_TEST -n pip-d05-exception --sku Standard \
  --tags ExceptionApproved=true ExceptionExpiry=$EXP ExceptionTicket=DR-005 project=sc500-30d owner=student environment=lab \
  --query "publicIp.{name:name, ip:ipAddress, tags:tags}" -o jsonc
az network public-ip delete -g $RG_TEST -n pip-d05-exception && echo "deleted"
```

### 2.5 Find the denials in the activity log
```bash
az monitor activity-log list -g $RG_TEST --offset 1h \
  --query "[?contains(operationName.value,'Microsoft.Authorization/policies/deny/action')].{time:eventTimestamp, caller:caller, status:status.value}" -o table
```

Three rows, one per denied attempt, with your account as caller. In production these events go to the security workspace (Day 28) and a spike of policy denials becomes a useful signal.

### 2.6 Exception decision record (`DR-005`)
Use [`templates/decision-record.md`](../../templates/decision-record.md). Compare the two ways of granting an exception:

| | Tag-based exception (this policy) | Azure Policy **exemption** |
|---|---|---|
| Who can grant it | anyone who can write tags on the resource (weak unless tag writes are restricted) | needs `Microsoft.Authorization/policyExemptions/write` (Resource Policy Contributor or Owner) |
| Expiry | enforced by the rule at create/update. Expired resources show **non-compliant** at the next scan. | built-in `expiresOn`. The exemption stops applying automatically. |
| Audit trail | resource tag history | exemption object with category **Waiver** or **Mitigated**, description, metadata (ticket) |
| NCES choice | keep for the lab | **use exemptions in production**, restricted to the security team, max 90 days |

Optional, 3 minutes: create a real exemption and watch it work. It costs another few minutes of public IP.

```bash
ASSIGN_ID=$(az policy assignment list -g $RG_TEST --query "[0].id" -o tsv)
az policy exemption create -n ex-d05-waiver -g $RG_TEST --policy-assignment $ASSIGN_ID --exemption-category Waiver \
  --expires-on $(date -u -d '+2 hours' +%Y-%m-%dT%H:%M:%SZ) --description "DR-005 lab waiver"
sleep 120
az network public-ip create -g $RG_TEST -n pip-d05-waiver --sku Standard -o none && echo "created under waiver"
az network public-ip delete -g $RG_TEST -n pip-d05-waiver && az policy exemption delete -n ex-d05-waiver -g $RG_TEST
```

---

## Part 3: Resource lock on the security resource group (10 min)

### 3.1 Apply the lock
**Resource groups > rg-sc500-sec-cc > Settings > Locks > + Add**: Name `lock-sc500-sec-nodelete`, Lock type **Delete**, Notes `Day 5 lab: remove after evidence`. **OK.** (CLI equivalent: `az lock create -n lock-sc500-sec-nodelete -g rg-sc500-sec-cc --lock-type CanNotDelete`.)

### 3.2 Updates and new resources still work
```bash
source ~/d05.env
az group update -n $RG_SEC --set tags.lockTest=day05 --query tags.lockTest -o tsv          # update works
az identity create -g $RG_SEC -n id-sc500-locktest -l $LOC --query name -o tsv               # create works (free resource)
```

### 3.3 Delete fails
```bash
az identity delete -g $RG_SEC -n id-sc500-locktest
```

Expected: `ScopeLocked ... The scope '.../rg-sc500-sec-cc/...' cannot perform delete operation because following scope(s) are locked: '/subscriptions/.../resourceGroups/rg-sc500-sec-cc'`. The lock is inherited by every resource in the group, including `law-sc500-sec-cc`. Even you, as Owner, are blocked until the lock is removed. That's the point: it stops accidents and scripted mass deletes, not a determined admin.

### 3.4 What a lock does not protect (the "required explanation")
- A lock protects the **management plane** (ARM operations on `management.azure.com`). It does **not** stop **data-plane** operations: someone with *Storage Blob Data Contributor* can still delete every blob in a locked storage account, and a Key Vault secret can still be deleted through the vault's data plane. Protection there comes from **soft delete, versioning, immutability and purge protection**.
- A **ReadOnly** lock blocks more than you'd expect: any `POST` such as `listKeys`, which breaks the portal's storage browser and some app settings. Use it sparingly.
- Removing a lock needs `Microsoft.Authorization/locks/delete` (Owner or User Access Administrator). Keep that out of pipeline identities so a pipeline can't unlock and delete in one run.

### 3.5 Remove the lock and the test objects
```bash
az lock delete -n lock-sc500-sec-nodelete -g $RG_SEC
az identity delete -g $RG_SEC -n id-sc500-locktest && echo "identity deleted"
az group update -n $RG_SEC --remove tags.lockTest -o none
az lock list -g $RG_SEC -o table      # empty
```

---

## Part 4: Microsoft cloud security benchmark in Defender for Cloud (10 min)

1. **Microsoft Defender for Cloud > Regulatory compliance.** **Microsoft cloud security benchmark** is shown by default (it's the **ASC Default** assignment from 0.3, free with foundational CSPM). If you completed Day 19, *Canada Federal PBMM* also appears.
2. Expand control domains and open a few controls. Map them to today's work:

| MCSB control | Today's evidence |
|---|---|
| **NS-2** Secure cloud services with network controls | storage/Key Vault/SQL public network access policies |
| **DP-3** Encrypt sensitive data in transit | secure transfer policy |
| **DP-8** Ensure security of key and certificate repository | Key Vault soft delete + purge protection |
| **LT-3** Enable logging for security investigation | Key Vault diagnostics (deployIfNotExists) |
| **AM-2** / **AM-4** (asset management: use only approved services, limit access) | allowed locations, required tags |
| **BR-1 / BR-2** Backup and recovery, protect backup data | Part 5 vault settings |

3. Select **Download report > Report standard: Microsoft cloud security benchmark > Format: CSV** for evidence.
4. Compare: MCSB is a broad, Microsoft-maintained **audit** baseline. Your initiative is a short, **opinionated** set you intend to switch to **Deny**. You need both: the benchmark measures posture, the custom initiative enforces your organization's non-negotiables.

---

## Part 5: Azure Backup security (25 min)

> If you kept a vault from your original Day 5, use it and skip 5.2. The lab says "deploy a vault only if its SKU view shows negligible lab cost": an empty Recovery Services vault and a Resource Guard cost nothing (you pay only per protected instance and backup storage), so this guide builds them and removes them again in Part 7.

### 5.1 The controls you'll review

| Control | What it stops | Lab setting | Production NCES |
|---|---|---|---|
| **Soft delete** | Deleted backup data is kept 14–180 days and can be undeleted | **Enabled, 14 days** (default) | Enabled, 14+ days |
| **Always-on soft delete** | Turning soft delete off at all | **Do not enable** (irreversible) | Enable on production vaults |
| **Immutable vault** | Operations that would lose recovery points (reduce retention, delete points) | **Enabled, not locked** | Enabled, then **Locked** after validation |
| **Multi-user authorization (MUA) + Resource Guard** | A single compromised Backup admin disabling protections | Guard in `rg-sc500-sec-cc` | Guard in a **separate subscription/tenant** owned by security |
| **Protected (critical) operations** | Disable soft delete, remove MUA (always protected), disable immutability, reduce retention, stop protection with delete, change MARS passphrase | all ticked | all ticked |

### 5.2 Create the vault
**Portal search: Recovery Services vaults > + Create**

| Field | Value |
|---|---|
| Resource group | `rg-sc500-data-cc` |
| Vault name | `rsv-sc500-d05` |
| Region | **Canada Central** |
| Vault properties > Immutability | leave **off** here (you enable it in 5.3 so you see the lock warning) |
| Tags | `project=sc500-30d`, `owner=student`, `environment=lab` |

**Review + create:** confirm the page shows no fixed price, then **Create**.

### 5.3 Soft delete and immutability
1. Vault > **Properties > Security settings > Update**. Confirm **Enable soft delete** for cloud and hybrid workloads is ticked, retention **14 days**. Leave **Enable always-on soft delete** **unticked**. **Update.**
2. Vault > **Properties > Immutable vault > Settings**. Tick **Enable vault immutability**, choose **Enable based on backup policy**, read the lock warning, and **do not** tick the lock option. **Apply.**

```bash
source ~/d05.env
az backup vault show -g $RG_DATA -n rsv-sc500-d05 --query "properties.securitySettings" -o jsonc
```

Expected: `softDeleteSettings.softDeleteState: "Enabled"`, retention `14`, `immutabilitySettings.state: "Unlocked"`. **Unlocked** means reversible. **Locked** would make it permanent.

### 5.4 Resource Guard
**Portal search: Resource Guards > + Create**

| Field | Value |
|---|---|
| Resource group | `rg-sc500-sec-cc` (the security team's group, not the backup team's) |
| Name | `rg-guard-sc500-d05` |
| Location | **Canada Central** (must match the vault's region) |
| Description | `Request Backup MUA Operator via PIM from security.operator` |
| Protected operations tab | leave **every** Recovery Services vault operation ticked |

**Review + Create.**

### 5.5 Roles: who is the backup admin?
In a single-subscription lab your account is **Owner**, which includes Contributor on the guard, so MUA can't stop **you**. To see MUA work, play the backup admin as `platform.operator`:

```bash
source ~/d05.env
PO=$(az ad user show --id $PLATFORM_UPN --query id -o tsv)
VAULT_ID=$(az backup vault show -g $RG_DATA -n rsv-sc500-d05 --query id -o tsv)
GUARD_ID=$(az resource show -g $RG_SEC -n rg-guard-sc500-d05 --resource-type Microsoft.DataProtection/resourceGuards --query id -o tsv)
az role assignment create --assignee $PO --role "Backup Contributor" --scope $VAULT_ID -o none
az role assignment create --assignee $PO --role "Reader" --scope $GUARD_ID -o none
az role assignment list --assignee $PO --all --query "[].{role:roleDefinitionName, scope:scope}" -o table
```

`platform.operator` must **not** have Contributor, Backup MUA Admin or Backup MUA Operator on the guard. If Day 3 made them PIM-eligible for Contributor on `rg-sc500-sec-cc`, don't activate it during this test.

### 5.6 Turn on MUA (as your admin)
Vault > **Properties > Multi-User Authorization > Update**. Tick **Protect with Resource Guard**, select **Select Resource Guard**, choose `rg-guard-sc500-d05` (or paste `$GUARD_ID`), **Save**.

### 5.7 Prove MUA blocks a single admin
InPrivate as `platform.operator` > `rsv-sc500-d05` > **Properties**:

1. **Immutable vault > Settings**, untick **Enable vault immutability**, **Apply**.
2. **Security settings > Update**, untick **Enable soft delete**, **Update**.

Both must fail with an error that you lack permission on the Resource Guard. Screenshot both. In production, `platform.operator` would request the **Backup MUA Operator** role on the guard through PIM, with approval by security, time-boxed to the change window.

---

## Part 6: Failure test matrix

| # | Test | Expected | Actual | Pass/fail |
|---|---|---|---|---|
| 1 | Public IP without tags in the test RG | `RequestDisallowedByPolicy` | | |
| 2 | Public IP with an expired `ExceptionExpiry` | Denied | | |
| 3 | Public IP with a bad date format | Denied | | |
| 4 | Public IP with `ExceptionApproved=true` + future expiry | Created (then deleted) | | |
| 5 | Delete a resource in `rg-sc500-sec-cc` while locked | `ScopeLocked` | | |
| 6 | Update the locked RG (tag) | Succeeds | | |
| 7 | Baseline assignment: any resource changed or blocked? | No: Audit only, compliance results only | | |
| 8 | DINE remediation on the Day 10 vault | Diagnostic setting to `law-sc500-sec-cc`, or already compliant | | |
| 9 | `platform.operator` disables immutability / soft delete | Blocked by Resource Guard | | |
| 10 | Vault immutability state | `Unlocked` (never `Locked`) | | |

---

## Part 7: Teardown and cost check

**Remove the session's burst objects.** Keep the baseline initiative and its audit assignment (free, and Days 19–30 compliance views benefit from it).

```bash
source ~/d05.env
PO=$(az ad user show --id $PLATFORM_UPN --query id -o tsv)
VAULT_ID=$(az backup vault show -g $RG_DATA -n rsv-sc500-d05 --query id -o tsv)
GUARD_ID=$(az resource show -g $RG_SEC -n rg-guard-sc500-d05 --resource-type Microsoft.DataProtection/resourceGuards --query id -o tsv)
# 1. Test RG and its deny assignment (no public IP should remain)
az network public-ip list -g $RG_TEST -o table
for A in $(az policy assignment list -g $RG_TEST --query "[].name" -o tsv); do az policy assignment delete -n $A -g $RG_TEST; done
az group delete -n $RG_TEST --yes

# 2. Backup lab objects (skip if you are keeping a vault from your original Day 5)
#    Your Owner role satisfies the Resource Guard check, so you can remove MUA yourself.
az backup vault resource-guard-mapping delete -g $RG_DATA -n rsv-sc500-d05
az role assignment delete --assignee $PO --role "Backup Contributor" --scope $VAULT_ID
az role assignment delete --assignee $PO --role "Reader" --scope $GUARD_ID
```

Then in the portal: vault > **Properties > Immutable vault > Settings**, untick **Enable vault immutability**, **Apply** (possible because it's **Unlocked**). Then:

```bash
az backup vault delete -g $RG_DATA -n rsv-sc500-d05 --yes
az resource delete --ids $GUARD_ID

# 3. Proof
az group exists -n $RG_TEST                                                                  # false
az backup vault list --query "[?name=='rsv-sc500-d05']" -o tsv                               # empty
az resource list --resource-type Microsoft.DataProtection/resourceGuards --query "[?name=='rg-guard-sc500-d05']" -o tsv   # empty
az lock list --query "[?name=='lock-sc500-sec-nodelete']" -o tsv                              # empty
az network public-ip list --query "[?starts_with(name,'pip-d05')]" -o tsv                     # empty
```

**Keeps:** `NCES POC Security Baseline` + its audit assignment and managed identity, the three custom definitions, the Key Vault diagnostic setting. Day 30 removes lab Policy assignments before deleting resource groups (`labs/day-30-capstone-teardown.md` step 2).

Rerun the cost checkpoint. Expected change today: under US$0.05.

---

## Part 8: Bicep replay

### 8.0 IaC is not automatically secure (the "required explanation")
Bicep makes a deployment **repeatable and reviewable**. It doesn't make it **compliant**. Azure Policy evaluates the **request ARM receives**, whatever tool sent it: portal, CLI, Bicep or Terraform. So:
- A Bicep file that creates a public IP without exception tags is denied exactly like the CLI in 2.3.
- `what-if` shows **what would change**. It isn't a policy check. `az deployment ... validate` runs the preflight that also surfaces Policy **deny**.
- Pipeline identity permissions still matter: a pipeline running as Owner can delete a policy assignment and then deploy anything. Give pipelines Contributor at the narrowest scope, and keep policy and lock management in a separate, more restricted pipeline.

### 8.1 What the replay builds
[`IaC/day-05-governance-iac/`](../../IaC/day-05-governance-iac) at **subscription scope**, isolated in its own resource group so it never touches Days 1–30:

| Resource | Name | Default |
|---|---|---|
| Resource group | `rg-sc500-gov-bicep-cc` | always |
| 3 custom policy definitions (loaded from `policies/*.json`, the same files as 1.1) | `nces-bicep-*` | always |
| Initiative | `nces-bicep-poc-security-baseline` | always |
| Initiative assignment (Audit, system-assigned identity) | scope = replay RG only | always |
| DINE identity roles | Monitoring Contributor + Log Analytics Contributor on the **replay RG**, Log Analytics Contributor on the **workspace only** | when `logAnalyticsWorkspaceId` is set |
| Public IP deny assignment | scope = replay RG | always |
| Recovery Services vault (Unlocked immutability) + Resource Guard | `rsv-sc500-bicep-*`, `rg-guard-sc500-bicep-*` | `deployBackup = false` |
| Exception public IP | `pip-sc500-d05-exception` | `deployExceptionPublicIp = false` |
| CanNotDelete lock | `lock-sc500-gov-bicep-nodelete` | `deployLock = false` |

The remediation identity is the improvement on the portal build: scoped to one RG plus one workspace, instead of the whole subscription.

### 8.2 Validate and what-if (free)
```bash
source ~/d05.env
cd ~/SC-500/IaC/day-05-governance-iac
az bicep upgrade
az bicep build --file main.bicep && az bicep lint --file main.bicep
sed -i "s|^param logAnalyticsWorkspaceId = ''|param logAnalyticsWorkspaceId = '$LAW_ID'|" main.bicepparam
az deployment sub what-if -l $LOC -f main.bicep -p main.bicepparam
```

What-if should list only creates: one RG, three policy definitions, one initiative, two assignments, three role assignments. Nothing existing is modified or deleted. Screenshot it.

### 8.3 Deploy the free baseline, then test it
```bash
az deployment sub create -l $LOC -n day05-bicep -f main.bicep -p main.bicepparam --query properties.outputs -o jsonc
sleep 300   # let the new deny assignment take effect
az network public-ip create -g rg-sc500-gov-bicep-cc -n pip-d05-bicep-denied --sku Standard -o none   # expect RequestDisallowedByPolicy
```

Now recreate one low-cost resource through Bicep: switch on the free backup module (or the few-minutes exception IP) and run what-if before the deployment:

```bash
az deployment sub what-if -l $LOC -f main.bicep -p main.bicepparam -p deployBackup=true
az deployment sub create  -l $LOC -n day05-bicep -f main.bicep -p main.bicepparam -p deployBackup=true -o none
az backup vault list -g rg-sc500-gov-bicep-cc --query "[].{name:name, immutability:properties.securitySettings.immutabilitySettings.state, softDelete:properties.securitySettings.softDeleteSettings.softDeleteState}" -o table

# optional: the policy-compliant public IP, deployed and deleted within minutes
az deployment sub create -l $LOC -n day05-bicep -f main.bicep -p main.bicepparam -p deployBackup=true deployExceptionPublicIp=true exceptionExpiry=$(date -d '+7 days' +%F) -o none
az network public-ip delete -g rg-sc500-gov-bicep-cc -n pip-sc500-d05-exception
```

Lock test as code: deploy once with `-p deployLock=true`, try `az group delete -n rg-sc500-gov-bicep-cc --yes` (fails `ScopeLocked`), then remove it: `az lock delete -n lock-sc500-gov-bicep-nodelete -g rg-sc500-gov-bicep-cc`.

### 8.4 Teardown of the replay
```bash
RG=rg-sc500-gov-bicep-cc
az lock list -g $RG --query "[].name" -o tsv | xargs -r -I{} az lock delete -n {} -g $RG
V=$(az backup vault list -g $RG --query "[0].name" -o tsv)
[ -n "$V" ] && az backup vault update -g $RG -n $V --immutability-state Disabled -o none && az backup vault delete -g $RG -n $V --yes
for A in nces-bicep-baseline-audit nces-bicep-deny-public-ip; do az policy assignment delete -n $A -g $RG; done
az group delete -n $RG --yes
az policy set-definition delete -n nces-bicep-poc-security-baseline
for D in allowed-locations-ai-exception require-tags deny-public-ip-without-exception; do az policy definition delete -n nces-bicep-$D; done
# Remove the workspace role the DINE identity got (role assignments of a deleted identity show as "Unknown")
az role assignment list --scope $LAW_ID --query "[?principalType=='ServicePrincipal' && roleDefinitionName=='Log Analytics Contributor'].{id:id, principal:principalId}" -o table
```

Delete the workspace role assignment whose principal no longer exists (`az role assignment delete --ids <id>`). If `az backup vault update --immutability-state` isn't recognized by your CLI version, disable immutability in the portal as in Part 7. Finally, `az group exists -n rg-sc500-gov-bicep-cc` should print `false`.

---

## Part 9: Production notes

**Policy as code at scale (the "200 future subscriptions" requirement)**
- Assign at a **management group**, not subscriptions, so new subscriptions inherit the baseline on day one. Store definitions, initiatives and assignments in Git and deploy them from a pipeline (Bicep like Part 8, or **Enterprise Policy as Code (EPAC)** / the Azure Landing Zones policy set).
- Lifecycle per control: **Audit (or DoNotEnforce) for 2–4 weeks > review non-compliance with owners > exemptions for the justified ones > Deny**. Switch with the single initiative `effect` parameter.
- **Exemptions, not tags**, for exceptions: category Waiver or Mitigated, `expiresOn` at most 90 days, granted only by the security team, and reviewed monthly.
- DINE and Modify identities: use a **user-assigned** identity per initiative, with only the roles the definitions declare, at the narrowest scope. Track them like any privileged service principal.
- Shift left as well as right: run `bicep lint`, **PSRule for Azure** or Checkov in pull requests, so developers see the policy result before ARM denies it.

**Locks and backup**
- Put `CanNotDelete` locks on shared platform RGs (hub network, DNS zones, Log Analytics, Key Vaults). Grant lock removal only through PIM.
- Back up anything stateful with a vault that has **immutability locked**, **always-on soft delete**, and **MUA** with the Resource Guard in a **separate subscription or tenant** that backup admins can't administer. Require PIM + approval for **Backup MUA Operator**.
- Test a restore every quarter. A backup you've never restored isn't a control.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| Public IP created although the deny assignment exists | Assignment not effective yet (can take up to 30 min) or assigned to the wrong RG | Wait; `az policy assignment list -g $RG_TEST` |
| `InvalidPolicyParameters` when assigning the initiative | A built-in definition's parameter isn't called `effect` | 0.4 preflight; set that definition's own parameter on the **Policy parameters** tab |
| Compliance shows **Not started** | First evaluation pending | `az policy state trigger-scan`, wait 10–30 min |
| Remediation task fails `AuthorizationFailed` | Roles for the assignment identity not propagated, or removed | Wait 10 min; re-check 1.5 role list |
| Remediation touched 0 resources | Vault already had a matching diagnostic setting | Expected: record as compliant |
| `ScopeLocked` during Part 7 | Lock from Part 3 or 8.3 still present | `az lock list`, delete it |
| Vault delete fails "soft-deleted items" or "immutability" | Immutability still enabled, or MUA still attached | Disable MUA mapping, then immutability (Unlocked), then delete |
| `platform.operator` *can* disable soft delete | They hold Contributor/Owner on the guard (directly, through PIM, or at subscription scope) | Remove it; MUA only stops users without guard rights |

---

## Evidence checklist

Copy [`templates/evidence-log.md`](../../templates/evidence-log.md) to `labs/completed/day-5.md` and attach:

- [ ] Cost checkpoint at start and end
- [ ] Exported initiative and the three custom policy JSON files (1.6)
- [ ] Assignment scope + parameters (effect = Audit), and the compliance summary per policy
- [ ] Managed identity role list (remediation permissions) and the remediation task result
- [ ] Three `RequestDisallowedByPolicy` outputs, the approved exception create + delete, and the activity log rows
- [ ] `DR-005` exception decision record (tag exception vs exemption)
- [ ] Lock: tag update succeeded, `ScopeLocked` on delete, lock removed
- [ ] MCSB regulatory compliance screenshot + CSV
- [ ] Vault security settings (soft delete 14 days, immutability Unlocked), MUA enabled, two MUA denials for `platform.operator`
- [ ] Bicep what-if output and the backup vault created by Bicep
- [ ] Teardown proof (Part 7 and 8.4)

Redact subscription and tenant IDs and any public IP address.

---

## Sources

- [Azure Policy overview](https://learn.microsoft.com/azure/governance/policy/overview) · [Effects](https://learn.microsoft.com/azure/governance/policy/concepts/effect-basics) · [Policy rule structure (utcNow, conditions)](https://learn.microsoft.com/azure/governance/policy/concepts/definition-structure-policy-rule)
- [Initiative definition structure](https://learn.microsoft.com/azure/governance/policy/concepts/initiative-definition-structure) · [Assignment structure (enforcementMode)](https://learn.microsoft.com/azure/governance/policy/concepts/assignment-structure) · [Exemptions](https://learn.microsoft.com/azure/governance/policy/concepts/exemption-structure)
- [Remediate non-compliant resources](https://learn.microsoft.com/azure/governance/policy/how-to/remediate-resources) · [Get compliance data](https://learn.microsoft.com/azure/governance/policy/how-to/get-compliance-data)
- [Key Vault built-in policies](https://learn.microsoft.com/azure/key-vault/policy-reference) · [Storage built-in policies](https://learn.microsoft.com/azure/storage/common/policy-reference) · [Azure SQL built-in policies](https://learn.microsoft.com/azure/azure-sql/database/policy-reference)
- [Resource locks](https://learn.microsoft.com/azure/azure-resource-manager/management/lock-resources)
- [Microsoft cloud security benchmark](https://learn.microsoft.com/security/benchmark/azure/overview) · [Regulatory compliance in Defender for Cloud](https://learn.microsoft.com/azure/defender-for-cloud/regulatory-compliance-dashboard)
- [Azure Backup security overview](https://learn.microsoft.com/azure/backup/security-overview) · [Soft delete](https://learn.microsoft.com/azure/backup/backup-azure-enhanced-soft-delete-about) · [Immutable vault](https://learn.microsoft.com/azure/backup/backup-azure-immutable-vault-how-to-manage) · [Multi-user authorization](https://learn.microsoft.com/azure/backup/multi-user-authorization) · [Backup pricing](https://azure.microsoft.com/pricing/details/backup/)
- [Bicep what-if](https://learn.microsoft.com/azure/azure-resource-manager/bicep/deploy-what-if) · [Policy definitions in Bicep](https://learn.microsoft.com/azure/templates/microsoft.authorization/policydefinitions)
