# Day 1 Guided Lab: Subscription safety and landing zone

> Companion to [`labs/day-01-subscription-safety.md`](../day-01-subscription-safety.md). Every objective in that lab is covered here as portal steps, verification commands, a Bicep replay and production notes.
> **You completed Day 1 on 2026-08-18** ([evidence log](../completed/day-1.md)). Your seven resource groups, three budgets and provider registrations already exist. Use this guide as a reference, to redo a step, or to close the two follow-ups from your log. Nothing here deletes a persistent resource.
> Checked against Microsoft Learn on **2026-12-05**. Portal labels drift. If a label differs, search the blade for the setting name used here.

| | |
|---|---|
| **Time** | 45 minutes as a state check and follow-up closeout (90 to 120 minutes as a full redo) |
| **Region** | Canada Central (`canadacentral`), plus East US 2 (`eastus2`) for synthetic AI only |
| **Estimated cost** | **US$0.** Resource groups, tags, budgets, anomaly alerts and provider registration have no consumption charge. |
| **Biggest risk** | Believing a budget stops spending. It only sends email. The second risk is new since August: your `DeleteAfter=2026-09-16` tag is now in the past, and your offer may no longer have a spending limit. Part 1 checks both. |

---

## Contents

0. [Prep (5 min)](#part-0-prep-5-min)
1. [Offer, credit, spending limit and quota (10 min)](#part-1-offer-credit-spending-limit-and-quota-10-min)
2. [Budgets and the anomaly alert (10 min)](#part-2-budgets-and-the-anomaly-alert-10-min)
3. [Resource providers (5 min)](#part-3-resource-providers-5-min)
4. [Landing-zone resource groups and tags (10 min)](#part-4-landing-zone-resource-groups-and-tags-10-min)
5. [Foundry quota and the AI-lane decision (5 min)](#part-5-foundry-quota-and-the-ai-lane-decision-5-min)
6. [Defender for Cloud baseline (5 min, closes follow-up 1)](#part-6-defender-for-cloud-baseline-5-min)
7. [Failure test matrix](#part-7-failure-test-matrix)
8. [Bicep replay](#part-8-bicep-replay)
9. [Production notes](#part-9-production-notes)
10. [Troubleshooting](#troubleshooting), [evidence checklist](#evidence-checklist) and [sources](#sources)

---

## Objective map

| Lab objective (from `day-01-subscription-safety.md`) | Your August status | Where it is done here | Evidence |
|---|---|---|---|
| 1. Record offer, credit, end date, spending-limit state | Done (credit not captured) | Part 1 | `quotaId` + `spendingLimit` output, credit screenshot |
| 2. Three budgets with alerts you will see | Done | Part 2.1 | Budget list |
| 2b. Anomaly alert ([cost control](../../docs/cost-control.md)) | **Failed to configure** | Part 2.2 | Alert rule, or a recorded "offer not supported" |
| 3. Register 12 providers | Done | Part 3 | `verify.sh` section 2 all PASS |
| 4. Review and run `bootstrap.sh` | Done | Part 4 | `az group list` table |
| 5. Foundry quota in East US 2 | Done | Part 5 | Quota table |
| 6. Free Trial vs PAYG decision | Done (stay on trial) | Part 1.3 and 5.2 | Decision record |
| 7. Defender baseline: Secure Score, plans, trials | **Partial** | Part 6 | Pricing table + score |
| 8. Evidence log + `DeleteAfter` tag | Done (date now stale) | Part 4.2 | Tag table with a future date |
| Verification block | Done | Part 7 + `verify.sh` | PASS lines |

Also closed here: follow-up 2 from your log (root **User Access Administrator** from "Access management for Azure resources"). Day 3 already removed it; `verify.sh` section 8 proves it stays removed.

---

## Budget and cost estimate

| Item | Price | Lab usage | Estimate |
|---|---|---|---:|
| Resource groups, tags | free | 7 groups | US$0 |
| Cost Management budgets | free | 3 existing + 1 optional | US$0 |
| Cost anomaly alert | free | 1 | US$0 |
| Provider registration | free | 12 | US$0 |
| Defender for Cloud Foundational CSPM (Secure Score) | free | read only | US$0 |
| **Total** | | | **US$0** |

Day 1 uses none of the US$180. Its job is to protect the rest of it.

---

## Architecture you control today

```mermaid
flowchart TB
  subgraph Tenant["Entra tenant (dedicated SC-500 lab)"]
    subgraph Sub["Subscription: Trial Subscription"]
      SL["Spending limit / offer (quotaId)"]
      B["Budgets: sc500-warning $100<br/>sc500-stop-build $150<br/>sc500-final-reserve $180<br/>+ optional sc500-d13-30-burn"]
      AN["Anomaly alert (daily)"]
      P["12 resource providers"]
      DFC["Defender for Cloud<br/>Foundational CSPM (free)"]
      subgraph CC["Canada Central: production-design data"]
        core[rg-sc500-core-cc]
        data[rg-sc500-data-cc]
        app[rg-sc500-app-cc]
        vm[rg-sc500-vm-cc]
        aks[rg-sc500-aks-cc]
        sec[rg-sc500-sec-cc]
      end
      subgraph EUS2["East US 2: synthetic data only"]
        ai[rg-sc500-ai-eus2]
      end
    end
  end
  B -- "email only, never stops resources" --> You((You))
  AN --> You
  SL -- "hard stop only while ON" --> Sub
```

---

## Part 0: Prep (5 min)

### 0.1 Cost checkpoint
Open **Cost Management > Cost analysis**, pick the subscription scope, and switch the view to **Daily costs**. Fill in the [daily cost checkpoint](../../docs/cost-control.md#daily-cost-checkpoint) block in your evidence log. Your August log left credit remaining and forecast blank, so capture them now.

### 0.2 Cloud Shell variables
Open **Cloud Shell (Bash)** from the portal top bar and save the variables to a file, because Cloud Shell forgets them when it times out:

```bash
cat > ~/d01.env <<'EOF'
export LOC=canadacentral
export AI_LOC=eastus2
export SUB=$(az account show --query id -o tsv)
export ALERT_EMAIL=CHANGE_ME     # a mailbox you actually read
EOF
nano ~/d01.env && source ~/d01.env
cd ~ && (git clone https://github.com/jomojay/SC-500.git 2>/dev/null || (cd SC-500 && git pull))
```

### 0.3 One-shot state check (read-only)
```bash
bash ~/SC-500/IaC/day-01-landing-zone/verify.sh | tee ~/d01-verify.txt
```
Every later part explains one section of this output and how to fix a WARN or FAIL.

---

## Part 1: Offer, credit, spending limit and quota (10 min)

### 1.1 Offer and spending limit (portal)
1. Portal search **Subscriptions** and open **Trial Subscription**.
2. On **Overview**, record **Offer**, **Offer ID** (for example `MS-AZR-0044P` is Free Trial, `MS-AZR-0003P` is pay-as-you-go) and **Status**.
3. If a blue banner says **Spending limit is on**, the subscription stops when the credit is used. If you see **Remove spending limit** or no banner, read 1.3.
4. Portal search **Cost Management + Billing > Credits** (on some offers this is **Azure credits** on the subscription overview). Record **Credit remaining** and **Expiry date**.

### 1.2 Same facts from the CLI
```bash
source ~/d01.env
az rest --method get --url "https://management.azure.com/subscriptions/$SUB?api-version=2022-12-01" \
  --query "{name:displayName,state:state,quotaId:subscriptionPolicies.quotaId,spendingLimit:subscriptionPolicies.spendingLimit}" -o table
```

| `quotaId` starts with | Meaning |
|---|---|
| `FreeTrial_` | Free Trial. `spendingLimit` should be `On`. |
| `PayAsYouGo_` | Pay-as-you-go. `spendingLimit` is `Off`. Credit may still apply, but nothing stops charges after it runs out. |
| `Sponsored_` / `MSDN_` / `AzurePass_` | Sponsorship or pass credit. Usually `On` until the credit or end date. |

### 1.3 Decision check (important in December)
A Free Trial lasts 30 days from sign-up (yours was 2026-08-18). Having US$180 available for Days 13 to 30 means the subscription or credit has changed since August. Record what you see:

- **`spendingLimit = On`:** you keep the hard stop. Budgets are early warnings.
- **`spendingLimit = Off`:** budgets are now your only warning, so do Part 2.3 (burn budget with a forecast alert) and keep the Day 30 teardown mandatory. Never remove a spending limit just to unblock one lab.

### 1.4 Regional quota (prevents surprises on Days 14 and 16)
```bash
az vm list-usage -l $LOC --query "[?name.value=='cores' || name.value=='standardBASv2Family' || name.value=='standardDASv5Family'].{family:localName,used:currentValue,limit:limit}" -o table
```
Day 14 needs 2 vCPUs of **Basv2** (B2als_v2). Days 16 to 18 need 2 to 4 vCPUs of **DASv5**. If a limit is 0, request an increase now under **Quotas > Compute**, because approval can take hours.

---

## Part 2: Budgets and the anomaly alert (10 min)

### 2.1 Review your three budgets
Portal: **Cost Management > Budgets** (scope: the subscription).

| Name | Amount | Alerts (from [cost control](../../docs/cost-control.md#day-1-controls)) | Your manual response |
|---|---:|---|---|
| `sc500-warning` | $100 | 50%, 75%, 90% actual | Review forecast, delete idle resources |
| `sc500-stop-build` | $150 | 100% actual | Stop new paid deployments; finish burst labs by simulation |
| `sc500-final-reserve` | $180 | 100% actual | Run the Day 30 teardown now |

For each budget, select it and then **Edit budget > Set alerts**. Check that **Alert recipients (email)** is a mailbox you read and that **Language** is set. To redo a missing budget: **+ Add**, Scope = subscription, **Reset period = Monthly**, Creation date = first of the current month, Expiration = a date after Day 30, Amount as above, then add the alert conditions (Type **Actual**, % of budget) and recipients.

```bash
az consumption budget list --query "[].{name:name,amount:amount,grain:timeGrain,start:timePeriod.startDate,spent:currentSpend.amount}" -o table
```

> **Why these may under-report now.** A **Monthly** budget resets to zero on the 1st. Your August budgets track one calendar month at a time, so spend that crosses December and January never adds up in one budget. Part 2.3 fixes this with one extra budget.

### 2.2 Retry the anomaly alert (closes your Day 1 finding 3)
1. **Cost Management > Cost alerts > + Add**.
2. **Alert type: Anomaly**. Name `sc500-daily-anomaly`, recipient = your lab mailbox, **Expiration** = after Day 30. Select **Create**.
3. Check it under **Cost alerts > Alert rules**.

You need **Cost Management Contributor** (Owner works) at subscription scope. Anomaly alerts exist only at subscription scope in Azure public cloud. If **Anomaly** is missing or greyed out, record "not supported for this offer". The forecast alert in 2.3 is your compensating control.

### 2.3 Recommended now: one budget for the Day 13 to 30 credit
Portal: **Cost Management > Budgets > + Add**.

| Field | Value | Why |
|---|---|---|
| Name | `sc500-d13-30-burn` | |
| Reset period | **Annually** | Does not reset at the December/January boundary |
| Creation date | 2026-12-01 | Counts only spend from the current window |
| Expiration date | 2027-12-31 | |
| Amount | 180 | Credit at the start of Day 13 |
| Alert 1 | Actual, 40% ($72) | Planned spend for Days 14 to 30 is about $71 |
| Alert 2 | Actual, 60% | Over plan: switch remaining burst labs to simulation |
| Alert 3 | Actual, 90% | Run the Day 30 teardown |
| Alert 4 | **Forecasted**, 100% | Warns about a forgotten resource before it lands |

The Bicep replay (Part 8.3) can create the same budget.

---

## Part 3: Resource providers (5 min)

Portal: **Subscriptions > Trial Subscription > Settings > Resource providers**. Filter by each name and confirm **Registered**:

`Microsoft.Security`, `Microsoft.PolicyInsights`, `Microsoft.Network`, `Microsoft.Storage`, `Microsoft.KeyVault`, `Microsoft.Sql`, `Microsoft.ContainerService`, `Microsoft.ContainerRegistry`, `Microsoft.OperationalInsights`, `Microsoft.Insights`, `Microsoft.CognitiveServices`, `Microsoft.MachineLearningServices`.

To register one that is missing, select it and then **Register**. CLI equivalent (idempotent):

```bash
for p in Microsoft.Security Microsoft.PolicyInsights Microsoft.Network Microsoft.Storage Microsoft.KeyVault Microsoft.Sql \
         Microsoft.ContainerService Microsoft.ContainerRegistry Microsoft.OperationalInsights Microsoft.Insights \
         Microsoft.CognitiveServices Microsoft.MachineLearningServices; do
  az provider register -n $p --wait >/dev/null && echo "registered $p"
done
```

Later labs register what they need themselves. For example, Day 13 adds `Microsoft.Web`, `Microsoft.App` and `Microsoft.EventGrid`, and Day 16 adds AKS preview features. **Why register explicitly?** Registration is a subscription-wide permission for that provider to create resources. Registering only what you use keeps the attack surface and the noise in Activity Log smaller. Unregistering is possible, but only when no resources of that type exist.

---

## Part 4: Landing-zone resource groups and tags (10 min)

### 4.1 What `bootstrap.sh` created
Read [`scripts/bootstrap.sh`](../../scripts/bootstrap.sh) before running it. It only creates groups (idempotent `az group create`), never compute or Defender plans. Re-running it is safe, but it **replaces** the tag set with `project/owner/environment`, which drops your `DeleteAfter` tag. Use 4.2 instead of re-running it.

```bash
az group list --tag project=sc500-30d --query "[].{name:name,location:location,deleteAfter:tags.DeleteAfter}" -o table
```

Expected (before Day 14):

| Group | Region | Purpose |
|---|---|---|
| `rg-sc500-core-cc` | canadacentral | Shared: VNets (Day 6), NSGs (Day 7), DNS zones (Day 8) |
| `rg-sc500-data-cc` | canadacentral | Storage, Key Vault, SQL (Days 9 to 11) |
| `rg-sc500-app-cc` | canadacentral | App Service, Functions, Logic App (Day 13) |
| `rg-sc500-vm-cc` | canadacentral | VM burst (Days 14 and 15, then deleted) |
| `rg-sc500-aks-cc` | canadacentral | AKS burst (Days 16 to 18, then deleted) |
| `rg-sc500-sec-cc` | canadacentral | Log Analytics and Sentinel (Days 13, 28, 29) |
| `rg-sc500-ai-eus2` | eastus2 | Synthetic-only AI (Days 21 to 26) |

### 4.2 Refresh the stale `DeleteAfter` tag
Your tag says `2026-09-16`, which has passed. A lifecycle tag in the past either triggers cleanup automation by mistake or teaches everyone to ignore the tag. Set it to after Day 30.

Portal: open each group, then **Tags**, set `DeleteAfter` = `2027-01-15`, and **Apply**. Or, for all groups at once, **Resource groups**, tick all seven, then **Assign tags**.

CLI (merges the tag and keeps the others):
```bash
for rg in $(az group list --tag project=sc500-30d --query "[].name" -o tsv); do
  az tag update --resource-id $(az group show -n $rg --query id -o tsv) --operation Merge --tags DeleteAfter=2027-01-15 -o none && echo "tagged $rg"
done
```

> **Tag drift to know about.** Some later guides tag new groups `project=sc500` instead of `sc500-30d` (Day 13 Bicep, Day 14, Day 21). The original [`teardown.sh`](../../scripts/teardown.sh) filters on `project=sc500-30d`, so Day 30 uses `scripts/day-30-final-teardown.sh`, which finds every `rg-sc500-*` group by name. Keep your seven Day 1 groups on `sc500-30d`.

### 4.3 Region separation check
```bash
az resource list --query "[?starts_with(resourceGroup,'rg-sc500') && location!='canadacentral' && location!='global' && resourceGroup!='rg-sc500-ai-eus2'].{name:name,type:type,location:location,rg:resourceGroup}" -o table
```
Expected: empty. Anything listed is a resource outside Canada that is not in the synthetic-only AI group. Move or delete it.

---

## Part 5: Foundry quota and the AI-lane decision (5 min)

### 5.1 Check quota
Portal: open [ai.azure.com](https://ai.azure.com), then **Management center** (or **Operate > Quota** in the new Foundry experience). Choose **East US 2** and the subscription. Record the TPM for `gpt-4.1-mini` (used on Day 21) and one fallback such as `gpt-4o-mini`.

CLI:
```bash
az cognitiveservices usage list -l $AI_LOC --query "[?contains(name.value,'gpt-4.1-mini') || contains(name.value,'gpt-4o-mini')].{model:name.value,used:currentValue,limit:limit}" -o table
```

### 5.2 Decision record
In August you had 50k to 500k TPM on several models, so you stayed on the trial lane. Re-record it: "Quota available (model, TPM, date). Decision: no upgrade needed for AI." If every limit is now 0, the Day 21 guide's no-quota fallback covers the objectives.

**Why only synthetic data in East US 2?** NCES requires client data to stay in approved Canadian regions. Models that are unavailable in Canada Central may be used only with synthetic data, in a group whose tags say so (`data-classification=synthetic-only`).

---

## Part 6: Defender for Cloud baseline (5 min)

This closes **follow-up 1** in your log. Capture it **before Day 14**, because Day 14 turns on Defender for Servers P2 and Day 19 turns on Defender CSPM. Do not enable anything here.

1. Portal: **Microsoft Defender for Cloud > Overview**. Record **Secure score** (percent) and the number of active recommendations.
2. **Environment settings > Trial Subscription > Defender plans**. Screenshot the plan list. Record each plan's status and any trial days left. Expected: **Foundational CSPM On (free)**, all paid plans **Off**, unless you enabled one during Days 9 to 12.
3. **Recommendations**: export to CSV (**Download CSV report**). This is your "before" picture for Day 19.

CLI version:
```bash
az security pricing list --query "value[].{plan:name,tier:pricingTier,trialLeft:freeTrialRemainingTime}" -o table
az rest --method get --url "https://management.azure.com/subscriptions/$SUB/providers/Microsoft.Security/secureScores/ascScore?api-version=2020-01-01" \
  --query "{current:properties.score.current,max:properties.score.max,percent:properties.score.percentage}" -o table
```

If a paid plan shows **Standard** and you did not mean to turn it on, record it and set it back to Free (`az security pricing create -n <plan> --tier free`) unless a later guide relies on it.

---

## Part 7: Failure test matrix

| # | Test | Command / place | Expected | Actual |
|---|---|---|---|---|
| 1 | Budget is not a cap | Explain: what happens at 101% of `sc500-stop-build`? | Email only; resources keep running | |
| 2 | Spending limit state known | Part 1.2 | `On`, or `Off` with burn budget + forecast alert in place | |
| 3 | Provider missing blocks deployment | `verify.sh` section 2 | All PASS | |
| 4 | Lifecycle tag current | `verify.sh` section 3 | No "DeleteAfter in the past" WARN | |
| 5 | No resource outside approved regions | Part 4.3 | Empty | |
| 6 | Alert recipients reachable | **Budgets > Edit > Set alerts** | Your mailbox on every budget | |
| 7 | Root elevation removed | `verify.sh` section 8 | PASS | |
| 8 | Bicep is drift-free | Part 8.2 what-if | Only `DeleteAfter` changes (or no change after 4.2) | |

---

## Part 8: Bicep replay

Folder: [`IaC/day-01-landing-zone`](../../IaC/day-01-landing-zone)

```
main.bicep        subscription scope: 7 groups + full tag set, optional burn budget, optional anomaly alert
main.bicepparam   your values (no secrets); both cost-control switches default false
verify.sh         read-only state check used in Part 0.3
```

Unlike later days, Day 1 manages the **same** groups you built in the portal, because a resource group holds nothing by itself. It never deletes a group. It also leaves your three August budgets alone, so their history and start dates stay untouched.

### 8.1 Validate (free)
```bash
source ~/d01.env
cd ~/SC-500/IaC/day-01-landing-zone
nano main.bicepparam          # set alertEmails; trim primaryGroups after Day 15/18
az bicep build --file main.bicep
```

### 8.2 What-if = drift detection
```bash
az deployment sub what-if -l $LOC -n d01-bicep -f main.bicep -p main.bicepparam
```
Read the output:

- `~ Modify` on a group's `tags.DeleteAfter` means Part 4.2 was not done (or used another date).
- `- Delete` on a tag (for example `day`) means someone added a tag by hand. **Deploying removes it**, because a group's tags in Bicep are the full set. Add the tag to `main.bicep` first if you want to keep it.
- `+ Create` on `rg-sc500-vm-cc` after Day 15 means you forgot to trim `primaryGroups`.

This "what-if before every deploy" habit is what change control looks like in an IaC pipeline.

### 8.3 Deploy (free)
```bash
az deployment sub create -l $LOC -n d01-bicep -f main.bicep -p main.bicepparam
# optional, still free: the Day 13-30 burn budget and the anomaly alert
az deployment sub create -l $LOC -n d01-bicep -f main.bicep -p main.bicepparam \
  -p deployBurnBudget=true deployAnomalyAlert=true
bash verify.sh | grep -E "WARN|FAIL" || echo "all clean"
```
If the anomaly module fails with an offer or feature error, deploy again with `deployAnomalyAlert=false` and record the compensating control (forecast alert).

### 8.4 Teardown
Nothing to remove. These are the Day 1 persistent controls. Day 30's final teardown deletes the groups. To remove only the optional extras:
```bash
az consumption budget delete --budget-name sc500-d13-30-burn
az rest --method delete --url "https://management.azure.com/subscriptions/$SUB/providers/Microsoft.CostManagement/scheduledActions/sc500-daily-anomaly?api-version=2023-11-01"
```

---

## Part 9: Production notes

1. **Budgets are signals, so wire them to action.** In a real subscription, point budget alerts at an **Action Group** (email + Teams/webhook + an Automation runbook or Logic App). The runbook can stop dev VMs or scale AKS to zero at the "stop-build" threshold. Keep that automation in dev/test only. In production, a budget should page a person, not shut down a customer-facing service.
2. **Spending limits only exist on credit offers.** Enterprise (EA/MCA) subscriptions have no hard stop. The controls there are budgets, anomaly alerts, Azure Policy (allowed SKUs and regions), and quota limits as a blunt cap.
3. **Use management groups, not one subscription.** A production landing zone (Cloud Adoption Framework / Azure Landing Zones) puts policy, RBAC and budgets on management groups such as `Platform`, `Landing Zones` > `Corp`/`Online`, and `Sandbox`. Then each workload gets its own subscription. Day 5 covers the policy side.
4. **Enforce region and tags with Policy, not convention.** Use the built-ins **Allowed locations** (Canada Central/East and `global`), **Require a tag on resource groups** (`DeleteAfter`, `owner`, `data-classification`), and **Inherit a tag from the resource group if missing**. Deny on groups and modify on resources.
5. **Tags are not security.** Anyone with Contributor can change a tag, so never base access control on tags alone. Use them for cost, ownership and lifecycle.
6. **Tie IaC to your DevSecOps pipeline.** Run `az deployment sub what-if` in the pull request (with a read-only OIDC identity), and `create` only after approval on merge (with a separate deploy identity). The what-if output becomes the change record.
7. **Elevated access is break-glass only.** "Access management for Azure resources" grants User Access Administrator at root `/` over every subscription in the tenant. Turn it on only for recovery, turn it off the same day, and alert on it. In the Activity Log the operation is `Microsoft.Authorization/elevateAccess/action`, at directory level.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| **Anomaly** alert type missing | Offer does not support anomaly detection, or you lack Cost Management Contributor | Record "not supported"; rely on the forecast alert (2.3) |
| `az consumption budget list` errors | Offer or permission limits on the Consumption API | Use **Cost Management > Budgets** in the portal |
| Budget create: "start date must be the first day of the month" | Start date is mid-month | Use the 1st of the current month |
| Budget never alerted although spend was high | Monthly reset split the spend; or recipients were not set | Annual burn budget (2.3); check **Set alerts** |
| Provider registration stuck at **Registering** | Normal; can take several minutes | `az provider show -n <ns> --query registrationState` |
| what-if shows every tag changing | Tags set by `bootstrap.sh` differ from the Bicep set | Decide the canonical set in `main.bicep`, then deploy once |
| Foundry quota page empty | Wrong region or subscription selected | Pick East US 2 and the trial subscription |

---

## Evidence checklist

Update [`labs/completed/day-1.md`](../completed/day-1.md) (or copy [`templates/evidence-log.md`](../../templates/evidence-log.md) to a new file) and attach:

- [ ] Cost checkpoint with **credit remaining and forecast** (gap in August)
- [ ] `quotaId` and `spendingLimit` output, plus the decision in 1.3
- [ ] Budget list, with recipients visible on each budget
- [ ] Anomaly alert rule, or a "not supported" screenshot (closes finding 3)
- [ ] `verify.sh` output with no FAIL
- [ ] Group table showing `DeleteAfter=2027-01-15`
- [ ] Foundry quota table and AI-lane decision
- [ ] Defender plans screenshot, Secure Score and recommendations CSV (closes follow-up 1)
- [ ] what-if output from 8.2

Redact the tenant ID, subscription ID and email addresses.

### Explain before moving on
- **Why is a budget not a hard cap?** It is an alert rule on cost data that arrives hours late. Only a spending limit, or deleting resources, stops charges.
- **What protection do you lose by moving from Free Trial to PAYG?** The spending limit. After the credit runs out, resources keep billing the card.
- **Why is East US 2 acceptable only for synthetic AI data?** Data residency. Client data must stay in approved Canadian regions; East US 2 is used only for model availability, with synthetic data.

---

## Sources

- [Azure free account](https://azure.microsoft.com/pricing/purchase-options/azure-account) · [Azure spending limit](https://learn.microsoft.com/azure/cost-management-billing/manage/spending-limit) · [Upgrade a subscription](https://learn.microsoft.com/azure/cost-management-billing/manage/upgrade-azure-subscription)
- [Create and manage budgets](https://learn.microsoft.com/azure/cost-management-billing/costs/tutorial-acm-create-budgets) · [Budgets Bicep reference](https://learn.microsoft.com/azure/templates/microsoft.consumption/budgets)
- [Identify anomalies and create anomaly alerts](https://learn.microsoft.com/azure/cost-management-billing/understand/analyze-unexpected-charges) · [Scheduled actions Bicep module](https://learn.microsoft.com/cloud-computing/finops/toolkit/bicep-registry/scheduled-actions)
- [Resource providers and types](https://learn.microsoft.com/azure/azure-resource-manager/management/resource-providers-and-types) · [Subscription limits and quotas](https://learn.microsoft.com/azure/azure-resource-manager/management/azure-subscription-service-limits)
- [Tag resources](https://learn.microsoft.com/azure/azure-resource-manager/management/tag-resources) · [Bicep what-if](https://learn.microsoft.com/azure/azure-resource-manager/bicep/deploy-what-if)
- [Elevate access for a Global Administrator](https://learn.microsoft.com/azure/role-based-access-control/elevate-access-global-admin)
- [Defender for Cloud Secure Score](https://learn.microsoft.com/azure/defender-for-cloud/secure-score-security-controls) · [Azure landing zones](https://learn.microsoft.com/azure/cloud-adoption-framework/ready/landing-zone/)
