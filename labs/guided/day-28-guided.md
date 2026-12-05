# Day 28 Guided Lab: Sentinel onboarding, connectors, custom ingestion and data tiers

> Companion to [`labs/day-28-sentinel-data-tiers.md`](../day-28-sentinel-data-tiers.md). Every objective in that lab is covered here as click-by-click portal steps, verification commands, a Bicep replay and a teardown.
> Checked against Microsoft Learn on **2026-12-05**. Sentinel is moving into the Defender portal (the Azure portal experience retires on **2027-03-31**), so this guide uses the Defender portal for Sentinel work and the Azure portal only where a setting still lives there.

| | |
|---|---|
| **Time** | 90–120 minutes |
| **Region** | Canada Central (`canadacentral`) |
| **Estimated cost** | **About US$0 to US$0.50.** The Sentinel free trial waives the first 10 GB/day for 31 days, and the workspace cap from Day 13 (0.2 GB/day) limits the worst case. Plan on **US$1**. |
| **Biggest risk** | Onboarding the **Sentinel data lake** (you cannot offboard it yourself), or connecting a noisy source (Entra sign-ins for a big tenant, Defender XDR raw events) after the trial ends. This guide keeps the lake in the simulation lane and the cap at 0.2 GB/day. |

---

## Contents

0. [Prep (15 min)](#part-0-prep-15-min)
1. [Onboard Sentinel on the security workspace (15 min)](#part-1-onboard-sentinel-on-the-security-workspace-15-min)
2. [Least-privilege Sentinel roles (10 min)](#part-2-least-privilege-sentinel-roles-10-min)
3. [Content hub solutions and inventory (15 min)](#part-3-content-hub-solutions-and-inventory-15-min)
4. [Microsoft data connectors (15 min)](#part-4-microsoft-data-connectors-15-min)
5. [Custom table, DCR and five synthetic records (25 min)](#part-5-custom-table-dcr-and-five-synthetic-records-25-min)
6. [Compare table plans and tiers (10 min)](#part-6-compare-table-plans-and-tiers-10-min)
7. [Configure the NCES retention plan (10 min)](#part-7-configure-the-nces-retention-plan-10-min)
8. [Sentinel data lake decision gate](#part-8-sentinel-data-lake-decision-gate)
9. [Ingestion and cost view](#part-9-ingestion-and-cost-view)
10. [Failure test matrix](#part-10-failure-test-matrix)
11. [Teardown and what to keep](#part-11-teardown-and-what-to-keep)
12. [Bicep replay](#part-12-bicep-replay)
13. [Production notes](#part-13-production-notes)
14. [Troubleshooting](#troubleshooting), [evidence checklist](#evidence-checklist), [sources](#sources)

---

## Objective map

| Lab objective (from `day-28-sentinel-data-tiers.md`) | Where it is done | Evidence |
|---|---|---|
| Canada Central workspace in `rg-sc500-sec-cc`, Sentinel onboarded in the Defender portal | 1.1–1.3 (reuses `law-sc500-sec-cc` from Day 13) | Workspace connected as primary |
| Record the 31-day trial terms, set a low daily cap | 1.4–1.5 | Trial dates, cap screenshot |
| Reader / Responder / Contributor / Playbook Operator at correct scopes | Part 2 | Role table + `az role assignment list` |
| Install Content hub solutions, inventory connectors/rules/workbooks/hunting/playbooks | Part 3 | Inventory table |
| Azure Activity + Defender for Cloud; Defender XDR only if licensed and synthetic | Part 4 | `AzureActivity` and `SecurityAlert` rows |
| Custom table/DCR and five synthetic records via the Logs Ingestion API | Part 5 | HTTP 204 + 5 rows in `AppSecEvents_CL` |
| Compare Analytics, Basic/Auxiliary, Data lake; analytics vs total retention | Part 6 | Comparison table |
| NCES retention plan: 90 days, 13 months, 7 years | Part 7 | Table settings |
| Data lake decision gate | Part 8 | Decision record |
| Ingestion/cost view | Part 9 | `Usage` query + cost view |

---

## Budget and cost estimate

| Item | Price used (check the portal) | Lab usage | Estimate |
|---|---|---|---:|
| Sentinel + Log Analytics **Analytics tier**, pay-as-you-go | about US$4.30/GB (East US) to US$5.59/GB; plan on **US$5.50/GB** in Canada Central | < 50 MB | **US$0 during the trial** (10 GB/day free for 31 days) |
| Free data sources | `AzureActivity`, `SentinelHealth`, Office 365 audit (`OfficeActivity`), `SecurityAlert`/`SecurityIncident` from Microsoft Defender products | all of today's connectors | US$0 always |
| Analytics retention | 90 days free on Sentinel-enabled workspaces | 90 days | US$0 |
| Long-term (total) retention / lake storage | about US$0.026/GB/month (6:1 compression for lake storage) | a few MB for 7 years | < US$0.01/month |
| Basic logs ingestion | well below the Analytics rate | a few KB | < US$0.01 |
| Data collection endpoint, DCR, Content hub, workbooks, analytics rules | free | | US$0 |
| Data lake (ingestion US$0.05/GB, processing US$0.10/GB, query US$0.005/GB) | only if you onboard the lake | **not onboarded** | US$0 |
| **Total** | | | **about US$0 (worst case about US$1 if the trial has already been used in this tenant)** |

The Day 28 cap in the project plan is **US$5**. Your Day 1 Sentinel bucket was US$20.

**Rules for this lab**

1. Keep the workspace daily cap at **0.2 GB/day**. The repo lab suggests 0.5 GB; 0.2 GB is enough for everything here and halves the worst case.
2. Connect only free or tiny sources. If you connect Microsoft Entra ID, tick **Audit logs** only (sign-in logs are billable and noisy).
3. Do **not** onboard the Sentinel data lake unless you accept the support-ticket offboarding (Part 8).
4. Run the [cost checkpoint](../../docs/cost-control.md#daily-cost-checkpoint) at the start and end.

---

## Architecture you will build

```mermaid
flowchart LR
    SUB["Subscription Activity log"] -->|"diagnostic setting"| LAW
    DFC["Defender for Cloud alerts<br/>(Day 19-20 plans)"] -->|"tenant-based connector / XDR"| LAW
    CS["Cloud Shell<br/>send-records.sh"] -->|"HTTPS + Entra token<br/>Monitoring Metrics Publisher"| DCE["dce-sc500-cc<br/>(logs ingestion endpoint)"]
    DCE --> DCR["dcr-sc500-appsec<br/>stream Custom-AppSecEvents_CL"]
    DCR --> LAW["law-sc500-sec-cc<br/>Sentinel enabled, cap 0.2 GB/day"]
    LAW --- T1["AppSecEvents_CL<br/>Analytics 90d"]
    LAW --- T2["AppSecVerbose_CL<br/>Basic, total 13 months"]
    LAW --- T3["AzureActivity<br/>Analytics 90d, total 7 years"]
    LAW ==>|"primary workspace"| DEF["Defender portal<br/>Microsoft Sentinel"]
    LAKE["Sentinel data lake"] -.->|"NOT onboarded (decision gate)"| LAW
```

---

## Part 0: Prep (15 min)

### 0.1 Cost checkpoint
**Cost Management > Cost analysis > Daily costs.** Fill in the checkpoint block. Confirm Day 25's APIM and Day 21–24 model deployments are deleted or within plan.

### 0.2 Cloud Shell variables

```bash
cat > ~/d28.env <<'EOF'
export LOC=canadacentral
export RG_SEC=rg-sc500-sec-cc
export LAW=law-sc500-sec-cc
export DCE=dce-sc500-cc
export DCR=dcr-sc500-appsec
export SUB_ID=$(az account show --query id -o tsv)
export LAW_ID=$(az monitor log-analytics workspace show -g rg-sc500-sec-cc -n law-sc500-sec-cc --query id -o tsv 2>/dev/null)
export ME=$(az ad signed-in-user show --query id -o tsv)
EOF
source ~/d28.env; echo "$LAW_ID"
cd ~ && (git clone https://github.com/jomojay/SC-500.git 2>/dev/null || (cd SC-500 && git pull))
```

If `LAW_ID` is empty, Day 13 step 0.3 was skipped. Create the workspace now: **Log Analytics workspaces > + Create**, RG `rg-sc500-sec-cc`, name `law-sc500-sec-cc`, region **Canada Central**, then **Usage and estimated costs > Daily cap > On, 0.2 GB**. Re-run `source ~/d28.env`.

### 0.3 Providers

```bash
for p in Microsoft.SecurityInsights Microsoft.OperationalInsights Microsoft.Insights Microsoft.OperationsManagement; do
  az provider register -n $p --wait >/dev/null && echo "$p registered"; done
```

---

## Part 1: Onboard Sentinel on the security workspace (15 min)

### 1.1 Add Sentinel to the workspace
New tenants are sent straight to the Defender portal; the Azure portal path still works until 2027-03-31 and is the simplest first step.

**Azure portal > Microsoft Sentinel > + Create > select `law-sc500-sec-cc` > Add.**

You see the message *Microsoft Sentinel free trial activated* (if this tenant has not used it on this workspace). Microsoft allows the trial on up to 20 workspaces per tenant.

### 1.2 Connect the workspace in the Defender portal
**Defender portal (security.microsoft.com) > System > Settings > Microsoft Sentinel > Workspaces > Connect a workspace** > select `law-sc500-sec-cc` > **Next** > set as **Primary workspace** > **Connect**.

If the portal shows a banner *Connect a workspace* on the home page instead, use that. Connecting takes a few minutes.

**Verify:** the left menu now has **Microsoft Sentinel** (with *Search*, *Threat management*, *Content management*, *Configuration*), and **Settings > Microsoft Sentinel > Workspaces** lists the workspace as **Primary**.

```bash
source ~/d28.env
az rest --method get --url "https://management.azure.com${LAW_ID}/providers/Microsoft.SecurityInsights/onboardingStates?api-version=2024-09-01" --query "value[].name" -o tsv
# expected: default
```

### 1.3 Data residency check
**Settings > Microsoft Sentinel > Workspaces** shows the workspace region **Canada Central**. Write it down. Defender XDR data itself is stored in the tenant's Defender geo, which may differ: note both in the decision record.

### 1.4 Record the trial terms
Azure portal **Microsoft Sentinel > (workspace) > News & guides > Free trial** shows the start date and days remaining. Record:

```text
Trial start: ____   Trial end (31 days): ____   Free ingestion: 10 GB/day to Analytics
Still billed during trial: automation (Logic Apps), data lake, notebooks/BYOML
```

Add the trial end date to the Day 30 teardown list. Day 30 deletes the workspace before the trial ends.

### 1.5 Daily cap
**Log Analytics workspace `law-sc500-sec-cc` > Settings > Usage and estimated costs > Daily cap.** Confirm **On, 0.2 GB/day** (from Day 13). Screenshot it.

```bash
az monitor log-analytics workspace show -g $RG_SEC -n $LAW --query "{cap:workspaceCapping.dailyQuotaGb, retention:retentionInDays}" -o table
```

Raise the default workspace retention to the free 90 days while you are here: **Usage and estimated costs > Data retention > 90 days > OK** (or `az monitor log-analytics workspace update -g $RG_SEC -n $LAW --retention-time 90`).

---

## Part 2: Least-privilege Sentinel roles (10 min)

Assign roles at the **resource group** `rg-sc500-sec-cc`, not the subscription. The RG holds the workspace, analytics rules and (Day 29) playbooks, so one scope covers them without granting anything elsewhere.

| Persona (Day 2 synthetic user) | Role | Scope | Why |
|---|---|---|---|
| Tier-1 analyst | **Microsoft Sentinel Reader** | `rg-sc500-sec-cc` | Read incidents, data, workbooks. Cannot change anything. |
| Tier-2 responder | **Microsoft Sentinel Responder** | `rg-sc500-sec-cc` | Assign, change status, close incidents. Cannot create rules. |
| SOC engineer | **Microsoft Sentinel Contributor** | `rg-sc500-sec-cc` | Create/edit analytics rules, connectors, workbooks. |
| Analyst who runs playbooks manually | **Microsoft Sentinel Playbook Operator** | `rg-sc500-sec-cc` (playbook RG) | List and run playbooks. Cannot edit them. |
| Playbook author (Day 29) | **Logic App Contributor** | playbook RG only | Build playbooks. |
| Sentinel service (Day 29) | **Microsoft Sentinel Automation Contributor** | playbook RG | Lets automation rules run playbooks. Granted in the Day 29 *Playbook permissions* step. |

**Portal:** **Resource groups > rg-sc500-sec-cc > Access control (IAM) > + Add > Add role assignment** > search the role > **Members** > the persona > **Review + assign**. Repeat for the four Sentinel roles.

**Cloud Shell:**

```bash
source ~/d28.env
RG_SCOPE=$(az group show -n $RG_SEC --query id -o tsv)
declare -A ROLE=( [Reader]="Microsoft Sentinel Reader" [Responder]="Microsoft Sentinel Responder" \
                  [Contributor]="Microsoft Sentinel Contributor" [Operator]="Microsoft Sentinel Playbook Operator" )
declare -A WHO=(  [Reader]="CHANGE_ME_analyst1_upn" [Responder]="CHANGE_ME_analyst2_upn" \
                  [Contributor]="CHANGE_ME_engineer_upn" [Operator]="CHANGE_ME_operator_upn" )
for k in "${!ROLE[@]}"; do
  az role assignment create --assignee "${WHO[$k]}" --role "${ROLE[$k]}" --scope "$RG_SCOPE" -o none && echo "${ROLE[$k]} -> ${WHO[$k]}"
done
az role assignment list --scope "$RG_SCOPE" --query "[?contains(roleDefinitionName,'Sentinel')].{role:roleDefinitionName, who:principalName}" -o table
```

> If you only have one synthetic user, give it **Reader** now. You test Responder vs Reader on the Day 29 incident.

**Unified RBAC note:** the Defender portal also has **Microsoft Defender XDR Unified RBAC** (**System > Permissions**). Sentinel data in the Defender portal still uses the Azure roles above unless you activate Unified RBAC for the Sentinel workspace. Record which model your tenant uses.

---

## Part 3: Content hub solutions and inventory (15 min)

**Defender portal > Microsoft Sentinel > Content management > Content hub.**

Install these three (search, select, **Install** in the side panel):

| Solution | Why |
|---|---|
| **Azure Activity** | Connector + analytics rules for Azure control-plane changes (Day 29 detection). |
| **Microsoft Defender for Cloud** | Connector for Defender for Cloud alerts from Days 19–20, 26. |
| **Microsoft Entra ID** | Connector + rules for audit events (agent identities from Day 27). Connect **Audit logs only** in Part 4. |

After installing, select each solution > **Manage**. The page lists every content item. Fill this inventory (counts change between versions; record what you see):

| Solution | Data connectors | Analytics rule templates | Workbooks | Hunting queries | Playbooks | Parsers |
|---|---:|---:|---:|---:|---:|---:|
| Azure Activity | | | | | | |
| Microsoft Defender for Cloud | | | | | | |
| Microsoft Entra ID | | | | | | |

Do **not** enable every rule template. You enable exactly one rule on Day 29.

**Verify from Cloud Shell:**

```bash
az rest --method get --url "https://management.azure.com${LAW_ID}/providers/Microsoft.SecurityInsights/contentPackages?api-version=2024-09-01" \
  --query "value[].{solution:properties.displayName, version:properties.version}" -o table
```

---

## Part 4: Microsoft data connectors (15 min)

### 4.1 Azure Activity (free)
**Defender portal > Microsoft Sentinel > Configuration > Data connectors > Azure Activity > Open connector page.**

The connector page launches an **Azure Policy assignment wizard** (*Configure Azure Activity logs to stream to specified Log Analytics workspace*). That is the production way, because it covers new subscriptions automatically. For one lab subscription, a direct diagnostic setting is faster and has no remediation identity to clean up:

**Azure portal > Monitor > Activity log > Export Activity Logs > + Add diagnostic setting**
- Name `sc500-activity-to-sentinel`
- Categories: **Administrative, Security, Policy, Alert, Recommendation, ServiceHealth, ResourceHealth, Autoscale**
- Destination: **Send to Log Analytics workspace** > `law-sc500-sec-cc`
- **Save**

```bash
source ~/d28.env
az monitor diagnostic-settings subscription create --name sc500-activity-to-sentinel --location $LOC \
  --workspace "$LAW_ID" \
  --logs '[{"category":"Administrative","enabled":true},{"category":"Security","enabled":true},{"category":"Policy","enabled":true},{"category":"Alert","enabled":true},{"category":"Recommendation","enabled":true},{"category":"ServiceHealth","enabled":true},{"category":"ResourceHealth","enabled":true},{"category":"Autoscale","enabled":true}]'
```

Make one harmless control-plane change to generate an event: `az group update -n $RG_SEC --set tags.day28=connected`. After 5–15 minutes, in **Microsoft Sentinel > Search** (or **Advanced hunting**, or the workspace's **Logs**):

```kusto
AzureActivity
| where TimeGenerated > ago(1h)
| project TimeGenerated, OperationNameValue, Caller, ResourceGroup, ActivityStatusValue
| order by TimeGenerated desc
```

The connector page status turns **Connected** once data arrives.

### 4.2 Microsoft Defender for Cloud (alerts are free)
**Data connectors > Tenant-based Microsoft Defender for Cloud** (preferred in the Defender portal) **> Open connector page > Connect**. If your tenant only shows **Subscription-based Microsoft Defender for Cloud (Legacy)**, open it and toggle your subscription **Connected**, with **Bi-directional sync** on.

Generate a free test alert: **Azure portal > Defender for Cloud > Security alerts > Sample alerts** > subscription > pick the plans that are still on from Days 19–20 (for example **Key Vault**, **Storage**, **Resource Manager**) > **Create sample alerts**. Sample alerts only appear for plans that are enabled.

After 5–15 minutes:

```kusto
SecurityAlert
| where TimeGenerated > ago(2h)
| where ProductName has "Defender for Cloud" or ProviderName has "ASC"
| project TimeGenerated, AlertName, AlertSeverity, CompromisedEntity, ProductName
```

In the Defender portal the same alerts also show under **Incidents & alerts > Alerts**.

### 4.3 Defender XDR (only if licensed and synthetic)
If 0.2 on Day 27 showed E5 or Defender XDR licenses and the tenant holds only lab data: **Data connectors > Microsoft Defender XDR > Connect incidents & alerts**. **Leave every raw event table unticked** (`DeviceEvents`, `EmailEvents` and so on); those are billable. In the Defender portal, XDR incidents are already unified, so the connector mainly matters for the workspace copy.

### 4.4 Microsoft Entra ID (audit logs only)
**Data connectors > Microsoft Entra ID > Open connector page.** Tick **Audit Logs** only. Leave **Sign-In Logs**, **Non-Interactive**, **Service Principal** and **Managed Identity** sign-ins **off** (billable, and sign-in logs export needs Entra P1/P2). **Apply Changes.**

```kusto
AuditLogs
| where TimeGenerated > ago(2h)
| project TimeGenerated, OperationName, InitiatedBy=tostring(InitiatedBy.user.userPrincipalName), Result
| take 20
```

---

## Part 5: Custom table, DCR and five synthetic records (25 min)

The portal wizard for DCR-based custom tables asks for a **data collection endpoint (DCE)**. A DCE is free. (The Bicep replay in Part 12 shows the newer **Direct** DCR, which has its own endpoint and needs no DCE.)

### 5.1 Create the data collection endpoint
**Monitor > Settings > Data Collection Endpoints > + Create**
- Name `dce-sc500-cc`, RG `rg-sc500-sec-cc`, Region **Canada Central** > **Review + create > Create**.
- Open it and copy the **Logs Ingestion** URI from **Overview** (`https://dce-sc500-cc-xxxx.canadacentral-1.ingest.monitor.azure.com`).

### 5.2 Create the custom table and DCR
Get the sample file onto your laptop first: Cloud Shell **Manage files > Download** > `SC-500/IaC/day-28-sentinel-data-tiers/sample-record.json`.

**Log Analytics workspace `law-sc500-sec-cc` > Settings > Tables > + Create > New custom log (DCR-based)**

| Tab | Setting | Value |
|---|---|---|
| Basics | Table name | `AppSecEvents` (the portal adds `_CL`) |
| | Description | `Pathfinder application-security events (synthetic)` |
| | Table plan | **Analytics** |
| | Data collection rule | **Create a new data collection rule** > `dcr-sc500-appsec`, RG `rg-sc500-sec-cc` |
| | Data collection endpoint | `dce-sc500-cc` |
| Schema and transformation | Upload sample file | `sample-record.json` |
| | Transformation editor | `source` (the sample already has `TimeGenerated`, so no change needed) |

**Next > Create.** The wizard creates the table, the DCR and its stream **`Custom-AppSecEvents_CL`**.

Copy the DCR's **Immutable ID**: **Monitor > Data Collection Rules > dcr-sc500-appsec > Overview > Immutable Id** (`dcr-…`).

### 5.3 Grant yourself the ingestion role (only on this DCR)
**dcr-sc500-appsec > Access control (IAM) > + Add role assignment > Monitoring Metrics Publisher > Members: your account > Review + assign.**

```bash
source ~/d28.env
DCR_RID=$(az monitor data-collection rule show -g $RG_SEC -n $DCR --query id -o tsv)
az role assignment create --assignee-object-id $ME --assignee-principal-type User \
  --role "Monitoring Metrics Publisher" --scope $DCR_RID
```

Role propagation can take up to 10 minutes. Do 5.4's negative test first while you wait.

### 5.4 Send five synthetic records

```bash
source ~/d28.env
cd ~/SC-500/IaC/day-28-sentinel-data-tiers
DCE_URI=$(az monitor data-collection endpoint show -g $RG_SEC -n $DCE --query logsIngestion.endpoint -o tsv)
DCR_IMM=$(az monitor data-collection rule show -g $RG_SEC -n $DCR --query immutableId -o tsv)
echo "$DCE_URI  $DCR_IMM"
./send-records.sh "$DCE_URI" "$DCR_IMM" Custom-AppSecEvents_CL
```

Expected: `HTTP 204 (204 = accepted)`. If you get **403** right after the role assignment, wait 5 minutes and retry. The five records cover the stories you use on Days 29–30: an auth failure, a WAF block, an indirect prompt injection from `pcs-dev`, a role assignment audit event and a verbose page view.

After 5–15 minutes (the first ingestion into a new table is the slowest):

```kusto
AppSecEvents_CL
| project TimeGenerated, Application, EventType, Severity, UserPrincipal, ClientIp, TargetResource, Outcome, Details
| order by TimeGenerated asc
```

Expected: **5 rows**. Screenshot them.

### 5.5 A second custom table for verbose data (Basic plan)
This gives you a real table to put on a cheaper plan in Part 7.

```bash
source ~/d28.env
az monitor log-analytics workspace table create -g $RG_SEC --workspace-name $LAW -n AppSecVerbose_CL \
  --plan Basic --total-retention-time 395 \
  --columns TimeGenerated=datetime Application=string EventType=string Severity=string UserPrincipal=string \
            ClientIp=string TargetResource=string Outcome=string Details=dynamic
az monitor log-analytics workspace table show -g $RG_SEC --workspace-name $LAW -n AppSecVerbose_CL \
  --query "{plan:plan, interactive:retentionInDays, total:totalRetentionInDays}" -o table
```

To route data into it, you would add a second data flow to the DCR. The Bicep replay does exactly that (one input stream, three tables chosen by severity and event type).

---

## Part 6: Compare table plans and tiers (10 min)

Open **Defender portal > Microsoft Sentinel > Configuration > Tables**. Select `AppSecEvents_CL`, `AppSecVerbose_CL`, `AzureActivity` and `SecurityAlert` in turn and note the **tier** and **retention** in the side panel. Then fill in this comparison from what the portal shows and the linked docs:

| | **Analytics tier** | **Basic logs** (workspace plan) | **Sentinel data lake tier** (lake-only) |
|---|---|---|---|
| Use for | Detections, real-time hunting, incidents | High-volume troubleshooting data you query rarely | Very high-volume / long-term security data |
| Scheduled & NRT analytics rules | **Yes** | No | No (use KQL jobs to promote results to Analytics) |
| Interactive query | Full KQL, fast | Limited KQL, single table, per-GB query charge | KQL / notebooks over the lake, per-GB query charge |
| Ingestion price | Highest (≈US$4–5.6/GB; free during trial) | Lower | ≈US$0.05/GB + US$0.10/GB processing |
| Analytics (interactive) retention | 30 days to 2 years (90 free with Sentinel) | 30 days fixed | n/a |
| Total retention | up to 12 years | up to 12 years | 30 days to 12 years |
| Needs data lake onboarding | No | No | **Yes** |

Two retention numbers matter for every table:
- **Analytics retention**: how long data stays hot and usable by rules and fast queries.
- **Total retention**: how long data is kept at all. The time between the two is low-cost long-term storage (lake storage when the lake is onboarded).

> Auxiliary logs were the earlier low-cost plan. With the data lake generally available, the older auxiliary and long-term retention meters are being retired in favor of the lake tier. If your portal still offers **Auxiliary** on a custom table, treat it as the pre-lake equivalent of lake-only.

---

## Part 7: Configure the NCES retention plan (10 min)

The business request: **90 days fast access** for critical detections, **13 months** for verbose investigation data, **7 years** for selected audit evidence.

| Data | Table | Plan / tier | Analytics retention | Total retention |
|---|---|---|---:|---:|
| Critical security | `SecurityIncident`, `SecurityAlert`, `AppSecEvents_CL` | Analytics | 90 days | 90 days |
| Verbose app/network | `AppSecVerbose_CL` | Basic (lake-only if you onboard the lake) | 30 days (fixed) | **395 days** |
| Audit evidence | `AzureActivity` (role assignments, policy changes) | Analytics | 90 days | **2,556 days (7 years)** |

**Portal (Defender):** **Microsoft Sentinel > Configuration > Tables** > select the table > **Manage table** > set **Analytics retention** and **Total retention** > review the warnings > **Save**.
**Portal (Azure):** **law-sc500-sec-cc > Tables** > `…` on the row > **Manage table**.

**Cloud Shell (same result, repeatable):**

```bash
source ~/d28.env
for t in SecurityIncident SecurityAlert AppSecEvents_CL; do
  az monitor log-analytics workspace table update -g $RG_SEC --workspace-name $LAW -n $t \
    --retention-time 90 --total-retention-time 90 -o none && echo "$t 90/90"
done
az monitor log-analytics workspace table update -g $RG_SEC --workspace-name $LAW -n AzureActivity \
  --retention-time 90 --total-retention-time 2556 -o none && echo "AzureActivity 90/2556"
az monitor log-analytics workspace table update -g $RG_SEC --workspace-name $LAW -n AppSecVerbose_CL \
  --total-retention-time 395 -o none && echo "AppSecVerbose_CL basic/395"

az monitor log-analytics workspace table list -g $RG_SEC --workspace-name $LAW \
  --query "[?name=='SecurityIncident'||name=='SecurityAlert'||name=='AppSecEvents_CL'||name=='AppSecVerbose_CL'||name=='AzureActivity'].{table:name,plan:plan,analytics:retentionInDays,total:totalRetentionInDays}" -o table
```

> If `SecurityIncident` or `SecurityAlert` reports *table not found*, no rows have arrived yet. Run the sample alerts in 4.2 and retry later, or set it on Day 29.

Changes to analytics retention apply immediately. Shortening total retention has a 30-day hold before data is removed, so you can revert. Changing a table's plan between Analytics and Basic is limited to once a week, so decide before you switch.

---

## Part 8: Sentinel data lake decision gate

What Microsoft says today (record these facts in the decision record):
- Onboarding the data lake **cannot be self-offboarded**. Turning it off requires a Defender support request.
- It attaches same-region, Defender-connected workspaces. It does not support CMK-protected data. Tier changes can take 90–120 minutes.
- Lake charges (ingestion, processing, storage, query) are **not** covered by the Sentinel free trial.

**Default safe lane (recommended for this POC):** do not onboard. Write the decision record below, and label all lake steps **SIMULATED**.

```text
Decision: Do not onboard the Sentinel data lake in the POC subscription.
Why: offboarding needs a support case; POC data volume (< 500 MB) gives no saving; free trial does not cover lake meters.
Production design: verbose tables (AppSecVerbose_CL, firewall/flow logs) lake-only with 13 months total; critical tables Analytics 90 days with lake mirror for 2 years;
  audit evidence total 7 years; KQL job nightly summarizing lake data into an Analytics summary table for detections.
Simulated job (not run):
  AppSecVerbose_CL | where TimeGenerated > ago(1d) | summarize Events=count(), Users=dcount(UserPrincipal) by Application, EventType
  -> destination table AppSecDailySummary_KQL_CL (Analytics)
Revisit: when NCES has a production tenant and an accepted support process.
```

**Disposable tenant lane (only if you accept the support process):** **Defender portal > System > Settings > Microsoft Sentinel > Data lake > Start setup**, pick the subscription and RG, wait for setup, set `AppSecVerbose_CL` to **Data lake tier** in **Tables > Manage table**, then run the KQL job above from **Microsoft Sentinel > Data lake exploration > KQL queries > Create job**. On Day 30, open the offboarding support request and record the case number.

---

## Part 9: Ingestion and cost view

**Billable volume today, by table:**

```kusto
Usage
| where TimeGenerated > ago(1d)
| summarize MB = round(sum(Quantity), 3) by DataType, IsBillable, Solution
| order by MB desc
```

Expected: `AzureActivity` and `SecurityAlert` with `IsBillable = false`; `AppSecEvents_CL` a few KB; total well under 1 MB.

**Health of ingestion (Sentinel's own free table):**

```kusto
SentinelHealth
| where TimeGenerated > ago(1d)
| summarize Last = max(TimeGenerated), Statuses = make_set(Status) by SentinelResourceType, SentinelResourceName
```

If `SentinelHealth` is empty, turn it on: **Defender portal > System > Settings > Microsoft Sentinel > Settings > Auditing and health monitoring > Enable**.

**Portal views:** **law-sc500-sec-cc > Usage and estimated costs** (last 31 days by solution), and **Defender portal > Microsoft Sentinel > Cost management** if your tenant shows it. **Cost Management > Cost analysis** grouped by **Meter** shows Sentinel meters at US$0.00 during the trial.

---

## Part 10: Failure test matrix

| # | Test | How | Expected | Actual |
|---|---|---|---|---|
| 1 | Ingest without the DCR role | Run `send-records.sh` before 5.3 (or as a user without the role) | **403** Forbidden | |
| 2 | Ingest with the role | 5.4 | **204** and 5 rows | |
| 3 | Wrong stream name | `./send-records.sh "$DCE_URI" "$DCR_IMM" Custom-Nope_CL` | **404 / InvalidStream** | |
| 4 | Expired/wrong token audience | Use `--resource https://management.azure.com` in the script | **401** | |
| 5 | Reader cannot change data connectors | Sign in as the Reader persona > **Data connectors > Azure Activity** | Buttons disabled / authorization error | |
| 6 | Reader can query | Reader runs the 5.4 query | Rows returned | |
| 7 | Basic table limits | Run `AppSecVerbose_CL \| join kind=inner (AzureActivity) on $left.UserPrincipal == $right.Caller` | Error: Basic logs support limited KQL (no join with other tables) | |
| 8 | Free source is free | Part 9 `Usage` | `AzureActivity` `IsBillable=false` | |
| 9 | Daily cap configured | 1.5 | 0.2 GB | |

---

## Part 11: Teardown and what to keep

**Keep until Day 30** (Days 29–30 need them): `law-sc500-sec-cc` with Sentinel, the Activity log diagnostic setting, the Defender for Cloud and Entra connectors, `dce-sc500-cc`, `dcr-sc500-appsec`, both custom tables and the role assignments.

**Today:**
- Remove the test tag: `az group update -n $RG_SEC --remove tags.day28`.
- If you ran the Bicep replay, delete it (12.4).
- If you onboarded the data lake, write the support-request reminder into the Day 30 checklist now.

**End-of-day cost check:** **Cost Management > Cost analysis** grouped by **Service name**, last 7 days. Sentinel and Log Analytics should be US$0.00 (trial). Record the checkpoint block.

---

## Part 12: Bicep replay

Folder: [`IaC/day-28-sentinel-data-tiers`](../../IaC/day-28-sentinel-data-tiers)

```
main.bicep                        subscription scope: creates rg-sc500-sec-bicep-cc, optional Activity log setting
main.bicepparam                   your object ID + optional role matrix (no secrets)
modules/sentinel-workspace.bicep  workspace (cap 0.2 GB, 90-day retention, local auth OFF), Sentinel onboarding,
                                  AppSecEvents_CL (Analytics 90/90), AppSecVerbose_CL (Basic, total 395),
                                  AuditEvidence_CL (Analytics 90, total 2556), Direct DCR routing one stream to all three,
                                  Monitoring Metrics Publisher on the DCR, Sentinel role assignments at RG scope
modules/activity-log.bicep        subscription Activity log -> workspace (only when connectAzureActivity=true)
send-records.sh                   the five synthetic records through the Logs Ingestion API
sample-record.json                sample file for the portal wizard (5.2)
```

What is different from the portal build, on purpose:
- **Direct DCR, no DCE.** `kind: 'Direct'` gives the DCR its own logs ingestion endpoint. Use a DCE only when you need Private Link.
- **Routing by tier inside the DCR.** One input stream `Custom-AppSecInput` goes to three tables through `transformKql`: High/Critical to the Analytics table, everything to the Basic verbose table, `EventType == "Audit"` to the 7-year evidence table. That is the NCES plan enforced at ingestion time.
- **`disableLocalAuth: true`.** No workspace keys: ingestion and queries need Entra tokens.

### 12.1 Validate (free)

```bash
source ~/d28.env
cd ~/SC-500/IaC/day-28-sentinel-data-tiers
sed -i "s|<your object id: az ad signed-in-user show --query id -o tsv>|$ME|" main.bicepparam
az bicep build --file main.bicep
az deployment sub what-if -l $LOC -n d28-bicep -f main.bicep -p main.bicepparam
```

### 12.2 Deploy

```bash
az deployment sub create -l $LOC -n d28-bicep -f main.bicep -p main.bicepparam
OUT=$(az deployment sub show -n d28-bicep --query properties.outputs -o json); echo $OUT | jq
```

A new Sentinel workspace starts its own 31-day trial (up to 20 workspaces per tenant).

### 12.3 Send the records and prove the routing

```bash
EP=$(echo $OUT | jq -r .logsIngestionEndpoint.value); IMM=$(echo $OUT | jq -r .dcrImmutableId.value)
sleep 300   # role propagation on the new DCR
./send-records.sh "$EP" "$IMM"
```

After 10–15 minutes, in the replay workspace's **Logs**:

```kusto
union withsource=Table AppSecEvents_CL, AuditEvidence_CL
| summarize Rows = count(), Types = make_set(EventType) by Table
```

Expected: `AppSecEvents_CL` = 2 rows (WafBlock High, PromptInjection Critical); `AuditEvidence_CL` = 1 row (Audit). Query the Basic table on its own (Basic logs cannot be unioned with Analytics tables):

```kusto
AppSecVerbose_CL
| summarize Rows = count()
```

Expected: 5 rows.

### 12.4 Teardown

```bash
az group delete -n rg-sc500-sec-bicep-cc --yes --no-wait
# only if you set connectAzureActivity=true:
az monitor diagnostic-settings subscription delete --name sc500-activity-to-bicep-law --yes
az group show -n rg-sc500-sec-bicep-cc 2>/dev/null || echo "deleted"
```

---

## Part 13: Production notes

**Workspace design**
- One Sentinel workspace per region/tenant boundary unless data residency or billing forces more. Use **resource-context RBAC** or table-level RBAC for teams that should see only their own logs.
- Turn off local auth (`disableLocalAuth`) and use Entra for every ingestion path. Use **Private Link + AMPLS + DCE** for ingestion from private networks.
- Use the Azure Policy initiative for Activity logs and diagnostic settings so new subscriptions and resources are covered automatically.

**Cost control at scale**
- Decide the tier per table **before** connecting a source. Typical split: identity, endpoint alerts, Azure Activity, WAF blocks on Analytics; firewall/flow/proxy/DNS verbose logs on the lake.
- Filter and shape at ingestion with **DCR transformations** (drop columns, drop noisy events) instead of paying to store them.
- Move to a **commitment tier** (from 100 GB/day) once daily volume is steady. You can raise it any time and lower it every 31 days.
- Alert on ingestion anomalies: a scheduled query on `Usage` comparing today with the 7-day average.

**Operations**
- Enable **SentinelHealth** and **SentinelAudit**, and alert on connector failures.
- Keep analytics rules, DCRs and table retention in Bicep (like this folder), deployed through CI with `what-if`. Use **Repositories** in Sentinel or the content-as-code pattern for rules and workbooks.
- Data lake in production: accept that offboarding needs support, plan which tables are lake-only, and use KQL jobs to promote summaries into Analytics for detections.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| Defender portal has no **Microsoft Sentinel** menu | Workspace not connected, or your account lacks a Sentinel role on it | 1.2; give yourself Sentinel Contributor on the RG |
| *Connect a workspace* is greyed out | Sentinel not yet added to the workspace | 1.1 first |
| Trial not shown | This workspace or tenant already used the trial, or the 20-workspace limit was reached | Expect pay-as-you-go; the 0.2 GB cap limits it to about US$1/day |
| `send-records.sh` returns 403 | Role not propagated or assigned on the wrong resource | Wait 10 min; role must be on the **DCR** |
| 204 but no rows | First ingestion into a new table is slow, or the payload columns do not match the stream | Wait 15 min; check the DCR **JSON view** stream columns match the script |
| 413 / payload errors | Body over 1 MB, or not a JSON array | Send an array; keep batches small |
| `table update` fails on `SecurityIncident` | Table not created yet | Generate an incident/alert first (Day 29) |
| `Usage` shows billable `AzureActivity` | Data sent through a custom path, not the free connector table | Use the subscription diagnostic setting into `AzureActivity` |
| `AuditLogs` empty after connecting Entra ID | Takes up to 30 min; or only sign-in logs were ticked | Tick **Audit logs** |

---

## Evidence checklist

Copy [`templates/evidence-log.md`](../../templates/evidence-log.md) to `labs/completed/day-28.md` and attach:

- [ ] Cost checkpoint at start and end
- [ ] Sentinel onboarded (`onboardingStates` = default) and the workspace shown as **Primary** in the Defender portal, region Canada Central
- [ ] Trial start/end dates; daily cap 0.2 GB; workspace retention 90 days
- [ ] Sentinel role table and `az role assignment list` output at RG scope
- [ ] Content hub inventory table
- [ ] `AzureActivity` rows, `SecurityAlert` sample alert rows, `AuditLogs` rows; connector status Connected
- [ ] DCE, DCR immutable ID (redacted), HTTP 204, 5 rows in `AppSecEvents_CL`
- [ ] Tier comparison table; retention table output from 7
- [ ] Data lake decision record
- [ ] `Usage` and `SentinelHealth` query results
- [ ] Failure test matrix filled in
- [ ] Bicep replay: routing query results and deletion proof (if you ran it)

Redact subscription IDs, workspace IDs, DCR immutable IDs and ingestion URIs.

---

## Sources

- [Sentinel billing and free trial](https://learn.microsoft.com/azure/sentinel/billing) · [Sentinel pricing](https://www.microsoft.com/security/pricing/microsoft-sentinel/) · [Sentinel in the Defender portal](https://learn.microsoft.com/azure/sentinel/microsoft-sentinel-defender-portal) · [Transition timeline to the Defender portal](https://techcommunity.microsoft.com/t5/microsoft-sentinel-blog/update-new-timeline-for-transitioning-sentinel-experience-to/ba-p/4490464)
- [Roles and permissions in Sentinel](https://learn.microsoft.com/azure/sentinel/roles) · [Content hub](https://learn.microsoft.com/azure/sentinel/sentinel-solutions-deploy)
- [Azure Activity connector](https://learn.microsoft.com/azure/sentinel/data-connectors/azure-activity) · [Connect Defender for Cloud alerts](https://learn.microsoft.com/azure/sentinel/connect-defender-for-cloud) · [Defender for Cloud sample alerts](https://learn.microsoft.com/azure/defender-for-cloud/alert-validation) · [Connect Microsoft Entra ID](https://learn.microsoft.com/azure/sentinel/connect-azure-active-directory)
- [Logs Ingestion API overview](https://learn.microsoft.com/azure/azure-monitor/logs/logs-ingestion-api-overview) · [Tutorial: custom logs via the portal](https://learn.microsoft.com/azure/azure-monitor/logs/tutorial-logs-ingestion-portal) · [DCR transformations](https://learn.microsoft.com/azure/azure-monitor/data-collection/data-collection-transformations)
- [Data tiers and retention](https://learn.microsoft.com/azure/sentinel/manage-data-overview) · [Configure table tiers and retention](https://learn.microsoft.com/azure/sentinel/manage-table-tiers-retention) · [Basic logs](https://learn.microsoft.com/azure/azure-monitor/logs/logs-table-plans)
- [Data lake onboarding](https://learn.microsoft.com/azure/sentinel/datalake/sentinel-lake-onboarding) · [Sentinel health monitoring](https://learn.microsoft.com/azure/sentinel/monitor-sentinel-health)
