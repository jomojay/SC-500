# Day 20 Guided Lab: Defender workload protection plans (Storage malware test + sample alerts)

> Companion to [`labs/day-20-defender-workload-plans.md`](../day-20-defender-workload-plans.md). Every objective in that lab is covered here as click-by-click portal steps, verification commands, a Bicep replay and a teardown.
> Checked against Microsoft Learn on **2026-12-05**. Portal labels drift over time. If a label differs, search the blade for the setting name used here.

| | |
|---|---|
| **Time** | About 2 hours |
| **Region** | Canada Central (`canadacentral`) for the test storage account. Plans are subscription settings. |
| **Estimated cost** | **About US$0.10 to US$1** (details in [Budget](#budget-and-cost-estimate)). Plan cap: **US$3**. |
| **Biggest risk** | Turning on **Defender for Storage at subscription level**. That covers every storage account (about US$10 each per month), not just the test one. Today you enable it on **one account only**. |

---

## Contents

0. [Prep and cost guard (15 min)](#part-0-prep-and-cost-guard-15-min)
1. [Plan inventory and workload matrix (20 min)](#part-1-plan-inventory-and-workload-matrix-20-min)
2. [Defender for Storage real test: EICAR malware scan (35 min)](#part-2-defender-for-storage-real-test-eicar-malware-scan-35-min)
3. [Key Vault, Resource Manager, SQL and DNS: sample alerts (25 min)](#part-3-key-vault-resource-manager-sql-and-dns-sample-alerts-25-min)
4. [Trace each alert end to end (15 min)](#part-4-trace-each-alert-end-to-end-15-min)
5. [AI Services, APIs and App Service: confirm "not yet" (5 min)](#part-5-ai-services-apis-and-app-service-confirm-not-yet-5-min)
6. [Sensitive data: discovery vs threat detection (5 min)](#part-6-sensitive-data-discovery-vs-threat-detection-5-min)
7. [Required explanation: three capability layers](#part-7-required-explanation-three-capability-layers)
8. [Failure test matrix](#part-8-failure-test-matrix)
9. [Teardown and cost check](#part-9-teardown-and-cost-check)
10. [Bicep replay](#part-10-bicep-replay)
11. [Production notes](#part-11-production-notes)
12. [Troubleshooting](#troubleshooting) and [evidence checklist](#evidence-checklist)

---

## Objective map

| Lab objective (from `day-20-defender-workload-plans.md`) | Where it is done | Evidence |
|---|---|---|
| Record each plan's status, trial, coverage, components, estimate | 1.1 to 1.2 | Plan inventory table + pricing query output |
| Map Servers, App Service, SQL, Storage, Key Vault, ARM, DNS, Containers, APIs, AI | 1.3 | Workload protection matrix |
| Enable only plans needed for existing resources, keep a teardown list | 1.4, Part 9 | Teardown list |
| Storage: resource-scope plan, malware scanning with a small cap | 2.1 to 2.3 | Defender settings screenshot, `defenderForStorageSettings` output |
| EICAR upload, blob tag, alert, remediation, delete the object | 2.4 to 2.7 | Tag `Malicious`, alert details, deletion proof |
| Disable malware scanning right after validation | 2.8 | Settings show scanning off |
| Sample alerts for Key Vault, SQL, Resource Manager, DNS | Part 3 | Sample alerts in the list |
| Trace alerts: evidence, resource, attack stage, response, Sentinel path | Part 4 | Alert trace table + KQL |
| Defender for AI Services only when Foundry exists (Days 21–26) | Part 5 | Plan shows Off with a note |
| Sensitive-data discovery vs runtime threat protection | Part 6 | Comparison table |
| Required explanation: CSPM vs Defender CSPM vs workload protection | Part 7 | Written paragraph |
| Disable the malware add-on, keep only trials that feed later days | Part 9 | Final pricing query |

---

## Budget and cost estimate

Plan prices below are list prices as published in late 2026. Check the figure next to each plan in **Environment settings > Defender plans** before enabling.

| Item | Price used | Lab usage | Estimate |
|---|---|---|---:|
| Defender for Storage, **resource level** on 1 test account | about US$10 per account per month, billed hourly. A 30-day trial applies the first time the plan is enabled on a subscription. | 2–24 hours | US$0.03 to US$0.33 |
| Malware scanning (on upload) | about **US$0.15 per GB scanned**, billed from the first GB **even during a trial**. Cap set to 10 GB. | One 68-byte EICAR file | < US$0.01 |
| Storage account (LRS) + blob index tags + Event Grid events | Fractions of a cent | tiny | < US$0.01 |
| Defender for Key Vault (per-vault plan) | about US$0.25 per vault per month | 1 day | < US$0.01 |
| Defender for Resource Manager (per-subscription plan) | about US$5 per subscription per month | 1 day | US$0 (trial) / US$0.17 |
| Defender for Azure SQL | about US$15 per server per month | 1 day, only if the Day 11 server still exists | US$0 (trial) / US$0.50 |
| Defender for DNS | **Cannot be newly enabled** (blocked since 2026-07). DNS detections come with Defender for Servers Plan 2. | none | US$0 |
| Continuous export of alerts to `law-sc500-sec-cc` | Within the 5 GB/month free allowance | KB | US$0 |
| **Total** | | | **about US$0.10 (trials) to US$1 (no trials)** |

**Rules for this lab**

1. Never set **Storage** to On at subscription level today. Use the storage account's own Defender blade.
2. Run the trial check in 0.3 first. A plan that shows `PT0S` bills from the minute you turn it on.
3. Switch malware scanning off as soon as the EICAR result is recorded (2.8).

---

## Architecture you will build

```mermaid
flowchart LR
    CS["Cloud Shell<br/>(Entra login, no keys)"] -->|"upload eicar.txt"| ST["stsc500d20SUFFIX<br/>shared key OFF, public blob OFF<br/>soft delete 1 day"]
    ST -->|"on-upload scan"| DFS["Defender for Storage<br/>(resource level)<br/>malware scanning, cap 10 GB"]
    DFS -->|"blob index tag<br/>scan result = Malicious"| ST
    DFS -->|"security alert"| MDC["Defender for Cloud<br/>Security alerts"]
    SA["Sample alerts<br/>Key Vault / ARM / SQL"] --> MDC
    MDC -->|"continuous export"| LAW["law-sc500-sec-cc<br/>SecurityAlert table"]
    MDC -->|"Defender XDR connector (Day 28)"| SEN["Microsoft Sentinel"]
    MDC -->|"email (Day 19 contact)"| MAIL["Lab mailbox"]
```

---

## Part 0: Prep and cost guard (15 min)

### 0.1 Cost checkpoint
Open **Cost Management > Cost analysis > Daily costs** and fill in the checkpoint block ([format](../../docs/cost-control.md#daily-cost-checkpoint)). Check the Defender CSPM state you chose on Day 19.

### 0.2 Cloud Shell variables
```bash
cat > ~/d20.env <<'EOF'
export SUB_ID=$(az account show --query id -o tsv)
export LOC=canadacentral
export RG_SEC=rg-sc500-sec-cc
export LAW=law-sc500-sec-cc
export SUFFIX=CHANGE_ME            # 6 lowercase letters/digits (openssl rand -hex 3)
export ST=stsc500d20$SUFFIX
export ME=$(az ad signed-in-user show --query id -o tsv)
EOF
nano ~/d20.env
source ~/d20.env
az extension add --name resource-graph --only-show-errors
```

### 0.3 Trial check (before turning anything on)
```bash
az graph query -q "securityresources
| where type == 'microsoft.security/pricings'
| project plan=name, tier=tostring(properties.pricingTier), subPlan=tostring(properties.subPlan),
          trialLeft=tostring(properties.freeTrialRemainingTime), deprecated=tostring(properties.deprecated)
| order by plan asc" -o table
```
Copy the output into your evidence. It is your "before" picture and your teardown reference.

---

## Part 1: Plan inventory and workload matrix (20 min)

### 1.1 Read the plans page
**Defender for Cloud > Management > Environment settings > your subscription > Defender plans**. For each row record: **Status**, **trial icon** (hover for remaining days), **Resource quantity** (covered resources), **Monitoring coverage / Settings** (components), and the **Pricing** column.

### 1.2 Count what each plan would cover
```bash
az graph query -q "resources
| where type in~ ('microsoft.compute/virtualmachines','microsoft.hybridcompute/machines','microsoft.web/sites','microsoft.web/serverfarms',
  'microsoft.sql/servers','microsoft.storage/storageaccounts','microsoft.keyvault/vaults','microsoft.containerservice/managedclusters',
  'microsoft.containerregistry/registries','microsoft.apimanagement/service','microsoft.cognitiveservices/accounts',
  'microsoft.dbforpostgresql/flexibleservers','microsoft.documentdb/databaseaccounts')
| summarize count() by type
| order by type asc" -o table

# App Service tier matters: Defender for App Service does not protect Free/Shared plans
az graph query -q "resources | where type =~ 'microsoft.web/serverfarms' | project name, sku=tostring(sku.name), tier=tostring(sku.tier)" -o table
```

### 1.3 Workload protection matrix (evidence)

Fill in the **Today** and **Count** columns from 1.1 and 1.2. The **Decision** column is the recommended answer for this lab.

| Plan (API name) | Protects | Count | Today | Decision for Day 20 | Day it matters |
|---|---|---|---|---|---|
| Servers (`VirtualMachines`) P1/P2 | VMs, Arc machines; P2 adds MDVM premium, FIM, JIT, **DNS detections** | | | **Off** if no VM exists (Day 14 VM deleted on Day 15) | 15 |
| App Service (`AppServices`) | Basic tier and higher | | | **Off**: the Day 13 app is F1 Free, which the plan does not cover | 13 |
| Databases: Azure SQL (`SqlServers`) | Azure SQL servers | | | **On for the sample alert** if the Day 11 server exists and the trial is unused; otherwise skip | 11 |
| Storage (`StorageAccounts`) | Activity anomalies, malware scanning, sensitive-data threat detection | | | **Resource level on 1 test account only** (Part 2) | 20 |
| Key Vault (`KeyVaults`, `PerKeyVault`) | Unusual access, suspicious IPs | | | **On** (cheap) for the sample alert | 10 |
| Resource Manager (`Arm`, `PerSubscription`) | Control-plane anomalies, suspicious tooling | | | **On** for the sample alert, then decide in Part 9 | 29 |
| DNS (`Dns`) | DNS-layer threats | n/a | | **Cannot enable**: deprecated. Covered by Servers P2 | 15 |
| Containers (`Containers`) | AKS, ACR, runtime sensor | | | Keep as Day 18 left it (cluster stopped) | 16–18 |
| APIs (`Api`) | APIM-published APIs | | | **Off** until APIM exists | 25 |
| AI Services (`AI`) | Foundry / Azure OpenAI prompts and responses | | | **Off** until the Foundry resource exists | 21–26 |
| Defender CSPM (`CloudPosture`) | Posture (not runtime) | | | As decided on Day 19 | 19, 26 |

### 1.4 Teardown list (start it now, tick it in Part 9)
```
[ ] Malware scanning off on stsc500d20SUFFIX
[ ] Defender for Storage off on stsc500d20SUFFIX (or account deleted)
[ ] Key Vault plan: off, or kept (reason + trial end date)
[ ] Resource Manager plan: off, or kept (reason + trial end date)
[ ] SQL plan: off, or back to the Day 11 state
[ ] Day 30: every paid plan Free
```

---

## Part 2: Defender for Storage real test: EICAR malware scan (35 min)

### 2.1 Create a dedicated test account
**Storage accounts > + Create**

| Tab | Setting | Value |
|---|---|---|
| Basics | Resource group | `rg-sc500-sec-cc` |
| | Name | `stsc500d20SUFFIX` |
| | Region | Canada Central |
| | Primary service | Azure Blob Storage or Azure Data Lake Storage Gen 2 |
| | Performance / Redundancy | Standard / **LRS** |
| Advanced | Require secure transfer | On |
| | Allow enabling anonymous access on individual containers | **Off** |
| | Enable storage account key access | **Off** |
| | Default to Microsoft Entra authorization in the Azure portal | **On** |
| | Minimum TLS version | 1.2 |
| | Hierarchical namespace | **Off** (blob index tags, which carry the scan result, are not supported with ADLS Gen2) |
| Networking | Network access | Enable public access from all networks (lab only: Cloud Shell must reach it) |
| Data protection | Enable soft delete for blobs | **On**, 1 day |
| | Enable soft delete for containers | On, 1 day |
| Encryption | Defaults | |

**Review + create > Create.** Then create the container: **Data storage > Containers > + Container**, name `malware-test`, anonymous access **Private**.

Give yourself data access on this account only (needed because key access is off, and **Owner** is required to read blob index tags):
```bash
source ~/d20.env
ST_ID=$(az storage account show -g $RG_SEC -n $ST --query id -o tsv)
az role assignment create --assignee-object-id $ME --assignee-principal-type User \
  --role "Storage Blob Data Owner" --scope $ST_ID
```

### 2.2 Enable Defender for Storage on this account only
1. Open the storage account > **Security + networking > Microsoft Defender for Cloud**.
2. Select **Enable Defender for Storage** (if it says *enabled at subscription level*, stop and check 0.3: someone switched on the subscription plan).
3. Open **Settings** on the same blade and set:

| Setting | Value | Why |
|---|---|---|
| Defender for Storage | **On** | Activity monitoring for this account |
| On-upload malware scanning | **On** | The test |
| Limit GB scanned per month | **Enabled**, **10 GB** | A mistake costs at most about US$1.50 |
| Sensitive data threat detection | Off | Not needed today (Part 6 explains it) |
| Soft delete malicious blobs (automated remediation) | **On** | Shows the GA (2026-03) automated response. Needs blob soft delete, which you set in 2.1 |
| Send scan results to Event Grid | Off | Production hook for quarantine automation (Part 11) |
| Override subscription-level settings | **On** | Keeps this account independent of the subscription plan |

4. **Save.**

### 2.3 Verify the resource-level setting
```bash
az rest --method get \
  --url "https://management.azure.com$ST_ID/providers/Microsoft.Security/defenderForStorageSettings/current?api-version=2025-06-01" \
  --query "{enabled:properties.isEnabled, override:properties.overrideSubscriptionLevelSettings, malware:properties.malwareScanning.onUpload, sdd:properties.sensitiveDataDiscovery.isEnabled}" -o jsonc

# Subscription plan must still be Free
az security pricing show -n StorageAccounts --query pricingTier -o tsv
```
Expected: `enabled: true`, `override: true`, `malware.isEnabled: true`, `capGBPerMonth: 10`, and the subscription plan `Free`.

### 2.4 Optional but recommended: export alerts to the security workspace
**Defender for Cloud > Environment settings > subscription > Continuous export > Log Analytics workspace** tab:
- **Export enabled**: On
- **Exported data types**: **Security alerts** (all severities). Leave recommendations off to keep the volume tiny.
- **Export frequency**: Streaming updates
- **Target**: `rg-sc500-sec-cc` / `law-sc500-sec-cc`
- **Save**

Alerts then land in the `SecurityAlert` table. Day 28 Sentinel reuses this workspace.

### 2.5 Upload the EICAR test file (Cloud Shell, no local antivirus to fight)
The EICAR string is a harmless industry-standard antivirus test pattern. Do not use real malware.

```bash
source ~/d20.env
printf '%s' 'X5O!P%@AP[4\PZX54(P^)7CC)7}$EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*' > eicar.txt
printf 'synthetic clean file for NCES lab\n' > clean.txt
az storage blob upload --auth-mode login --account-name $ST -c malware-test -f clean.txt -n clean.txt --overwrite
az storage blob upload --auth-mode login --account-name $ST -c malware-test -f eicar.txt -n eicar.txt --overwrite
date -u +"Uploaded at %H:%M:%S UTC"
rm eicar.txt
```

### 2.6 Read the scan result (blob index tags)
Results usually appear within a minute or two.
```bash
for b in clean.txt eicar.txt; do
  echo "== $b"; az storage blob tag list --auth-mode login --account-name $ST -c malware-test -n $b -o jsonc
done
```
Expected:

| Blob | `Malware Scanning scan result` tag | Scan time tag |
|---|---|---|
| `clean.txt` | `No threats found` | a timestamp |
| `eicar.txt` | `Malicious` | a timestamp |

Tag key casing has changed between releases (`Malware Scanning` vs `Malware scanning`). Match on the value, not the exact key.

Portal view: **Containers > malware-test > eicar.txt > Blob index tags**. If **Soft delete malicious blobs** is on, `eicar.txt` may already be gone from the default list. Select **Show deleted blobs** to see it in the soft-deleted state. That is the automated remediation working.

### 2.7 Alert and remediation
1. **Defender for Cloud > General > Security alerts**. Filter **Resource = stsc500d20SUFFIX**. Within about 5–15 minutes you see **Malicious file uploaded to storage account** (severity High).
2. Open it > **View full details**. Record: the blob URL, the malware name (EICAR test signature), the **MITRE ATT&CK tactic**, the uploader's identity and IP, and the **Take action** tab (*Mitigate the threat*, *Prevent future attacks*, *Trigger automated response*, *Suppress similar alerts*).
3. Remove the object for good (it is soft-deleted already if automated remediation ran; this makes it permanent once retention ends):
```bash
az storage blob delete --auth-mode login --account-name $ST -c malware-test -n eicar.txt 2>/dev/null || echo "already soft-deleted"
az storage blob list --auth-mode login --account-name $ST -c malware-test --include d \
  --query "[].{name:name, deleted:deleted}" -o table
```
4. Set the alert **Status** to **Resolved** with the comment *"EICAR lab test, Day 20"*.

### 2.8 Switch malware scanning off now
Storage account > **Microsoft Defender for Cloud > Settings** > **On-upload malware scanning = Off > Save**. Or:
```bash
az rest --method put \
  --url "https://management.azure.com$ST_ID/providers/Microsoft.Security/defenderForStorageSettings/current?api-version=2025-06-01" \
  --body '{"properties":{"isEnabled":true,"overrideSubscriptionLevelSettings":true,"malwareScanning":{"onUpload":{"isEnabled":false,"capGBPerMonth":10}},"sensitiveDataDiscovery":{"isEnabled":false}}}' \
  --query "properties.malwareScanning.onUpload.isEnabled"
```
Expected: `false`. Prove it: upload `clean.txt` again with a new name and confirm it gets **no** scan tag after 2 minutes.

---

## Part 3: Key Vault, Resource Manager, SQL and DNS: sample alerts (25 min)

Sample alerts are generated by Defender for Cloud itself. They exercise the alert pipeline (portal, email, export, Sentinel) without attacking anything. A plan must be **On** for its sample alerts to be offered.

### 3.1 Turn on the plans you need (trial check first)
**Environment settings > subscription > Defender plans**:

| Plan | Action | Notes |
|---|---|---|
| Key Vault | **On** (per-vault plan) | The per-transaction plan is deprecated and cannot be enabled |
| Resource Manager | **On** (per-subscription plan) | Same: the per-API-call plan is deprecated |
| Databases | **Select types > Azure SQL Databases = On** only if the Day 11 server exists | Leave the other database types Off |
| DNS | Not offered | Deprecated since 2026-07. Write it down as "covered by Servers P2" |

**Save.** CLI equivalent:
```bash
az security pricing create -n KeyVaults --tier standard --subplan PerKeyVault
az security pricing create -n Arm --tier standard --subplan PerSubscription
# az security pricing create -n SqlServers --tier standard      # only if the Day 11 SQL server exists
az security pricing list --query "value[?pricingTier=='Standard'].{plan:name, subPlan:subPlan, trialLeft:freeTrialRemainingTime}" -o table
```

### 3.2 Generate the sample alerts
1. **Defender for Cloud > Security alerts > Sample alerts** (top bar).
2. **Subscription**: yours. **Defender plans**: select **Key Vault**, **Resource Manager**, and **SQL** (if on). Storage can be added too if it is listed.
3. **Create sample alerts**. They appear within a few minutes, each marked **Sample alert** in the title.

REST alternative (same result, scriptable for CI smoke tests):
```bash
ASC_LOC=$(az rest --method get --url "https://management.azure.com/subscriptions/$SUB_ID/providers/Microsoft.Security/locations?api-version=2015-06-01-preview" --query "value[0].name" -o tsv)
az rest --method post \
  --url "https://management.azure.com/subscriptions/$SUB_ID/providers/Microsoft.Security/locations/$ASC_LOC/alerts/default/simulate?api-version=2022-01-01" \
  --body '{"properties":{"kind":"Bundles","bundles":["KeyVaults","ResourceManager","SqlServers"]}}'
```
Remove `SqlServers` from the bundle list if the SQL plan is off.

### 3.3 DNS
There is no sample for a plan you cannot enable. Record: *"Defender for DNS is deprecated for new enablement (2026-07). DNS-layer detections now come from Defender for Servers Plan 2 on protected machines, and from Defender for Containers for Kubernetes DNS (GA 2026-04). NCES has no running VM, so there is no DNS coverage today. Accepted for the POC."*

---

## Part 4: Trace each alert end to end (15 min)

Open each alert (the real Storage one and the samples) and fill in:

| Alert | Plan | Affected resource | Attack stage (MITRE tactic) | Key evidence in the alert | Recommended response | Sentinel path |
|---|---|---|---|---|---|---|
| Malicious file uploaded to storage account | Storage | stsc500d20SUFFIX | | blob URL, hash, uploader IP/identity | delete/quarantine blob, investigate uploader, rotate SAS if used | Defender XDR connector → incident |
| (Sample) Key Vault alert | Key Vault | | | | | |
| (Sample) Resource Manager alert | ARM | | | | | |
| (Sample) SQL alert | SQL | | | | | |

**Sentinel connector path (for Day 28):** in Sentinel, install the **Microsoft Defender XDR** solution and connect it. Defender for Cloud alerts flow into Defender XDR incidents and from there into Sentinel, so do not also turn on the older per-subscription *Microsoft Defender for Cloud* connector (that creates duplicate incidents). Continuous export (2.4) is the workspace-level copy for KQL.

```kusto
// Run in law-sc500-sec-cc > Logs (needs 2.4; allow 10-15 min)
SecurityAlert
| where TimeGenerated > ago(4h)
| project TimeGenerated, AlertName, AlertSeverity, Tactics = tostring(Tactics), CompromisedEntity, ProviderName, IsSample = AlertName has "Sample"
| order by TimeGenerated desc
```

```bash
# Same check without the workspace (Resource Graph)
az graph query -q "securityresources
| where type == 'microsoft.security/locations/alerts'
| where todatetime(properties.TimeGeneratedUtc) > ago(4h)
| project time=tostring(properties.TimeGeneratedUtc), alert=tostring(properties.AlertDisplayName),
          severity=tostring(properties.Severity), resource=tostring(properties.CompromisedEntity), status=tostring(properties.Status)
| order by time desc" -o table
```

Finally, select the sample alerts and set **Status = Resolved** (comment *"Sample, Day 20"*), so they do not pollute later days.

---

## Part 5: AI Services, APIs and App Service: confirm "not yet" (5 min)

- **AI Services**: confirm the row is **Off**. Write: *"Enabled on Day 26 when the Foundry resource from Day 21 exists. It bills per 1K tokens analysed, and the trial covers a usage limit; enabling it on an empty subscription protects nothing."*
- **APIs**: **Off** until APIM exists on Day 25.
- **App Service**: **Off**. The Day 13 Web App runs on **F1 Free**, which Defender for App Service does not cover. For production App Service on Basic or higher, this plan detects things like dangling DNS, suspicious process execution and web-shell uploads.

---

## Part 6: Sensitive data: discovery vs threat detection (5 min)

| | Sensitive data **discovery** | Sensitive data **threat detection** |
|---|---|---|
| Plan | Defender CSPM (Day 19) | Defender for Storage |
| What it does | Scans samples of data to classify accounts/containers (credit card, SSN and similar info types, or Purview labels) | Raises alert severity and context when a threat hits a container already classified as sensitive |
| Output | Data-sensitivity insights, attack-path targets, Cloud Security Explorer filters | Higher-priority Storage alerts (for example, a sensitive container made public) |
| Timing | First scan within 24 h, then every 7 days | Depends on discovery results |
| Cost | Included in Defender CSPM | No additional cost on top of Defender for Storage |
| In this lab | Synthetic data, so expect few or no classifications | Off today |

Microsoft's own test for threat detection makes a container **public**. Your account blocks anonymous access by design, so skip that test and record why.

---

## Part 7: Required explanation: three capability layers

Write this in your own words in the evidence log. A model answer:

> **Foundational CSPM** (free) tells us what is misconfigured: Secure Score, recommendations and the MCSB. **Defender CSPM** (paid) tells us which misconfigurations matter most: attack paths, internet exposure, sensitive data and identity risk on one graph. **Workload protection plans** (Storage, Key Vault, SQL, Resource Manager, Servers, Containers, AI) detect attacks happening now and raise alerts. They are separate purchases. A high Secure Score does not mean any runtime detection is on, and turning on a Defender plan does not fix a vulnerable configuration. Today's EICAR upload was caught by Defender for Storage even though the account's posture was clean. A public, shared-key account would still be public with the plan on.

---

## Part 8: Failure test matrix

| # | Test | Command / place | Expected | Actual |
|---|---|---|---|---|
| 1 | Subscription Storage plan untouched | 2.3 `az security pricing show -n StorageAccounts` | `Free` | |
| 2 | Shared key upload is refused | `az storage blob upload --auth-mode key --account-name $ST -c malware-test -f clean.txt -n k.txt` | `KeyBasedAuthenticationNotPermitted` | |
| 3 | Clean file not flagged | 2.6 | `No threats found` | |
| 4 | EICAR flagged | 2.6 | `Malicious` | |
| 5 | Alert raised for EICAR | 2.7 | High alert on the test account | |
| 6 | Automated remediation | 2.6 `--include d` list | `eicar.txt` soft-deleted | |
| 7 | Scanning really off | 2.8 re-upload | No scan tag | |
| 8 | Sample alerts for each enabled plan | 3.2 | One or more per plan | |
| 9 | DNS plan cannot be enabled | 3.1 | Not offered / deprecated | |
| 10 | Alerts reach the workspace | Part 4 KQL | Rows in `SecurityAlert` | |

---

## Part 9: Teardown and cost check

### 9.1 Storage test account
Malware scanning should already be off (2.8). Then either delete the whole account (simplest; it also removes the resource-level plan):
```bash
source ~/d20.env
az storage account delete -g $RG_SEC -n $ST --yes
az storage account list -g $RG_SEC --query "[?name=='$ST']" -o tsv    # empty
```
or keep it for later days with Defender switched off: storage account > **Microsoft Defender for Cloud > Disable**.

### 9.2 Subscription plans

| Plan | Keep or turn off? |
|---|---|
| Key Vault | Keep if you like (about US$0.25/vault/month). It adds real detections for the Day 10 vault through Day 30. |
| Resource Manager | Keep **only** while the trial is active and you want ARM alerts for Day 29. Set a reminder 2 days before the trial ends. Otherwise **off**. |
| SQL | Back to its Day 11 state. If you enabled it today just for the sample, **off**. |
| AI Services, APIs, App Service, Storage (subscription) | Must still be **Off** |

```bash
az security pricing create -n Arm --tier free           # if not keeping
az security pricing create -n SqlServers --tier free    # if enabled today only for the sample
# az security pricing create -n KeyVaults --tier free   # if not keeping
az graph query -q "securityresources | where type == 'microsoft.security/pricings' | where properties.pricingTier == 'Standard'
| project plan=name, subPlan=tostring(properties.subPlan), trialLeft=tostring(properties.freeTrialRemainingTime)" -o table
```
Paste the final list into your evidence. Day 30 sets every one of them back to Free.

### 9.3 Keep
Continuous export to `law-sc500-sec-cc` (free at this volume), the Day 19 security contact.

**End-of-day cost check:** **Cost Management > Cost analysis**, group by **Meter**, last 7 days. Look for *Defender for Storage*, *Malware Scanning*, *Defender for Resource Manager* and *Defender for Key Vault* meters. Record the checkpoint block.

---

## Part 10: Bicep replay

Folder: [`IaC/day-20-defender-workload-plans`](../../IaC/day-20-defender-workload-plans)

```
main.bicep                       subscription scope: creates rg-sc500-d20-bicep-cc, optional Key Vault / ARM / SQL plans
modules/storage-defender.bicep   test account (Entra-only, no public blobs, soft delete), container, your data role,
                                 Defender for Storage at resource scope (malware scanning, cap, index-tag results),
                                 blob diagnostics to law-sc500-sec-cc
main.bicepparam                  your values (no secrets); every cost switch defaults off
```

### 10.1 Validate (free)
```bash
source ~/d20.env
cd ~/SC-500/IaC/day-20-defender-workload-plans
nano main.bicepparam      # testerPrincipalId = $ME, workspaceResourceId
az bicep build --file main.bicep
az deployment sub what-if -l $LOC -n d20-bicep -f main.bicep -p main.bicepparam -p enableDefenderForStorage=true
```

### 10.2 Deploy and rerun the EICAR test (about 20 minutes)
```bash
az deployment sub create -l $LOC -n d20-bicep -f main.bicep -p main.bicepparam -p enableDefenderForStorage=true
STB=$(az deployment sub show -n d20-bicep --query properties.outputs.storageAccountName.value -o tsv)
sleep 120   # role assignment propagation
printf '%s' 'X5O!P%@AP[4\PZX54(P^)7CC)7}$EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*' > eicar.txt
az storage blob upload --auth-mode login --account-name $STB -c malware-test -f eicar.txt -n eicar.txt --overwrite; rm eicar.txt
sleep 90; az storage blob tag list --auth-mode login --account-name $STB -c malware-test -n eicar.txt -o jsonc
```
Automated soft-delete remediation is a portal setting in this lab (the Bicep resource type does not expose it yet), so the Bicep copy keeps the blob and only tags it.

### 10.3 Optional: subscription plans from code
```bash
# On (sample alerts):
az deployment sub create -l $LOC -n d20-bicep-plans -f main.bicep -p main.bicepparam -p manageSubscriptionPlans=true subscriptionPlanTier=Standard
# Off again:
az deployment sub create -l $LOC -n d20-bicep-plans -f main.bicep -p main.bicepparam -p manageSubscriptionPlans=true subscriptionPlanTier=Free
```
With `manageSubscriptionPlans=false` (default), the template leaves your plans alone, so a redeploy never undoes portal choices.

### 10.4 Teardown
```bash
az group delete -n rg-sc500-d20-bicep-cc --yes --no-wait
az group show -n rg-sc500-d20-bicep-cc 2>/dev/null || echo "deleted"
```
Deleting the group removes the account and its resource-level Defender setting. Subscription plans are **not** affected by a group delete. Use 10.3 (Free) or 9.2.

---

## Part 11: Production notes

- **Storage at scale:** enable Defender for Storage at **subscription** (or management group) level with Azure Policy *Configure Microsoft Defender for Storage to be enabled* (DeployIfNotExists). Then use **resource-level overrides** to exclude high-volume, low-risk accounts (logs, backups, diagnostics) by tag, rather than enabling account by account.
- **Malware scanning economics:** cost scales with GB uploaded. Set a **per-account monthly cap** sized to normal upload volume plus headroom, alert on the *75% of cap* alert, and scan only accounts that receive files from users or partners (Pathfinder's resume upload is the textbook case).
- **Act on the verdict:** do not let apps read a blob until it is tagged `No threats found`. Patterns: (1) app checks the index tag before processing, (2) Event Grid → Function/Logic App moves `Malicious` blobs to a quarantine account, (3) built-in **soft delete malicious blobs** as a backstop, (4) ABAC condition on the role assignment that denies reads unless the tag says clean.
- **Pick the fixed-price plans:** Key Vault **per-vault** and Resource Manager **per-subscription** are the supported models. The per-transaction / per-API-call plans are deprecated and blocked for new enablement, so update any old scripts that still set them.
- **DNS:** do not look for a DNS plan. Use Defender for Servers Plan 2 on VMs and Defender for Containers on AKS for DNS-layer detections.
- **AI Services:** enable it with the Foundry resource, not before. Turn on **user prompt evidence** only after a privacy review, because prompts can contain personal data.
- **Alert pipeline:** connect Defender XDR to Sentinel once, add automation rules for owner assignment and auto-close of sample/test alerts, and use **sample alerts** in a monthly pipeline smoke test (the REST call in 3.2 is CI-friendly).
- **Suppression with care:** suppression rules hide alerts everywhere. Scope them to a resource and an entity (for example, the scanner IP) and give them an expiry date.
- **Coverage drift:** a weekly Resource Graph query that compares resource counts to covered counts per plan (like 1.2) catches new resource types that no plan protects.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| `az storage blob upload --auth-mode login` 403 | Data role not propagated yet, or assigned at the wrong scope | Wait 2–5 minutes; check 2.1 role assignment scope |
| `tag list` 403 | Storage Blob Data **Contributor** cannot read tags | Use **Storage Blob Data Owner** on the test account |
| No scan tag after 5 minutes | Malware scanning not saved, hierarchical namespace on, or cap reached | 2.3 query; recreate the account without HNS |
| Defender blade on the account says "enabled at subscription level" | Subscription Storage plan is On | Decide: turn it off (cost!) or accept and set the override |
| No alert for EICAR | Alert latency, or you are filtering a different subscription | Wait 15 minutes; clear filters; the tag result is still valid evidence |
| Sample alerts button greys out a plan | That plan is Off | 3.1 |
| `az security pricing create -n KeyVaults` fails with a plan error | You tried the deprecated per-transaction plan | Add `--subplan PerKeyVault` |
| No rows in `SecurityAlert` | Continuous export not set or still syncing | 2.4; wait 15 minutes |
| `blob delete` says the blob is not found | Automated remediation already soft-deleted it | `--include d` list shows it as deleted |

---

## Evidence checklist

Copy [`templates/evidence-log.md`](../../templates/evidence-log.md) to `labs/completed/day-20.md` and attach:

- [ ] Cost checkpoint at start and end
- [ ] Plan inventory "before" output (0.3) and the workload protection matrix (1.3)
- [ ] Test account Advanced tab (key access off) + resource-level Defender settings (2.2/2.3)
- [ ] Scan tags for `clean.txt` and `eicar.txt`
- [ ] EICAR alert full details (blob path, tactic, actions) and the resolved status
- [ ] Soft-deleted EICAR proof and malware scanning **off** proof
- [ ] Sample alerts list + filled alert trace table + `SecurityAlert` KQL result
- [ ] DNS deprecation note, AI/API/App Service "not yet" notes
- [ ] Sensitive data discovery vs threat detection table
- [ ] Three-layer explanation paragraph
- [ ] Final "Standard plans" list with reasons and trial end dates

Redact tenant/subscription IDs, IPs, object IDs and blob URLs.

---

## Sources

- [Defender for Cloud pricing](https://azure.microsoft.com/pricing/details/defender-for-cloud/) · [Free trial behavior](https://learn.microsoft.com/azure/defender-for-cloud/free-trial) · [Cost calculator](https://learn.microsoft.com/azure/defender-for-cloud/cost-calculator)
- [Defender for Storage overview](https://learn.microsoft.com/azure/defender-for-cloud/defender-for-storage-introduction) · [Test Defender for Storage (EICAR)](https://learn.microsoft.com/azure/defender-for-cloud/defender-for-storage-test) · [Malware scanning](https://learn.microsoft.com/azure/defender-for-cloud/on-upload-malware-scanning)
- [Enable Defender for Storage at resource level](https://learn.microsoft.com/azure/defender-for-cloud/tutorial-enable-storage-plan) · [Storage alerts reference](https://learn.microsoft.com/azure/defender-for-cloud/alerts-azure-storage)
- [Validate alerts / sample alerts](https://learn.microsoft.com/azure/defender-for-cloud/alert-validation) · [Alerts simulate REST API](https://learn.microsoft.com/rest/api/defenderforcloud/alerts/simulate)
- [Defender for Key Vault](https://learn.microsoft.com/azure/defender-for-cloud/defender-for-key-vault-introduction) · [Defender for Resource Manager](https://learn.microsoft.com/azure/defender-for-cloud/defender-for-resource-manager-introduction) · [Defender for Azure SQL](https://learn.microsoft.com/azure/defender-for-cloud/defender-for-sql-introduction)
- [Deprecated plans blocked for new enablement (2026-07-05)](https://learn.microsoft.com/azure/defender-for-cloud/release-notes)
- [Continuous export](https://learn.microsoft.com/azure/defender-for-cloud/continuous-export) · [Defender XDR connector for Sentinel](https://learn.microsoft.com/azure/sentinel/microsoft-365-defender-sentinel-integration)
- [Defender for AI Services](https://learn.microsoft.com/azure/defender-for-cloud/ai-threat-protection) · [Defender for App Service](https://learn.microsoft.com/azure/defender-for-cloud/defender-for-app-service-introduction)
