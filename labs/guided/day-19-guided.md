# Day 19 Guided Lab: Defender CSPM, regulatory compliance, attack paths and multicloud

> Companion to [`labs/day-19-defender-cspm.md`](../day-19-defender-cspm.md). Every objective in that lab is covered here as click-by-click portal steps, verification queries, a Bicep replay and a teardown.
> Checked against Microsoft Learn on **2026-12-05**. Portal labels drift over time. If a label differs, search the blade for the setting name used here.

| | |
|---|---|
| **Time** | About 2 hours (plus an optional 20-minute EASM add-on) |
| **Region** | Subscription-wide settings. Nothing regional is deployed except the optional EASM resource. |
| **Estimated cost** | **US$0** inside the Defender CSPM 30-day trial. **About US$0.20 per billable resource per day** if the trial was already used. Plan on **US$1 or less**. |
| **Biggest risk** | Forgetting that the trial **converts to paid automatically** after 30 days. Defender CSPM bills about US$5 per billable resource per month, and since April 2026 it can also bill Function Apps and Web Apps if *Serverless protection* is on. |

---

## Contents

0. [Prep and cost guard (15 min)](#part-0-prep-and-cost-guard-15-min)
1. [Foundational vs Defender CSPM, enable the trial (15 min)](#part-1-foundational-vs-defender-cspm-enable-the-trial-15-min)
2. [Secure Score, inventory, recommendations and MCSB (15 min)](#part-2-secure-score-inventory-recommendations-and-mcsb-15-min)
3. [Add a regulatory standard (10 min)](#part-3-add-a-regulatory-standard-10-min)
4. [Cloud Security Explorer: four risk hunts (20 min)](#part-4-cloud-security-explorer-four-risk-hunts-20-min)
5. [Attack paths (10 min)](#part-5-attack-paths-10-min)
6. [Governance: owner, due date, remediate, measure lag (15 min)](#part-6-governance-owner-due-date-remediate-measure-lag-15-min)
7. [Overprivileged access: reduce one role scope (10 min)](#part-7-overprivileged-access-reduce-one-role-scope-10-min)
8. [AWS and GCP connectors: walk-through and decision record (15 min)](#part-8-aws-and-gcp-connectors-walk-through-and-decision-record-15-min)
9. [Optional: Defender EASM on a domain you own (20 min, then delete)](#part-9-optional-defender-easm-on-a-domain-you-own)
10. [Failure test matrix](#part-10-failure-test-matrix)
11. [Teardown and cost check](#part-11-teardown-and-cost-check)
12. [Bicep replay](#part-12-bicep-replay)
13. [Production notes](#part-13-production-notes)
14. [Troubleshooting](#troubleshooting) and [evidence checklist](#evidence-checklist)

---

## Objective map

| Lab objective (from `day-19-defender-cspm.md`) | Where it is done | Evidence |
|---|---|---|
| 1. Compare Foundational vs Defender CSPM, confirm trial and agentless components | Part 1 | Plan settings screenshot + `freeTrialRemainingTime` |
| 2. Secure Score, inventory, recommendations, governance rules, MCSB | Part 2, Part 6 | Score query output, MCSB view |
| 3. Add a regulatory standard, label contractual vs legal controls | Part 3 | Regulatory compliance view + control classification table |
| 4. Cloud Security Explorer: internet exposure, public PaaS, high-privilege identities, secrets/sensitive data | Part 4 | Four saved queries (screenshots) + Resource Graph cross-check |
| 5. Attack paths, or explain prerequisites without manufacturing exposure | Part 5 | Attack path list or prerequisite explanation |
| 6. Assign a recommendation to an owner with a due date, remediate, record lag | Part 6 | Governance assignment, before/after status, timestamps |
| 7. Overprivileged access findings, reduce one role scope | Part 7 | Before/after `az role assignment list` |
| 8. AWS and GCP connector walk-through, or decision record | Part 8 | Screenshots up to Review + decision record |
| 9. Optional EASM on an owned domain, then delete | Part 9 | Billable asset count + deletion proof |
| Cleanup plan for multicloud/EASM and the plan itself | Part 11 | Pricing query showing the intended tier |

---

## Budget and cost estimate

| Item | Price used (check **Environment settings > Defender plans** for your figure) | Lab usage | Estimate |
|---|---|---|---:|
| Foundational CSPM | Free | Always on | US$0 |
| Defender CSPM | About **US$5 per billable resource per month**, billed hourly. 30-day free trial the first time the plan is enabled on a subscription. | Trial: US$0. No trial: billable resources × about US$0.17/day | **US$0** (trial) / about US$1 (5 resources, 1 day, no trial) |
| Billable resources today | Running VMs, storage accounts **that have a blob container or file share**, SQL servers. Deallocated VMs are not billed. | Count them in 0.3 | |
| Serverless protection component | Bills Function Apps and Web Apps since 2026-04-01 | **Leave off** | US$0 |
| Regulatory standard (PBMM initiative) | Azure Policy audit assignments are free | 1 assignment | US$0 |
| Cloud Security Explorer, attack paths, governance | Included in Defender CSPM | | US$0 |
| AWS / GCP connector | Not created (walk to Review only). If you do connect: one trial per AWS account / GCP project, then Defender CSPM bills EC2, S3, RDS | 0 | US$0 |
| Defender EASM (optional) | 30-day free trial on your first EASM resource, then billed per approved billable asset per day | 1 domain, deleted same session | US$0 |
| **Total** | | | **US$0 to US$1** |

Your plan cap for Day 19 is **US$1**.

**Rules for this lab**

1. Check the trial **before** you enable anything (0.3). If the trial was already used and you have more than about 10 billable resources, do Parts 1 to 7 in one sitting and switch the plan off at the end.
2. Do not enable *Serverless protection* or *Serverless containers* in the plan settings. They add billable resource types you do not need today.
3. Do not create internet exposure to make an attack path appear.

---

## What you will look at

```mermaid
flowchart LR
    subgraph Sub["Lab subscription"]
      R["Existing resources<br/>(storage, Key Vault, SQL, App Service,<br/>stopped AKS, ACR)"]
    end
    R -->|"Azure Resource Graph"| F["Foundational CSPM (free)<br/>Secure Score, MCSB, recommendations"]
    R -->|"agentless scan + cloud security graph"| D["Defender CSPM (trial)<br/>Explorer, attack paths, CIEM,<br/>sensitive data, governance, compliance"]
    D --> G["Governance rule<br/>owner + due date"]
    D --> C["Regulatory compliance<br/>MCSB + Canada Federal PBMM"]
    D -. "walk-through only" .-> M["AWS / GCP connectors"]
    D -. "optional" .-> E["Defender EASM<br/>(owned domain only)"]
    D -->|"alerts + attack path emails"| N["Security contact"]
```

---

## Part 0: Prep and cost guard (15 min)

### 0.1 Cost checkpoint
Open **Cost Management > Cost analysis > Daily costs** and fill in the checkpoint block in your evidence log ([format](../../docs/cost-control.md#daily-cost-checkpoint)). Confirm the Day 16–18 AKS cluster is **stopped** (`az aks show -g rg-sc500-aks-cc -n <cluster> --query powerState.code -o tsv` returns `Stopped`).

### 0.2 Cloud Shell variables
Open **Cloud Shell (Bash)** and save today's values to a file:

```bash
cat > ~/d19.env <<'EOF'
export SUB_ID=$(az account show --query id -o tsv)
export LOC=canadacentral
export RG_SEC=rg-sc500-sec-cc
export LAB_EMAIL=CHANGE_ME         # a lab mailbox you can read
export OWNER_UPN=CHANGE_ME         # Day 2 test user (or your lab account) who will own a recommendation
EOF
nano ~/d19.env
source ~/d19.env
az extension add --name resource-graph --only-show-errors
```

### 0.3 Trial and billable-resource check (do this before Part 1)
```bash
source ~/d19.env
# Current plans, tiers and remaining trial time
az graph query -q "securityresources
| where type == 'microsoft.security/pricings'
| project plan=name, tier=tostring(properties.pricingTier), subPlan=tostring(properties.subPlan),
          trialLeft=tostring(properties.freeTrialRemainingTime)
| order by plan asc" -o table

# Resources Defender CSPM would bill
az graph query -q "resources
| where type in~ ('microsoft.compute/virtualmachines','microsoft.compute/virtualmachinescalesets','microsoft.storage/storageaccounts','microsoft.sql/servers','microsoft.dbforpostgresql/flexibleservers','microsoft.dbformysql/flexibleservers')
| extend power=tostring(properties.extended.instanceView.powerState.code)
| project name, type, resourceGroup, power" -o table
```

How to read it:

- `CloudPosture` with `tier = Free` and `trialLeft` empty or a value like `P30D` means the trial is still available.
- `trialLeft = PT0S` on a `Free` tier means the trial was already used, so enabling bills immediately.
- Count storage accounts that hold at least one blob container or file share, plus running VMs and SQL servers. Multiply by about US$0.17 for a one-day cost without a trial.

---

## Part 1: Foundational vs Defender CSPM, enable the trial (15 min)

### 1.1 Compare the two layers (fill into your evidence)

| Capability | Foundational CSPM (free) | Defender CSPM (paid) |
|---|:---:|:---:|
| Asset inventory, Secure Score, recommendations, MCSB, remediation, workflow automation, export | ✔ | ✔ |
| Regulatory compliance standards beyond MCSB | | ✔ |
| Cloud Security Explorer (risk hunting) and attack path analysis | | ✔ |
| Agentless VM vulnerability and **secrets** scanning | | ✔ |
| Sensitive data discovery (DSPM) for storage and databases | | ✔ |
| Permissions management (CIEM): inactive / overprovisioned identities | | ✔ |
| Governance rules (owners, due dates, grace period) | | ✔ |
| Internet exposure analysis, EASM insights, critical asset protection | | ✔ |
| AI, API and serverless posture | | ✔ |
| Runtime threat detection (alerts) | | Neither. That is the **workload protection** plans on Day 20. |

> Since 2026-10-27, **new** subscriptions start with Foundational CSPM off. Your subscription is older, so it is already on. If you build a new subscription at work, opt in explicitly.

### 1.2 Enable Defender CSPM
1. **Microsoft Defender for Cloud > Management > Environment settings**.
2. Expand the tenant and select your **subscription**.
3. On **Defender plans**, find **Cloud Security Posture Management (CSPM)**. Note the trial icon next to it before you change anything.
4. Set **Defender CSPM** to **On**.
5. Select **Settings** in the *Monitoring coverage* column for that row and set the components:

| Component | Setting | Why |
|---|---|---|
| Agentless scanning for machines | **On** | Vulnerability and secrets scanning without an agent. Needs a running VM to produce findings. |
| Agentless discovery for Kubernetes | **On** | Graph data for the stopped AKS cluster. |
| Registry access / container registry vulnerability assessment | **On** | ACR image findings feed attack paths. |
| Sensitive data discovery | **On** | Needed for the "sensitive data" hunt in Part 4. |
| Permissions management (CIEM) | **On** | Needed for Part 7. |
| API security posture | Off | Day 25 topic. |
| Serverless protection | **Off** | Would add the Day 13 Web App and Function as billable resources. |
| Serverless containers | **Off** | Same reason (Container Apps / ACI). |

6. **Continue > Save**.

### 1.3 Verify
```bash
az security pricing show -n CloudPosture \
  --query "{tier:pricingTier, trialLeft:freeTrialRemainingTime, ext:extensions[].{name:name,on:isEnabled}}" -o jsonc
```
Expected: `tier: Standard`, `trialLeft` around `P30D` (or `PT0S` if no trial), and the extensions you set to On showing `True`.

> **Defender portal equivalent:** since May 2026 Defender for Cloud is also in the Defender portal (`security.microsoft.com` > **Cloud security**, with attack paths under **Exposure management**). The Azure portal steps here still work. Use whichever your workplace standardizes on, but learn both for the exam.

---

## Part 2: Secure Score, inventory, recommendations and MCSB (15 min)

### 2.1 Secure Score
1. **Defender for Cloud > General > Overview**: note the Secure Score.
2. Select it to open **Secure score**. Record the score and the three controls with the most potential score increase.

```bash
az graph query -q "securityresources
| where type == 'microsoft.security/securescores'
| project current=properties.score.current, max=properties.score.max, percent=properties.score.percentage" -o table
```

### 2.2 Inventory
**Defender for Cloud > General > Inventory**. Filter **Resource type = Storage accounts**, then add the filter **Unhealthy**. Open one storage account and look at the **Recommendations** and **Installed applications / Agent monitoring** tabs. Record how many resources are unhealthy by type.

### 2.3 Recommendations by risk
**Defender for Cloud > General > Recommendations**. With Defender CSPM on, the list is ordered by **risk level** (it uses the cloud security graph: exposure, data sensitivity, lateral movement). Group by **Risk level**, then by **Resource type**. Pick three recommendations and note *why* each has its risk level (the **Risk factors** column).

```bash
az graph query -q "securityresources
| where type == 'microsoft.security/assessments'
| where properties.status.code == 'Unhealthy'
| summarize unhealthy=count() by severity=tostring(properties.metadata.severity)
| order by unhealthy desc" -o table
```

### 2.4 Microsoft cloud security benchmark (MCSB)
**Defender for Cloud > Cloud Security > Regulatory compliance** (or **Security posture > Regulatory compliance**). Select **Microsoft cloud security benchmark**. Expand **NS. Network Security** and **IM. Identity Management**. Note one failing control in each, and the recommendations behind it.

---

## Part 3: Add a regulatory standard (10 min)

NCES is a BC nonprofit. **Canada Federal PBMM** is a federal government cloud profile. NCES is not legally bound by it, but government-funded programs often adopt it as a **contractual** baseline. That is the framing to document.

### 3.1 Add the standard
1. **Defender for Cloud > Regulatory compliance > Manage compliance policies** (top bar). In the Defender portal the path is **Cloud security > Security policies / standards**.
2. Select your **subscription > Security policies** (or **Security standards**).
3. Find **Canada Federal PBMM** and set it to **On**. Save.

The assignment is an Azure Policy initiative with audit effects only. It changes nothing on your resources.

```bash
source ~/d19.env
az policy assignment list --query "[?contains(policyDefinitionId,'4c4a5f27-de81-430b-b4e5-9cbd50595a87')].{name:name,display:displayName}" -o table
az policy state trigger-scan --no-wait     # speeds up the first evaluation (it can still take 30 min to a few hours)
```

### 3.2 Classify the controls (evidence table)
When the PBMM tab appears in **Regulatory compliance**, expand three control families and fill in:

| Control (PBMM ID) | Mapped Azure recommendation | Status | Contractual choice or legal requirement for NCES? | Why |
|---|---|---|---|---|
| AC-2 Account management | | | Contractual | PBMM is chosen by funders/contracts, not BC law |
| SC-7 Boundary protection | | | Contractual | |
| AU-6 Audit review | | | Contractual, and also supports BC FIPPA breach duties | Logging supports a legal duty, but the control set is a contractual choice |

Write one line under the table: *"Passing PBMM in Defender for Cloud shows Azure-side technical evidence only. It is not a certification, and it does not cover NCES processes or the customer-responsibility controls."*

```bash
az graph query -q "securityresources
| where type == 'microsoft.security/regulatorycompliancestandards'
| project standard=name, state=tostring(properties.state), passed=toint(properties.passedControls), failed=toint(properties.failedControls)" -o table
```

---

## Part 4: Cloud Security Explorer: four risk hunts (20 min)

Open **Defender for Cloud > Cloud Security Explorer** (Defender portal: **Exposure management > Attack surface > Explorer** or **Cloud security > Cloud security explorer**). Each query is built as *resource type* + *conditions*. Use **+** to add a condition. Save each query (**Save query**) and screenshot the result.

> The graph needs time after the plan is enabled. If a query returns nothing, check again after 1–2 hours before deciding there are no results.

| # | Hunt | Build it like this | What to record |
|---|---|---|---|
| Q1 | Internet-exposed resources | Select the template **Internet exposed** (or *Exposure > Is internet exposed* condition) on **All resources** / **Virtual machines** / **Storage accounts** | Count, and for each: is it meant to be public? |
| Q2 | Public PaaS endpoints | **Storage accounts** (then repeat for **Key vaults** and **SQL servers**) with condition **Allows public access** / **Is internet exposed** | Which accounts still allow public network access |
| Q3 | High-privilege identities | **Identities and access > Microsoft Entra users / service principals / managed identities** with condition **Has permissions to > Subscription** and **Is privileged** (or *High privileged*) | Who can change the whole subscription |
| Q4 | Secrets / sensitive data | **Storage accounts** with condition **Contains sensitive data**; and **Virtual machines** with **Contains secrets** (needs agentless scanning on a running VM) | Usually empty in this lab (synthetic data, no running VM). Record "no results" and why. |

### 4.1 Cross-check with Azure Resource Graph (works even without the paid plan)
```bash
# Q2: PaaS that still allows public network access
az graph query -q "resources
| where type in~ ('microsoft.storage/storageaccounts','microsoft.keyvault/vaults','microsoft.sql/servers','microsoft.web/sites','microsoft.containerregistry/registries')
| extend publicNetwork=tostring(properties.publicNetworkAccess), blobAnonymous=tostring(properties.allowBlobPublicAccess)
| project name, type, resourceGroup, publicNetwork, blobAnonymous
| order by type asc" -o table

# Q3: Owner / Contributor / User Access Administrator at subscription scope
az graph query -q "authorizationresources
| where type == 'microsoft.authorization/roleassignments'
| extend roleId=tostring(split(properties.roleDefinitionId,'/')[-1]), scope=tostring(properties.scope),
         principalId=tostring(properties.principalId), principalType=tostring(properties.principalType)
| where roleId in ('8e3af657-a8ff-443c-a75c-2fe8c4bcb635','b24988ac-6180-42a0-ab88-20f7382dd24c','18d7d88d-d35e-4fb5-a5c3-7773c20a72d9')
| extend role=case(roleId=='8e3af657-a8ff-443c-a75c-2fe8c4bcb635','Owner',roleId=='b24988ac-6180-42a0-ab88-20f7382dd24c','Contributor','User Access Administrator')
| where scope =~ strcat('/subscriptions/', subscriptionId)
| project role, principalType, principalId" -o table
```
`publicNetwork` empty on a storage account means the default, which is **Enabled**. That is a finding.

---

## Part 5: Attack paths (10 min)

1. **Defender for Cloud > Recommendations > Attack path analysis** (Defender portal: **Exposure management > Attack surface > Attack paths**).
2. If paths exist: open the highest risk one. Record the entry point, each hop, the target, and the **Remediation** tab. Note which single recommendation would break the path.
3. If the list is empty, that is the expected result for this lab. Write the explanation below in your evidence. Do **not** open ports or make data public to create a path.

**Why there are probably no attack paths today**

| Prerequisite | Your lab state |
|---|---|
| An **entry point**: internet-exposed VM, AKS node or container with an exploitable vulnerability, or an exposed credential | Day 14 VM is deleted (Day 15), AKS is stopped, App Service is behind Easy Auth |
| A **finding the graph can chain**: high-severity CVE, secret on disk, overprivileged identity | Agentless scanning needs a **running** VM or a pushed image |
| A **target**: sensitive data or a critical asset | Synthetic data is not classified as sensitive unless sensitive-data discovery finds patterns |
| Time: graph refresh and scanning take up to **24 hours** after enabling | Plan was enabled today |

```bash
az graph query -q "securityresources
| where type == 'microsoft.security/attackpaths'
| project path=tostring(properties.displayName), risk=tostring(properties.riskLevel)" -o table
```

Check again on Day 26, when the Foundry resources exist and the AI attack paths can appear.

---

## Part 6: Governance: owner, due date, remediate, measure lag (15 min)

### 6.1 Pick a recommendation you can fix safely in minutes
In **Recommendations**, search for one of these (first one that is Unhealthy wins):

| Recommendation | Quick fix |
|---|---|
| *Storage account public access should be disallowed* | `az storage account update -g <rg> -n <acct> --allow-blob-public-access false` |
| *Storage accounts should prevent shared key access* | `az storage account update -g <rg> -n <acct> --allow-shared-key-access false` (only on an account no app uses with keys) |
| *Secure transfer to storage accounts should be enabled* | `az storage account update -g <rg> -n <acct> --https-only true` |
| *Subscriptions should have a contact email address for security issues* | Step 6.4 (security contact) |

Get its **assessment key** (you need it for the Bicep replay):
```bash
az graph query -q "securityresources
| where type == 'microsoft.security/assessments' and properties.status.code == 'Unhealthy'
| where properties.displayName has 'public access should be disallowed'
| project key=name, rec=tostring(properties.displayName), resource=tostring(properties.resourceDetails.Id)" -o table
```

### 6.2 Assign an owner and due date
1. Open the recommendation. Select the unhealthy resource, then **Assign owner & set due date** (or **Take action > Assign owner**).
2. **Owner**: `$OWNER_UPN`. **Due date**: today + 7 days. **Apply grace period**: **On**. **Notifications**: on.
3. **Save**. Record the time.

### 6.3 Create a governance rule (scales the same idea)
1. **Defender for Cloud > Environment settings > subscription > Governance rules > Create governance rule**.
2. **Name** `SC-500 D19 - Pathfinder posture owner`, **Priority** `100`, **Scope**: subscription.
3. **Conditions**: **By specific recommendations**, select the recommendation from 6.1 (or **By severity: High** to see the scale option).
4. **Owner**: **By email address** = `$OWNER_UPN` (production: **By resource tag** `owner`).
5. **Remediation timeframe**: 14 days, **Grace period** on, **Email notifications** to owner on, manager off.
6. **Create**. Then **Apply to existing recommendations** when prompted.

### 6.4 Security contact
**Environment settings > subscription > Email notifications**: add `$LAB_EMAIL`, **All users with the following roles = Owner**, **Notify about alerts with the following severity = High**, **Notify about attack paths with risk level = Critical**. Save.

### 6.5 Remediate and measure the lag
Run the quick fix from 6.1. Then record:

| Event | Time |
|---|---|
| Fix applied (CLI returned) | |
| Resource property changed in ARG (`az graph query -q "resources \| where name =~ '<acct>' \| project properties.allowBlobPublicAccess"`) | usually < 1 min |
| Recommendation shows **Healthy** for that resource | often 30 min to 24 h |
| Secure Score changes | after the recommendation flips, on the next score calculation |
| Governance assignment shows **Completed** | follows the recommendation |

```bash
# Re-run until the status flips
az graph query -q "securityresources
| where type == 'microsoft.security/assessments' and name == '<assessment key>'
| where properties.resourceDetails.Id has '<acct>'
| project status=tostring(properties.status.code), changed=tostring(properties.status.statusChangeDate)" -o table
```

Write one sentence on the lag: *Posture is evaluated on a schedule, so a fix can be correct for hours before Defender reports it. Verify the property directly first, then wait for the recommendation.*

---

## Part 7: Overprivileged access: reduce one role scope (10 min)

### 7.1 Look at the CIEM findings
In **Recommendations**, search for:
- *Permissions of inactive identities in your Azure subscription should be revoked*
- *Overprovisioned identities in subscriptions should be investigated to reduce the Permission Creep Index (PCI)*

CIEM compares granted permissions with **90 days** of activity, so a new trial often shows few or no findings on day one. If none appear, use the Q3 output from 4.1.

### 7.2 Reduce one scope (safe pattern: add narrow, test, then remove broad)
Pick an assignment that is broader than needed. Good candidates: a Day 2/3 test user with **Contributor** on the subscription, or a lab managed identity with Contributor on a whole RG when it only reads one resource. **Never** touch your own Owner assignment or the break-glass account.

```bash
source ~/d19.env
P=<principal object id from Q3>
az role assignment list --assignee $P --all -o table              # BEFORE (screenshot)

# Example: Contributor at subscription -> Reader at subscription + Contributor only on the app RG
az role assignment create --assignee-object-id $P --assignee-principal-type User \
  --role "Contributor" --scope /subscriptions/$SUB_ID/resourceGroups/rg-sc500-app-cc
az role assignment create --assignee-object-id $P --assignee-principal-type User \
  --role "Reader" --scope /subscriptions/$SUB_ID
az role assignment delete --assignee $P --role "Contributor" --scope /subscriptions/$SUB_ID

az role assignment list --assignee $P --all -o table              # AFTER (screenshot)
```
Use `--assignee-principal-type ServicePrincipal` for a managed identity. In production, this change goes through PIM (Day 3) as an eligible assignment rather than a permanent one.

---

## Part 8: AWS and GCP connectors: walk-through and decision record (15 min)

Do not create a connector unless you own an AWS account or GCP project that you can delete. The walk-through stops at **Review and generate**.

### 8.1 AWS
1. **Environment settings > + Add environment > Amazon Web Services**.
2. **Account details**: connector name `aws-nces-demo`, onboarding **Single account** (a **Management account** onboards the whole organization through a StackSet), AWS account ID, region. **Scan interval** 12 h (default).
3. **Select plans**: note what each costs. Foundational CSPM is free. **Defender CSPM** bills EC2, S3 and RDS. Servers, Containers and Databases are separate plans. Open **Configure** on Defender CSPM and note the components (agentless scanning, sensitive data discovery, permissions management) and that each needs IAM permissions.
4. **Configure access**: **Default access** (broad read) vs **Least privilege access** (only what each enabled plan needs). Choose **Least privilege**. Deployment method: **CloudFormation**. Note the **template** it generates: an OIDC identity provider that trusts Defender for Cloud, and IAM roles per plan (for example `DefenderForCloud-Cspm`, `DefenderForCloud-DataSecurityPostureDB`, `DefenderForCloud-Ciem`).
5. Stop at **Review and generate**. Screenshot, then **Cancel**.

### 8.2 GCP
1. **+ Add environment > Google Cloud Platform**.
2. **Organization** vs **Single project**. Enter project number and ID.
3. **Select plans** (same pattern; GCP Defender CSPM covers Compute, Cloud Storage and Cloud SQL).
4. **Configure access**: the portal generates a **gcloud script** to run in GCP Cloud Shell. It creates a **workload identity federation** pool and provider plus service accounts per plan. No long-lived keys are stored in Azure.
5. Stop at **Review and generate**. Screenshot, then **Cancel**.

### 8.3 Decision record
Copy [`templates/decision-record.md`](../../templates/decision-record.md) to `labs/completed/day-19-multicloud.md`:

| Field | NCES answer |
|---|---|
| Decision | Do not connect AWS/GCP in the POC. NCES has no workloads there. |
| If later connected | Least-privilege access, CloudFormation StackSet from the management account (AWS) / organization-level script (GCP), Defender CSPM only at first |
| Data collected | Configuration metadata, and with CSPM components: disk snapshots (agentless scanning), object samples (sensitive data), IAM activity (CIEM) |
| Data residency note | Scan data is processed by Defender for Cloud. Confirm the region against NCES's data-in-Canada requirement before enabling sensitive data discovery on S3 / Cloud Storage |
| Cost trigger | One free trial per AWS account / GCP project, then per-resource billing |
| Cleanup | Delete the connector in Defender, then delete the CloudFormation stack / gcloud resources (OIDC provider, roles, WIF pool) on the other cloud |

---

## Part 9: Optional: Defender EASM on a domain you own

Only do this with a domain you registered yourself. Scanning third-party domains without permission is not allowed. Skip it if you do not own a domain; Defender CSPM's built-in internet exposure analysis covers the exam objective.

1. Portal search **Microsoft Defender EASM > + Create**. RG `rg-sc500-sec-cc`, name `easm-sc500-d19`, region **East US** (or the nearest offered). **Review + create**. The first EASM resource gets a **30-day free trial**.
2. Open it. **Discovery > Create custom discovery group**: name `nces-owned`, seed: **Domain** = your domain only. Exclude anything you do not own. **Run discovery**. It can take hours to days.
3. **Inventory**: look at discovered hosts, IPs, certificates, and their **State** (Candidate vs Approved). Only **Approved Inventory** is billable.
4. **Manage > Billable assets**: record the count.
5. Delete before you forget:

```bash
source ~/d19.env
az resource list -g $RG_SEC --resource-type Microsoft.Easm/workspaces -o table
az resource delete -g $RG_SEC -n easm-sc500-d19 --resource-type Microsoft.Easm/workspaces
az resource list -g $RG_SEC --resource-type Microsoft.Easm/workspaces -o table   # empty
```

---

## Part 10: Failure test matrix

| # | Test | Command / place | Expected | Actual |
|---|---|---|---|---|
| 1 | Plan really on, with the components you chose | 1.3 | `Standard`, chosen extensions `True`, serverless not enabled | |
| 2 | Standard assigned, audit only | 3.1 `az policy assignment list` | 1 PBMM assignment, no resources changed | |
| 3 | User without Security Reader cannot see recommendations | Sign in as a Day 2 user with no Azure role, open Defender for Cloud | No subscriptions shown | |
| 4 | Governance assignment visible to the owner | Owner signs in > Recommendations > **Owner** filter | Assignment with due date | |
| 5 | Fix applied but status lags | 6.5 timeline | Property changes in < 1 min, recommendation later | |
| 6 | Removed broad role really gone | 7.2 AFTER list | No subscription-scope Contributor | |
| 7 | Narrow role still works | As that user: `az group show -n rg-sc500-app-cc` works, `az group create -n test-deny -l canadacentral` fails | Allowed / denied | |
| 8 | No attack path manufactured | Part 5 | Explanation recorded, no new public exposure | |
| 9 | No connector or EASM resource left behind | Part 11 queries | Empty | |

---

## Part 11: Teardown and cost check

### 11.1 Decide what happens to Defender CSPM

| Your trial state (0.3) | Action now |
|---|---|
| Trial active and you will do Day 26 **before** it ends | Keep it on. Put a calendar reminder **2 days before** the trial end date (enable date + 30 days) to switch it off. |
| Trial active but Day 26 is more than 30 days away | Switch it off now and turn it on again for the Day 26 session (the trial does not restart; budget about US$1 for that day). |
| No trial (`PT0S`) | **Switch it off now.** |

Turn it off: **Environment settings > subscription > Defender plans > Defender CSPM = Off > Save**, or:
```bash
az security pricing create -n CloudPosture --tier free
az security pricing show -n CloudPosture --query pricingTier -o tsv     # Free
```

### 11.2 Keep (free)
The PBMM assignment, the governance rule, the security contact, and the saved explorer queries. Day 30 removes them. To remove the standard now: **Manage compliance policies > subscription > Canada Federal PBMM > Off**.

### 11.3 Prove nothing billable was created
```bash
source ~/d19.env
az resource list --resource-type Microsoft.Easm/workspaces -o table              # empty
az rest --method get --url "https://management.azure.com/subscriptions/$SUB_ID/providers/Microsoft.Security/securityConnectors?api-version=2023-10-01-preview" --query "value[].name"   # []
```

**End-of-day cost check:** **Cost Management > Cost analysis**, group by **Meter**, last 7 days. Look for any *Defender CSPM* meter. Inside the trial it is US$0. Record the checkpoint block.

---

## Part 12: Bicep replay

Folder: [`IaC/day-19-defender-cspm`](../../IaC/day-19-defender-cspm)

```
main.bicep         subscription scope: Defender CSPM plan (switch, default off), security contact,
                   Canada Federal PBMM assignment (audit), governance rule for chosen recommendations
main.bicepparam    your values (no secrets)
```

There is no resource group. Every item is a subscription setting, so **deleting the deployment does not undo anything**. Teardown is explicit (12.3).

### 12.1 Validate (free)
```bash
source ~/d19.env
cd ~/SC-500/IaC/day-19-defender-cspm
nano main.bicepparam     # emails, owner, and the assessment key from 6.1 in governanceAssessmentKeys
az bicep build --file main.bicep
az deployment sub what-if -l $LOC -n d19-bicep -f main.bicep -p main.bicepparam
```
The what-if should show the security contact as *Modify* or *NoChange* (same `default` object you edited in the portal), and the PBMM assignment and governance rule as *Create*, because Bicep uses its own names. To avoid two PBMM assignments, either switch the standard off in the portal first (3.1 in reverse) or pass `-p assignPbmmStandard=false`.

### 12.2 Deploy
```bash
# Free settings only (plan untouched):
az deployment sub create -l $LOC -n d19-bicep -f main.bicep -p main.bicepparam
# Include the plan (only if you decided in 11.1 to keep it on):
az deployment sub create -l $LOC -n d19-bicep -f main.bicep -p main.bicepparam -p enableDefenderCspm=true
```
When `enableDefenderCspm=false`, the template does not touch the plan at all. That way a redeploy never switches off a plan you turned on in the portal.

### 12.3 Teardown
```bash
source ~/d19.env
az security pricing create -n CloudPosture --tier free
az policy assignment delete -n sc500-d19-pbmm
RULE=$(az deployment sub show -n d19-bicep --query properties.outputs.governanceRuleName.value -o tsv)
[ -n "$RULE" ] && az rest --method delete --url "https://management.azure.com/subscriptions/$SUB_ID/providers/Microsoft.Security/governanceRules/$RULE?api-version=2022-01-01-preview"
az deployment sub delete -n d19-bicep
```
Leave the security contact. It is free, and Day 20 alerts use it.

---

## Part 13: Production notes

- **Turn on Defender CSPM where the graph has something to connect.** Its value is risk prioritization: exposure + vulnerability + identity + data. On a subscription with real VMs, AKS and data stores it pays for itself in triage time. On a near-empty subscription Foundational CSPM is enough.
- **Govern with tags, not names.** Use governance rules with **owner by resource tag** (`owner`, `costCenter`), plus an Azure Policy that requires the tag. Set realistic timeframes by severity (for example Critical 7 days, High 14, Medium 30) and use the grace period while teams onboard.
- **Pick standards on purpose.** Assign the standards your contracts, insurers or regulators require, record each as *legal*, *contractual* or *internal*, and do not present Defender's compliance dashboard as an audit certificate. It shows Azure-side evidence only.
- **Attack paths are the work queue.** Review Critical/High attack paths weekly, fix the *choke-point* recommendation that breaks the most paths, and use **critical asset** classification so paths to crown-jewel data rank higher.
- **Automate the hand-off.** Workflow automation (Logic App) or continuous export to Log Analytics / Event Hubs sends new attack paths and recommendations to your ticketing system and to Sentinel (Day 28).
- **Least privilege for the scanners.** For AWS/GCP use the least-privilege templates and organization-level onboarding. Review the generated IAM roles in a pull request like any other IaC.
- **Watch the billing surface.** Serverless protection and serverless containers add Function Apps, Web Apps, Container Apps and Lambda as billable resources. Turn them on only where the posture data is used.
- **IaC for settings too.** Keep pricings, contacts, standards and governance rules in Bicep (like this folder), deployed per subscription through a pipeline with `what-if`. Use Azure Policy `Configure Microsoft Defender CSPM to be enabled` (DeployIfNotExists) at management-group scope so new subscriptions do not miss it.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| Cloud Security Explorer or Attack paths says *requires Defender CSPM* | Plan not saved, or you are on another subscription | 1.3 query; check the subscription filter in the top bar |
| Explorer returns nothing | Graph not built yet | Wait 1–2 hours after enabling; up to 24 h for agentless scan results |
| PBMM not in Regulatory compliance | Policy evaluation pending | `az policy state trigger-scan`, wait up to a few hours |
| *Assign owner* button greyed out | Missing **Security Admin** (or Owner) role | Use your Owner account |
| Governance rule not applied to existing items | You skipped **Apply to existing recommendations** | Edit the rule and apply it |
| No CIEM recommendations | CIEM needs activity history; component off | Check the component in 1.2; use the ARG query in 4.1 meanwhile |
| `az role assignment delete` deletes nothing | Wrong scope string | Copy the scope exactly from `az role assignment list --assignee $P --all` |
| Bicep governance rule fails with a condition error | Assessment key wrong or missing | Re-run the 6.1 query and paste the GUID from the `key` column |
| Bicep `what-if` wants to change the security contact | The portal saved different notification settings | Accept it, or match the param values to the portal |

---

## Evidence checklist

Copy [`templates/evidence-log.md`](../../templates/evidence-log.md) to `labs/completed/day-19.md` and attach:

- [ ] Cost checkpoint at start and end, plus the trial state from 0.3
- [ ] Foundational vs Defender CSPM table (1.1) and the plan components screenshot (1.2)
- [ ] Secure Score value, top controls, MCSB failing controls
- [ ] PBMM in Regulatory compliance + the contractual/legal classification table
- [ ] Four Cloud Security Explorer queries (or "no results" with reason) + ARG cross-check
- [ ] Attack path details, or the prerequisite explanation table
- [ ] Governance assignment (owner, due date), governance rule, and the remediation lag timeline
- [ ] Role assignment before/after
- [ ] AWS and GCP screenshots at **Review and generate** + the multicloud decision record
- [ ] EASM billable assets and deletion proof (if done)
- [ ] Final Defender CSPM state and the reminder date if it stays on

Redact tenant/subscription IDs, principal object IDs, emails and AWS/GCP account numbers.

---

## Sources

- [CSPM in Defender for Cloud (plan comparison, billable resources)](https://learn.microsoft.com/azure/defender-for-cloud/concept-cloud-security-posture-management) · [Enable Defender CSPM](https://learn.microsoft.com/azure/defender-for-cloud/tutorial-enable-cspm-plan)
- [Foundational CSPM opt-in change (2026-10-27)](https://learn.microsoft.com/azure/defender-for-cloud/foundational-cspm-opt-in) · [Free trial behavior](https://learn.microsoft.com/azure/defender-for-cloud/free-trial)
- [Defender for Cloud pricing](https://azure.microsoft.com/pricing/details/defender-for-cloud/) · [Cost calculator](https://learn.microsoft.com/azure/defender-for-cloud/cost-calculator)
- [Regulatory compliance dashboard](https://learn.microsoft.com/azure/defender-for-cloud/regulatory-compliance-dashboard) · [Canada Federal PBMM initiative](https://learn.microsoft.com/azure/governance/policy/samples/canada-federal-pbmm)
- [Cloud Security Explorer](https://learn.microsoft.com/azure/defender-for-cloud/how-to-manage-cloud-security-explorer) · [Attack paths](https://learn.microsoft.com/azure/defender-for-cloud/how-to-manage-attack-path)
- [Governance rules](https://learn.microsoft.com/azure/defender-for-cloud/governance-rules) · [Governance rules REST API](https://learn.microsoft.com/rest/api/defenderforcloud/governance-rules/create-or-update)
- [Permissions management (CIEM)](https://learn.microsoft.com/azure/defender-for-cloud/permissions-management)
- [Connect AWS](https://learn.microsoft.com/azure/defender-for-cloud/quickstart-onboard-aws) · [Connect GCP](https://learn.microsoft.com/azure/defender-for-cloud/quickstart-onboard-gcp)
- [Defender EASM overview](https://learn.microsoft.com/azure/external-attack-surface-management/overview) · [EASM billable assets](https://learn.microsoft.com/azure/external-attack-surface-management/understanding-billable-assets)
- [Pricings REST API (extension names)](https://learn.microsoft.com/rest/api/defenderforcloud/pricings/get) · [What's new in Defender for Cloud](https://learn.microsoft.com/azure/defender-for-cloud/release-notes)
