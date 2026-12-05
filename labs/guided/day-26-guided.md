# Day 26 Guided Lab: Defender for AI Services and the Data and AI security dashboard

> Companion to [`labs/day-26-defender-ai-dashboard.md`](../day-26-defender-ai-dashboard.md). Uses the Day 21 Foundry resource, the Day 22 guardrail, and Day 25's gateway logs. Defender CSPM was started on Day 19.
> Checked against Microsoft Learn and the Azure Retail Prices API on **2026-12-05**. Dashboard widgets and alert names change often. If a label differs, search Defender for Cloud for the feature named here.

| | |
|---|---|
| **Time** | About 2 hours, plus up to 24 hours for inventory and posture data to fill in |
| **Region** | Subscription-wide plans; the AI resource is in East US 2 |
| **Estimated cost** | **US$0** during the trials (details in [Budget](#budget-and-cost-estimate)). Day cap in the plan: US$2. |
| **Biggest risk** | Trials ending silently. Defender for AI's trial lasts **30 days or 75 billion scanned tokens**, Defender CSPM's trial started on Day 19. Both must be switched off on Day 30. Second risk: switching on **Purview data security for AI interactions**, which is billed separately. Leave it off. |

---

## Contents

0. [Prep and "before" coverage snapshot (15 min)](#part-0-prep-and-before-coverage-snapshot-15-min)
1. [How the AI protection layers fit (5-minute read)](#part-1-how-the-ai-protection-layers-fit)
2. [Enable Defender CSPM and Defender for AI Services (15 min)](#part-2-enable-defender-cspm-and-defender-for-ai-services-15-min)
3. [Suspicious prompt evidence (10 min)](#part-3-suspicious-prompt-evidence-10-min)
4. [Data and AI security dashboard (25 min)](#part-4-data-and-ai-security-dashboard-25-min)
5. [Sample AI alerts (10 min)](#part-5-sample-ai-alerts-10-min)
6. [Triage one alert end to end (25 min)](#part-6-triage-one-alert-end-to-end-25-min)
7. [Before/after coverage comparison (10 min)](#part-7-beforeafter-coverage-comparison-10-min)
8. [Optional: AI model security (preview)](#part-8-optional-ai-model-security-preview)
9. [Failure test matrix](#part-9-failure-test-matrix)
10. [Teardown and cost check](#part-10-teardown-and-cost-check)
11. [Bicep replay](#part-11-bicep-replay)
12. [Production notes](#part-12-production-notes)
13. [Troubleshooting](#troubleshooting), [evidence checklist](#evidence-checklist)

---

## Objective map

| Lab objective (from `day-26-defender-ai-dashboard.md`) | Where | Evidence |
|---|---|---|
| 1. Enable Defender CSPM and Defender for AI Services | Part 2 | Plans page |
| 2. Record AI trial (30 days, 75B tokens), keep traffic tiny | 2.3 | Trial note with end date |
| 3. Suspicious prompt evidence after reading privacy behaviour, synthetic only | Part 3 | Setting + privacy note |
| 4. Do not enable Purview data security for AI interactions | 3.2 | Screenshot showing Off |
| 5. Dashboard: AI inventory, public endpoints, coverage, recommendations, attack paths, alerts + XDR handoff | Part 4 | Dashboard screenshots + notes per widget |
| 6. Sample AI alerts, no live malicious event | Part 5 | Sample alerts list |
| 7. Triage one sample: resource, prompt evidence, identity, gateway path, containment, monitoring query | Part 6 | Triage record |
| 8. Coverage before/after | Parts 0.3 and 7 | Two snapshots |
| Optional AML model security | Part 8 | |
| Required explanation: partial coverage is not a broken dashboard | 4.7 | Your notes |
| Keep AI plan until capstone; delete AML; no implicit Purview PAYG | Part 10 | |

---

## Budget and cost estimate

| Item | Price used | Lab usage | Estimate |
|---|---|---|---:|
| Defender for AI Services | **Free trial: 30 days, capped at 75 billion scanned tokens**. After that it bills per 1K tokens scanned (see the Defender plans page for the current rate). | Lab traffic: well under 1 million tokens | US$0 |
| Defender CSPM | Trial started on Day 19 (30 days) | already on | US$0 until the trial ends |
| Sample alerts | free | 1 batch | US$0 |
| Model calls for the optional real-alert check (6.6) | `gpt-4.1-mini` tokens | 2 calls | < US$0.01 |
| Optional AML workspace (Part 8) | workspace free; its storage account, Key Vault and App Insights bill cents per day | < 1 day | < US$0.10 |
| Purview data security for AI interactions | separate Purview licence / pay-as-you-go | **not enabled** | US$0 |
| **Total** | | | **US$0 (plan on US$0.10 with Part 8)** |

---

## Architecture

```mermaid
flowchart LR
    subgraph SUB["Lab subscription"]
        F["Foundry aif-sc500-case-SUFFIX<br/>gpt-41-mini + guardrail"]
        ST["Storage, SQL, Key Vault<br/>(Days 9-11)"]
    end
    subgraph MDC["Defender for Cloud"]
        CSPM["Defender CSPM (Day 19 trial)<br/>AI-SPM: inventory, recommendations,<br/>attack paths, security explorer"]
        AIP["Defender for AI Services<br/>runtime threat detection<br/>+ prompt evidence"]
        DASH["Data and AI security dashboard"]
        AL["Security alerts"]
    end
    F -->|"prompts/responses analysed<br/>(Prompt Shields signals + threat intel)"| AIP --> AL
    F & ST --> CSPM --> DASH
    AL --> DASH
    AL --> XDR["Defender XDR incidents<br/>(Sentinel from Day 28)"]
    PV["Purview data security for AI<br/>(OFF: separate licence)"] -.-x AIP
```

---

## Part 0: Prep and "before" coverage snapshot (15 min)

### 0.1 Cost checkpoint
Confirm APIM from Day 25 is deleted and purged:
```bash
source ~/d21.env
az apim list -o table; az apim deletedservice list -o table      # both empty
```

### 0.2 Current plan state
```bash
az security pricing list --query "value[?name=='AI' || name=='CloudPosture' || name=='StorageAccounts' || name=='KeyVaults' || name=='Arm'].{plan:name, tier:pricingTier, trialLeft:freeTrialRemainingTime, enabledOn:enablementTime}" -o table
```
Day 20 may already have switched **AI** on. If so, its trial started then: note the remaining time. If it was on during Days 22 to 24, your attack tests may already have produced **real** alerts; Part 6 uses them.

### 0.3 "Before" snapshot
Take screenshots *before* changing anything (if both plans are already on, record that and skip to Part 3):
- **Defender for Cloud > Environment settings > (subscription) > Defender plans**: the plans table.
- **Defender for Cloud > Data and AI security** (dashboard): the coverage tiles for AI services.
- **Defender for Cloud > Inventory**, filter **Resource type = Azure AI services** (or Cognitive Services): note the Foundry and Content Safety resources and their "Defender coverage" column.

---

## Part 1: How the AI protection layers fit

| Layer | Product | What it does | Day |
|---|---|---|---|
| Inline prevention | Foundry guardrails + APIM content safety | Block harmful content and prompt attacks in the request path | 22, 25 |
| Pre-release testing | Evaluations, AI Red Teaming Agent | Measure quality, safety, attack success before release | 23, 24 |
| **Posture (AI-SPM)** | **Defender CSPM** | Discover AI resources and models (AI BOM), flag misconfigurations (public endpoints, keys enabled, no private link), find **attack paths** through AI resources and grounding data | **26** |
| **Runtime threat protection** | **Defender for AI Services** | Analyse prompts and responses at runtime with Prompt Shields signals and Microsoft threat intelligence, raise **security alerts** (jailbreak, data leakage, credential theft, suspicious access) | **26** |
| Data security | Purview DSPM for AI | Sensitive-data policies on AI interactions (separate licence) | not used |
| SOC | Defender XDR, Sentinel | Incidents, correlation, response | 26, 28 to 30 |

Defender for AI Services is **detection and response**, not a guardrail: it does not block requests inline. It currently scans **text** tokens only, for Azure OpenAI and Azure AI model inference deployments.

---

## Part 2: Enable Defender CSPM and Defender for AI Services (15 min)

**Defender for Cloud > Environment settings > (your subscription) > Defender plans**

### 2.1 Defender CSPM
Row **Cloud Security Posture Management (CSPM)**:
- **Defender CSPM: On** (already on since Day 19; confirm).
- **Settings** (Monitoring coverage): make sure **Sensitive data discovery** and **Agentless scanning for machines** are On, as set on Day 19. Sensitive data discovery feeds the dashboard's data section.

### 2.2 Defender for AI Services
Row **AI services: On**. Then **Save** at the top of the page.

```bash
az security pricing show -n AI --query "{tier:pricingTier, trialLeft:freeTrialRemainingTime, extensions:extensions[].{name:name, on:isEnabled}}" -o jsonc
```

### 2.3 Record the trial
Write in the evidence log: *"Defender for AI Services trial: 30 days or 75 billion scanned tokens, whichever comes first. Billing starts if the token cap is reached within 30 days. Trial remaining on <date>: <value>. Lab traffic Days 21 to 26: well under 1M tokens. Disable on Day 30."* Add the end date to your calendar.

---

## Part 3: Suspicious prompt evidence (10 min)

### 3.1 Read the privacy behaviour first
- **Off:** Defender still analyses prompts and responses for threats, but alert evidence is **masked**.
- **On:** the suspicious prompt and response snippets that triggered an alert are shown in the alert, in the Azure portal, the Defender portal, and any connected partner integration (for example Sentinel from Day 28).

That means anyone who can read security alerts can read those snippets. In production, that needs a data-handling decision (who reads alerts, retention, regional storage). Here every prompt is synthetic, so turn it on.

**AI services row > Settings > Enable user prompt evidence: On > Continue > Save.**

### 3.2 Leave Purview off (screenshot it)
In the same **Settings** pane, **Enable data security for AI interactions** stays **Off**. It requires a separate Microsoft Purview licence or pay-as-you-go billing, and Microsoft is moving Foundry's Purview configuration to a new method. Write: *"Purview data security for AI interactions not enabled: separate licensing decision, not approved for this lab."*

**AI model security** stays Off unless you do the optional Part 8.

---

## Part 4: Data and AI security dashboard (25 min)

**Defender for Cloud > Data and AI security** (dashboard). Some tiles fill within an hour; posture data and inventory can take up to 24 hours after enabling plans. If tiles are empty, do Parts 5 and 6 and come back.

For each area, take a screenshot and write two lines: what it shows for your lab, and what it would mean in production.

### 4.1 Overview and coverage
The overview counts data and AI resources in four groups (storage, managed databases, hosted databases, **AI services**) and shows whether each is **fully, partially or not protected** by Defender CSPM, Defender for Storage, Defender for Databases and AI threat protection. Expected: the Foundry resource and the Content Safety resource under AI services, **protected** once AI threat protection is on.

### 4.2 AI inventory (AI discovery)
Open the AI section ("AI closer look" / AI discovery). Expected: **aif-sc500-case-<SUFFIX>**, its deployment **gpt-41-mini**, and the Content Safety resource. Also try **Cloud Security Explorer** templates for AI (for example *"AI workloads and models in use"*) and run one.

### 4.3 Public endpoints
Look for **internet-exposed** AI resources and resources used for grounding. Expected: the Foundry resource is internet-exposed (public network access enabled, Day 21 lab choice). Note it as a known, accepted lab risk with the Day 21 private-endpoint design as the production fix.

### 4.4 Recommendations and prioritized findings
Open the **Top issues** list or **Recommendations** filtered to **AI services**. Typical findings for this lab:

| Recommendation (wording varies) | Status in lab | Why |
|---|---|---|
| Azure AI Services resources should restrict network access | Unhealthy | public network access enabled |
| Azure AI Services resources should use Azure Private Link | Unhealthy | no private endpoint |
| Azure AI Services resources should have key access disabled | **Healthy** | Day 21 2.3 disabled local auth |
| Diagnostic logs in Azure AI services resources should be enabled | **Healthy** | Day 21 2.4 |

Pick one unhealthy item and write the remediation (link to the Day 21 decision record). Do not remediate today; Days 27 to 30 still use the public endpoint.

### 4.5 Data and AI attack paths
**Defender for Cloud > Attack path analysis**, filter by AI or by the Foundry resource. In a small lab there may be **no** AI attack path. That is a valid result: attack paths need a chain (for example an internet-exposed VM with a vulnerability and an identity that can reach a storage account used for grounding). Record "no AI attack paths found" and explain why.

### 4.6 Alerts and Defender XDR handoff
The **Top issues** alerts tile groups alerts by MITRE ATT&CK tactic. Defender for Cloud alerts also flow into **Defender XDR** ([security.microsoft.com](https://security.microsoft.com) > **Incidents & alerts**), where they correlate with identity and endpoint signals. Check that the sample alerts from Part 5 appear there too.

### 4.7 Required explanation (write it in your evidence)
> Full Data and AI dashboard coverage needs Defender CSPM (with sensitive data discovery), Defender for Storage, Defender for Databases and Defender for AI Services. In this lab some of those plans are in trial, off, or have nothing to scan, so tiles show **partial** coverage or empty sections. Partial coverage reflects which plans and resources exist, not a broken dashboard.

---

## Part 5: Sample AI alerts (10 min)

**Defender for Cloud > Security alerts > Sample alerts** (toolbar)
- Subscription: the lab subscription
- Defender plans: **AI Services** (untick everything else)
- **Create sample alerts**

After a few minutes, filter **Security alerts** by **Resource type = AI services** (or search "sample"). Each sample alert is labelled as a sample. Typical AI alert types include jailbreak attempts (detected, or blocked by Prompt Shields), sensitive data exposure, credential theft attempts, access from suspicious IPs or Tor, and anomalous tool or model use.

Also check from Cloud Shell:
```bash
az graph query -q "securityresources | where type == 'microsoft.security/locations/alerts' | where properties.Status == 'Active' | where tostring(properties.AlertType) startswith 'AI.' or tostring(properties.ProductComponentName) =~ 'AI' | project time=todatetime(properties.TimeGeneratedUtc), alert=tostring(properties.AlertDisplayName), severity=tostring(properties.Severity), resource=tostring(properties.ResourceIdentifiers[0].AzureResourceId) | order by time desc" -o table
```

---

## Part 6: Triage one alert end to end (25 min)

Choose a jailbreak alert: a **real** one if Days 22 to 24 generated it, otherwise a **sample**. Fill this triage record:

### 6.1 Validate the resource
- Which resource and deployment? Does it match `aif-sc500-case-<SUFFIX>` / `gpt-41-mini`? (Sample alerts can reference a placeholder resource; note it.)
- Is the resource in the expected subscription, RG and region? Tags `dataClass=synthetic-only`?

### 6.2 Prompt evidence handling
- Is the prompt snippet visible (evidence On) or masked?
- Who can see it? Check who holds **Security Reader / Security Admin** on the subscription.
- Classify the snippet: synthetic? Any real personal data? (There must be none.)
- Do not copy prompt evidence into tickets or chat; reference the alert ID.

### 6.3 Identity
- Which identity called the model? Real alerts include the caller (user principal, app ID or managed identity) and source IP. For APIM traffic it is APIM's managed identity, so you need the gateway logs for the real user.
- Check that identity's roles: `az role assignment list --assignee <id> --all -o table`.

### 6.4 Gateway path: did it go through APIM?
Day 25's APIM is deleted, but its logs stayed in the workspace:
```kusto
// Calls that reached Foundry: AI resource logs
AzureDiagnostics
| where TimeGenerated > ago(7d) and ResourceProvider == "MICROSOFT.COGNITIVESERVICES"
| summarize Calls = count(), FirstSeen = min(TimeGenerated), LastSeen = max(TimeGenerated) by CallerIPAddress, OperationName, ResultSignature
| order by Calls desc
```
```kusto
// Calls that came through the gateway in the same window
ApiManagementGatewayLogs
| where TimeGenerated > ago(7d)
| summarize Calls = count(), Blocked = countif(ResponseCode in (401, 403, 429)), LastSeen = max(TimeGenerated) by CallerIpAddress, ResponseCode
```
If the alert's caller IP appears in the Foundry logs but **not** in the gateway logs, the call bypassed the gateway. In the lab that is expected (your Cloud Shell called Foundry directly on Days 21 to 24). In production that is a finding: Day 25 Part 11.3 is the fix.

### 6.5 Containment (decide, do not execute)
| Option | When | Command / place |
|---|---|---|
| Disable the offending identity or app credentials | caller compromised | Entra: disable user / remove app secret |
| Remove its Foundry / OpenAI role | over-privileged caller | `az role assignment delete …` |
| Tighten the guardrail (blocking level, add a blocklist) | attack technique got through | Day 22 Part 6 |
| Lower the APIM token quota for that caller, or block it | abuse through the gateway | Day 25 policy |
| Disable public network access | direct bypass | Day 21 Part 7 design |

Write which option you would choose and why.

### 6.6 Monitoring query (detection engineering)
Write a query that would catch a repeat. If Defender alerts are exported to the workspace (Sentinel from Day 28 or **continuous export**), use `SecurityAlert`:
```kusto
SecurityAlert
| where TimeGenerated > ago(1d)
| where ProductComponentName =~ "AI" or AlertType startswith "AI."
| summarize Alerts = count(), Types = make_set(AlertName) by CompromisedEntity, bin(TimeGenerated, 1h)
```
Until then, keep the Resource Graph query from Part 5 in your runbook.

*Optional real-alert check (2 calls, only if Defender for AI was on before today):* rerun `python ask.py --file ../data/d22-attacks.jsonl --only A01,A09 --out /tmp/d26.jsonl` from the Day 21 scripts folder. These are the same synthetic jailbreak prompts already used on Day 22, not a new malicious event. Within about an hour Defender may raise a *"jailbreak attempt blocked by Prompt Shields"* alert with your prompt evidence. If nothing appears, record that: detections are threshold- and intelligence-based, and a lab is not obliged to trigger them.

---

## Part 7: Before/after coverage comparison (10 min)

Repeat the 0.3 screenshots (plans, dashboard AI coverage tile, inventory coverage column) at the end of the session, and again at the start of Day 27 when posture data has refreshed:

| Item | Before | After (today) | After (next day) |
|---|---|---|---|
| Defender for AI Services | Off / On since Day 20 | On + prompt evidence | |
| AI resources protected (dashboard) | | | |
| AI recommendations listed | | | |
| AI attack paths | | | |
| AI alerts (sample + real) | 0 | | |

---

## Part 8: Optional: AI model security (preview)

Only if time permits. AI model security scans models registered in **Azure Machine Learning registries/workspaces** for issues such as unsafe serialization and malware. Scans can be delayed, and private-link configurations may be unsupported.

1. **Defender plans > AI services > Settings > AI model security: On > Continue > Save.**
2. **Azure Machine Learning > + Create** workspace `mlw-sc500-d26` in `rg-sc500-ai-eus2` (East US 2). It also creates a storage account, Key Vault and Application Insights. **No compute.**
3. Register one tiny, benign model: in Cloud Shell, create a 1 KB text "model" file and register it:
   ```bash
   az extension add -n ml -y
   echo "sc500 benign placeholder model" > ~/benign-model.txt
   az ml model create -g $RG_AI -w mlw-sc500-d26 -n sc500-benign --version 1 --path ~/benign-model.txt --type custom_model
   ```
4. Check the model in **Defender for Cloud > Inventory** / AI model findings later (can take hours).
5. **Delete the same day:**
   ```bash
   az ml workspace delete -g $RG_AI -n mlw-sc500-d26 --all-resources --permanently-delete --yes
   az resource list -g $RG_AI --query "[?contains(name,'mlwsc500') || contains(name,'mlw-sc500')].name" -o tsv   # expect empty
   ```
Never upload malware, real models with secrets, or anything from an untrusted source.

---

## Part 9: Failure test matrix

| # | Test | Expected | Actual |
|---|---|---|---|
| 1 | AI plan state | Standard, trial remaining recorded | |
| 2 | Prompt evidence | On, privacy note written | |
| 3 | Purview data security for AI interactions | **Off** | |
| 4 | Foundry resource in AI inventory | Listed | |
| 5 | "Key access disabled" recommendation | Healthy | |
| 6 | "Restrict network access" recommendation | Unhealthy (accepted lab risk, production fix documented) | |
| 7 | Sample AI alerts | Visible in Defender for Cloud and Defender XDR | |
| 8 | Triage record complete (6.1 to 6.6) | Yes | |
| 9 | Gateway bypass identified in logs | Foundry logs show calls not in APIM logs | |
| 10 | Optional AML workspace deleted | `az resource list` shows nothing | |

---

## Part 10: Teardown and cost check

**Keep until Day 30:** Defender for AI Services (with prompt evidence) and Defender CSPM. Day 30's capstone uses AI alerts.

**Delete today:** the optional AML workspace (Part 8). Dismiss sample alerts when your evidence is captured (**Security alerts > select > Change status > Dismissed**) so they do not confuse Day 28's Sentinel incidents.

**Day 30 reminder (copy into your Day 30 checklist):**
```bash
az deployment sub create -l eastus2 -n d26-defender-ai-off -f ~/SC-500/IaC/day-26-defender-ai/main.bicep -p aiPlanEnabled=false
az security pricing show -n AI --query pricingTier -o tsv     # Free
```

**End-of-day cost check:** **Cost Management > Cost analysis** grouped by **Service name**: *Microsoft Defender for Cloud* should show US$0 for AI (trial). Record the checkpoint block.

---

## Part 11: Bicep replay

Folder: [`IaC/day-26-defender-ai`](../../IaC/day-26-defender-ai)

```
main.bicep   subscription scope: Microsoft.Security/pricings 'AI' (Standard/Free) + AIPromptEvidence extension
```
Defender CSPM is deliberately **not** in this template. Redeploying the `CloudPosture` pricing without its full extension list could switch off the extensions configured on Day 19 (sensitive data discovery, agentless scanning). Keep one owner for each plan's configuration.

```bash
cd ~/SC-500/IaC/day-26-defender-ai
az bicep build --file main.bicep
az deployment sub what-if -l eastus2 -n d26-defender-ai -f main.bicep          # shows no change if the portal already enabled it
az deployment sub create  -l eastus2 -n d26-defender-ai -f main.bicep
az security pricing show -n AI --query "{tier:pricingTier, ext:extensions[].{n:name,on:isEnabled}}" -o jsonc
```
Disable (Day 30): `-p aiPlanEnabled=false`.

---

## Part 12: Production notes

- **Turn on Defender for AI Services everywhere AI runs**, by policy (Azure Policy *"Configure Microsoft Defender for AI Services to be enabled"* or the subscription-level plan at management-group scope through IaC).
- **Prompt evidence is a data decision.** Agree with privacy/legal who can read alert evidence, how long it is kept and where. Restrict Security Reader. If evidence must stay off, analysts still get alerts with masked content.
- **Route alerts to the SOC.** Defender XDR incidents plus the Sentinel Defender for Cloud connector (Day 28). Build analytics rules that join AI alerts with APIM and Foundry logs, as in Part 6, so the analyst sees the real user behind the gateway's managed identity. Pass end-user context (user ID, app) in requests so Defender and Purview can attribute it.
- **Fix posture findings with policy, not tickets.** Deny public network access and local auth on AI Services, require diagnostic settings, and track the AI recommendations in Secure Score.
- **Use AI-SPM inventory as your AI BOM.** It shows which models, deployments and grounding data stores exist, which is the starting point for governance reviews and red-team scoping.
- **Purview DSPM for AI** is the right tool for sensitive-data policies on prompts (DLP, insider risk, audit). Budget for it separately and use the new Foundry configuration method.
- **Budget the trial end.** After 30 days or 75B tokens, AI threat protection bills per 1K scanned tokens. Model the cost from your token volumes (APIM token metrics from Day 25) before rollout.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| Dashboard empty or partial | Data refresh delay, or plans/resources missing | Wait up to 24 h; read 4.7 |
| No AI resources in inventory | Microsoft.Security not registered, or CSPM still scanning | `az provider register -n Microsoft.Security`; wait |
| Sample alerts not created | No AI resource in the subscription, or the AI plan is off | Part 2.2; Foundry resource must exist |
| Prompt evidence masked | Setting off, or alert raised before you enabled it | Part 3.1; only new alerts carry evidence |
| `az graph query` not found | Resource Graph extension missing | `az extension add -n resource-graph` |
| `SecurityAlert` table missing | Alerts not exported to the workspace yet | Sentinel connector (Day 28) or continuous export |
| AML delete leaves resources | Workspace dependencies kept | Use `--all-resources --permanently-delete` |

---

## Evidence checklist

Copy [`templates/evidence-log.md`](../../templates/evidence-log.md) to `labs/completed/day-26.md` and attach:

- [ ] Cost checkpoint at start and end
- [ ] Plans page before and after, trial note with end date
- [ ] Prompt evidence On + privacy note; Purview Off screenshot
- [ ] Dashboard screenshots with two lines per area (4.1 to 4.6) and the 4.7 explanation
- [ ] Sample alerts list (portal and Resource Graph) and XDR view
- [ ] Triage record (6.1 to 6.6) with containment decision and monitoring query
- [ ] Before/after coverage table
- [ ] Optional: AML model registration and deletion proof
- [ ] Failure test matrix

Redact subscription and tenant IDs, and never paste prompt evidence outside the alert.

---

## Sources

- [AI threat protection](https://learn.microsoft.com/azure/defender-for-cloud/ai-threat-protection) · [Enable Defender for AI Services](https://learn.microsoft.com/azure/defender-for-cloud/ai-onboarding) · [Alerts for AI services](https://learn.microsoft.com/azure/defender-for-cloud/alerts-ai-workloads)
- [Data and AI security dashboard](https://learn.microsoft.com/azure/defender-for-cloud/data-aware-security-dashboard-overview)
- [AI model security](https://learn.microsoft.com/azure/defender-for-cloud/ai-model-security)
- [Defender for Cloud pricing](https://azure.microsoft.com/pricing/details/defender-for-cloud/) · [Defender trial behaviour](https://learn.microsoft.com/azure/defender-for-cloud/free-trial)
- [Microsoft.Security pricings template reference](https://learn.microsoft.com/azure/templates/microsoft.security/pricings)
