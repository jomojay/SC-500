# Day 3 Guided Lab: PIM, Azure RBAC and custom roles

> Companion to [`labs/day-03-pim-rbac.md`](../day-03-pim-rbac.md). Every objective in that lab is covered here as portal steps, verification commands, a Bicep replay and production notes.
> **You completed Day 3 on 2026-08-20** ([evidence log](../completed/day-3.md)). The eligible assignments, the `NCES Network Diagnostics Operator` custom role and the removal of root elevation already exist. Use this guide as a reference or to redo a step. It also closes the **three items your log left open**: the PIM end-to-end activation (Part 5), the NSG write-denial test (Part 8.1) and the Key Vault metadata-vs-secret test (Part 8.2). The resources those tests need now exist from Days 7 and 10.
> Checked against Microsoft Learn on **2026-12-05**. If a portal label differs, search the blade for the setting name used here.

| | |
|---|---|
| **Time** | 60 minutes to close the open items (90 to 120 minutes as a full redo) |
| **Region** | Canada Central (the Bicep replay uses a scratch group, `rg-sc500-iam-bicep-cc`) |
| **Estimated cost** | **US$0.** Role assignments, custom roles and PIM requests are free. PIM needs an **Entra ID P2** license, and the Entra custom role needs P1. Licenses are not Azure credit. |
| **Biggest risk** | **License expiry.** If P2 came from a trial that has ended, Microsoft can remove eligible assignments and turn time-bound active ones into **permanent active**. That is the opposite of least privilege. Part 0.2 checks this first. |

---

## Contents

0. [Prep, license and current state (10 min)](#part-0-prep-license-and-current-state-10-min)
1. [Inventory standing privilege (10 min)](#part-1-inventory-standing-privilege-10-min)
2. [Scoped role model (10 min)](#part-2-scoped-role-model-10-min)
3. [Custom Azure role (10 min)](#part-3-custom-azure-role-10-min)
4. [PIM role settings (10 min)](#part-4-pim-role-settings-10-min)
5. [**PIM end-to-end: activate, approve, use, expire** (20 min, closes your open item)](#part-5-pim-end-to-end-20-min)
6. [Privileged Role Administrator vs User Access Administrator](#part-6-privileged-role-administrator-vs-user-access-administrator)
7. [Microsoft Entra custom role (10 min)](#part-7-microsoft-entra-custom-role-10-min)
8. [Deferred verifications: NSG and Key Vault (15 min)](#part-8-deferred-verifications-15-min)
9. [Remove excessive access + Bicep replay](#part-9-remove-excessive-access-and-bicep-replay)
10. [Failure test matrix](#part-10-failure-test-matrix)
11. [Production notes](#part-11-production-notes)
12. [Troubleshooting](#troubleshooting), [evidence checklist](#evidence-checklist) and [sources](#sources)

---

## Objective map

| Lab objective (from `day-03-pim-rbac.md`) | Your August status | Where it is done here | Evidence |
|---|---|---|---|
| 1. Inventory Owner/Contributor/UAA incl. inherited | Done | Part 1 | `verify-rbac.sh` section 1 |
| 2. SecOps Security Reader; Platform Ops Contributor on selected RGs; Devs Reader data / Contributor app | Done (eligible, RG-scoped variant) | Part 2 | Role matrix + section 3 and 4 |
| 3. Custom role `NCES Network Diagnostics Operator` (no NSG write) | Done | Part 3 | Role JSON, section 5 PASS |
| 4. Assign it to SecOps at `rg-sc500-core-cc` | Done (eligible) | Part 3.3 | Eligibility row |
| 5. PIM: 1 h, MFA, justification, approval by `security.operator`, notifications | Configured, not proven | Part 4 | Section 6 output |
| 6. Activate, approve, verify, expire, prove write ends | **Pending** | **Part 5** | Denied, then allowed, then denied |
| 7. Privileged Role Administrator vs User Access Administrator | Done | Part 6 | Comparison table |
| 8. Entra custom role: create, assign, remove | Done | Part 7 | Role + scoped assignment, then removal |
| 9. Remove one excessive assignment, before/after | Done (root UAA) | Part 9.1 | Before/after table |
| Verify: Check access; dev sees KV metadata, not secrets; diagnostics role cannot write NSG | **Deferred** | **Part 8** | Check access + 403 outputs |

---

## Budget and cost estimate

| Item | Price | Lab usage | Estimate |
|---|---|---|---:|
| Azure role assignments, custom roles, PIM requests | free | a few | US$0 |
| Scratch group for the Bicep replay | free (empty) | under 1 h | US$0 |
| Entra ID P2 / P1 | license, not credit | tenant | US$0 credit |
| **Total** | | | **US$0** |

---

## Authorization model

```mermaid
flowchart TB
  subgraph Entra["Microsoft Entra (directory roles)"]
    PRA["Privileged Role Administrator<br/>manages Entra roles + PIM for Entra"]
    ECR["Entra custom role<br/>microsoft.directory/* permissions"]
  end
  subgraph ARM["Azure Resource Manager (Azure RBAC)"]
    ROOT["/ (root) - UAA via elevate access: REMOVED"]
    SUB["Subscription: Owner = admin only"]
    core[rg-sc500-core-cc]
    app[rg-sc500-app-cc]
    data[rg-sc500-data-cc]
    vmaks["rg-sc500-vm-cc / rg-sc500-aks-cc"]
    sec[rg-sc500-sec-cc]
    ROOT --> SUB --> core & app & data & vmaks & sec
  end
  PO[GRP-Platform-Ops] -. "eligible Contributor" .-> core & app & vmaks
  DV[GRP-Pathfinder-Developers] -- "active Reader" --> data
  DV -. "eligible Contributor" .-> app
  SO[GRP-Cloud-SecOps] -. "eligible Security Reader (each RG)" .-> core & app & data & vmaks & sec
  SO -. "eligible NCES Network Diagnostics Operator" .-> core
  APPR["security.operator approves<br/>MFA + justification, max 1 h"] --- PO
```

Solid line = active (standing). Dotted line = PIM-eligible (activated on demand).

---

## Part 0: Prep, license and current state (10 min)

### 0.1 Cloud Shell
```bash
cat > ~/d03.env <<'EOF'
export LOC=canadacentral
export SUB=$(az account show --query id -o tsv)
export TENANT_DOMAIN=CHANGE_ME.onmicrosoft.com
export NOTIFY_EMAIL=CHANGE_ME
export SECOPS_ID=$(az ad group show -g GRP-Cloud-SecOps --query id -o tsv)
export PLAT_ID=$(az ad group show -g GRP-Platform-Ops --query id -o tsv)
export DEV_ID=$(az ad group show -g GRP-Pathfinder-Developers --query id -o tsv)
EOF
nano ~/d03.env && source ~/d03.env
cd ~ && (git clone https://github.com/jomojay/SC-500.git 2>/dev/null || (cd SC-500 && git pull))
bash ~/SC-500/IaC/day-03-rbac-pim/verify-rbac.sh | tee ~/d03-verify.txt
```

### 0.2 License gate (do not skip)
Portal: **Entra ID > Overview** (License) and **Billing > Licenses > All products** (expiry). The [Day 2 guide](day-02-guided.md#03-license-check-do-this-before-day-3-and-day-4) and its script give the same answer.

| Result | Then |
|---|---|
| P2 active (E5, EMS E5, Entra ID P2) | Continue. |
| P2 expired | Section 4 of `verify-rbac.sh` may be empty, or the rows may show as **active permanent** in **IAM > Role assignments**. Remove any permanent Contributor that PIM used to control (Part 9.1). Then either restore P2 (a new trial if offered, or a demo tenant) or set `usePimEligibility=false` in the replay and document PIM as simulated. |

### 0.3 Know what later days remove
Day 15 deletes `rg-sc500-vm-cc` and Day 18 deletes `rg-sc500-aks-cc`. Eligible assignments on a deleted group disappear with it. Day 14's guide recreates the vm group if needed, and you then need to add the Platform Ops eligibility again if you want it there. This is the operational cost of the RG-scoped design you chose (your finding 3).

---

## Part 1: Inventory standing privilege (10 min)

Portal: **Subscriptions > Trial Subscription > Access control (IAM) > Role assignments**.

1. Under **Role**, filter on **Owner**, then **Contributor**, then **User Access Administrator**, then **Role Based Access Control Administrator**.
2. Look at the **Scope** column. *This resource* is direct. *Root (inherited)* or *Management group (inherited)* is inherited.
3. Switch to the **Eligible assignments** and **Active assignments** tabs (PIM). These show time-bound access that the first tab does not.

Expected now:

| Principal | Role | Scope | Type |
|---|---|---|---|
| Your admin | Owner | This subscription | Active permanent (accepted: one break-glass-style owner) |
| Your admin | Foundry User | This subscription | Active (from Foundry onboarding; review on Day 21) |
| Anyone | User Access Administrator | Root (inherited) | **Must be absent** (removed on Day 3) |

**Check access** on a principal: **IAM > Check access > Check access**, pick `platform.operator`. Expected: no active roles on the subscription, plus eligible roles listed per group. Repeat for `dev.pathfinder` on `rg-sc500-data-cc`: **Reader**.

---

## Part 2: Scoped role model (10 min)

Your August design (keep it) compared with the lab text:

| Group | Lab spec | Your build (keep) | Why it is better or worse |
|---|---|---|---|
| `GRP-Cloud-SecOps` | Security Reader @ subscription, active | **Eligible** Security Reader @ each RG | No standing read of future groups. Cost: new RGs need a new assignment. |
| `GRP-Platform-Ops` | Contributor @ selected RGs | **Eligible** Contributor @ core, app, vm, aks | No standing write anywhere. |
| `GRP-Pathfinder-Developers` | Reader @ data, Contributor @ app | Active Reader @ data, **eligible** Contributor @ app | Deployment rights only on request. |

### 2.1 Redo, only if a row is missing (eligible assignment)
1. [entra.microsoft.com](https://entra.microsoft.com) > **ID Governance > Privileged Identity Management > Azure resources**. Pick **Resource type = Resource group**, select the group (for example `rg-sc500-app-cc`), and **Manage resource**.
2. **Assignments > + Add assignments**. Role **Contributor**, member **GRP-Platform-Ops**, then **Next**.
3. **Assignment type = Eligible**. Untick **Permanently eligible** and set the end date to after Day 30 (2027-01-15). An eligible assignment that ends forces a renewal decision. **Assign**.

### 2.2 Redo, only if missing (active assignment)
`rg-sc500-data-cc` > **Access control (IAM) > + Add > Add role assignment**: Role **Reader**, then **Members > + Select members** = `GRP-Pathfinder-Developers`, then **Review + assign**. CLI:
```bash
az role assignment create --assignee-object-id $DEV_ID --assignee-principal-type Group --role Reader -g rg-sc500-data-cc
```

> **Why `az role assignment list` "misses" PIM rows (your finding 2).** Eligible assignments are *schedules*, not role assignments. They live under `Microsoft.Authorization/roleEligibilityScheduleInstances`, which is what `verify-rbac.sh` section 4 queries. An *activated* eligibility does show up in `az role assignment list` while it is active.

---

## Part 3: Custom Azure role (10 min)

### 3.1 What it allows and what it does not
Source of truth: [`scripts/roles/day-03-nces-network-diagnostics-operator.json`](../../scripts/roles/day-03-nces-network-diagnostics-operator.json).

| Can | Cannot |
|---|---|
| Read every `Microsoft.Network` resource (`Microsoft.Network/*/read`) | Any `write` or `delete` (NSG rules, routes, VNets) |
| Read VM/VMSS metadata for troubleshooting | Start, stop or run commands on VMs |
| Network Watcher: IP flow verify, next hop, effective security rules, connection troubleshoot, topology, VPN troubleshoot | Read Key Vault, storage or SQL data |

### 3.2 Redo, only if the role is missing
Portal: **Subscriptions > Trial Subscription > Access control (IAM) > + Add > Add custom role**. **Baseline permissions = Start from JSON**, upload the file with `<SUBSCRIPTION_ID>` replaced, review the **Permissions** tab, then **Assignable scopes** = the subscription, then **Create**. CLI:
```bash
sed "s/<SUBSCRIPTION_ID>/$SUB/" ~/SC-500/scripts/roles/day-03-nces-network-diagnostics-operator.json > /tmp/netdiag.json
az role definition create --role-definition /tmp/netdiag.json
```

### 3.3 Assignment and the Network Watcher gotcha
Your eligible assignment is on `rg-sc500-core-cc`, which holds `vnet-app` and `nsg-app`. Network Watcher operations are authorized against **the Network Watcher resource too**, which lives in `NetworkWatcherRG` (`NetworkWatcher_canadacentral`). With the role on the core group only, a SecOps engineer can *read* the NSG but **IP flow verify and connection troubleshoot fail with AuthorizationFailed**.

Fix it now (free): add a second **eligible** assignment of the same role on `NetworkWatcherRG` for `GRP-Cloud-SecOps`, the same way as Part 2.1. Day 7 and Day 14 rely on it. Record this as a design correction.

---

## Part 4: PIM role settings (10 min)

Settings are per **role** per **scope**. Configure Contributor on each group where Platform Ops or Developers are eligible.

### 4.1 Portal
**PIM > Azure resources > rg-sc500-app-cc > Manage resource > Settings > Contributor > Edit**.

| Tab | Setting | Value |
|---|---|---|
| Activation | Activation maximum duration (hours) | **1** |
| Activation | On activation, require | **Azure MFA** (or **Microsoft Entra Conditional Access authentication context** after Day 4) |
| Activation | Require justification on activation | **Yes** |
| Activation | Require ticket information | Optional (No for the lab) |
| Activation | Require approval to activate | **Yes**, approver **security.operator** |
| Assignment | Allow permanent eligible assignment | **No**; expire eligible after **1 year** at most |
| Assignment | Allow permanent active assignment | **No**; require MFA and justification on active assignment |
| Notification | Send notifications when members are activated | Role assignment alert: **your lab mailbox** (default recipients on) |

Select **Update**. Repeat for `rg-sc500-core-cc`, `-vm-cc` and `-aks-cc` (Contributor), and for Security Reader where you want approval (optional: read roles often use MFA without approval).

### 4.2 Same thing as code
```bash
source ~/d03.env; cd ~/SC-500/IaC/day-03-rbac-pim
for rg in rg-sc500-app-cc rg-sc500-core-cc; do
  bash set-pim-policy.sh $rg Contributor security.operator@$TENANT_DOMAIN $NOTIFY_EMAIL
done
bash verify-rbac.sh | sed -n '/== 6/,/== 7/p'
```
Expected for section 6: `maxActivation PT1H`, `enablement MultiFactorAuthentication,Justification`, `approval True`, approver `security.operator@...`.

---

## Part 5: PIM end-to-end (20 min)

This is the pending item from your log. Use three browser profiles or InPrivate windows: **A** = `platform.operator`, **B** = `security.operator`, **C** = admin (you).

### 5.1 Prove there is no standing access (A)
1. A: sign in to [portal.azure.com](https://portal.azure.com) > **Resource groups > rg-sc500-app-cc > Tags**, add `pimtest = before`, then **Apply**.
2. Expected: **"You do not have authorization to perform action 'Microsoft.Resources/subscriptions/resourceGroups/write'"** (or the group is not listed at all). Screenshot it.

### 5.2 Request activation (A)
1. A: [entra.microsoft.com](https://entra.microsoft.com) > **ID Governance > Privileged Identity Management > My roles > Azure resources > Eligible assignments**.
2. On **Contributor / rg-sc500-app-cc**, select **Activate**. If prompted, complete MFA (**Additional verification required**).
3. Duration **1 hour** (the slider stops at the 1 h maximum, which proves the policy). Justification `Day 3 PIM lifecycle test - tag write on app RG`, then **Activate**.
4. Status becomes **Pending approval**.

### 5.3 Approve (B)
1. B: **PIM > Approve requests > Azure resources** (B gets an email too).
2. Select the request, then **Approve**, justification `Approved for Day 3 test, 1 h`, then **Confirm**.
3. Note that B cannot approve their own request. Self-approval is blocked by design.

### 5.4 Use the access (A)
1. A: **PIM > My roles > Active assignments**. Contributor is listed with an end time about 1 hour from now.
2. Sign out and in again (or wait 1 to 5 minutes for propagation), then repeat 5.1. Expected: tag saved.

CLI for A (Cloud Shell signed in as A; choose **No storage account** if prompted):
```bash
az tag update --resource-id /subscriptions/<sub-id>/resourceGroups/rg-sc500-app-cc --operation Merge --tags pimtest=during
```

### 5.5 End the access and prove it (A)
1. A: **My roles > Active assignments > Deactivate** (available 5 minutes after activation), or wait for the 1 h expiry.
2. Repeat the tag write. Expected: AuthorizationFailed again.
3. Remove the test tag as admin (C): **rg-sc500-app-cc > Tags**, delete `pimtest`.

### 5.6 Find the evidence (C)
- **PIM > Azure resources > rg-sc500-app-cc > Resource audit**: *Request role assignment*, *Approve*, *Activate*, *Deactivate*, with requestor, approver and justification.
- **rg-sc500-app-cc > Activity log**: *Create role assignment* (activation) and *Delete role assignment* (deactivation), initiated by *MS-PIM*.
- `verify-rbac.sh` section 7 lists the SelfActivate request with your justification.

---

## Part 6: Privileged Role Administrator vs User Access Administrator

| | Microsoft Entra **Privileged Role Administrator** | Azure **User Access Administrator** |
|---|---|---|
| Authorization system | Entra directory (Graph) | Azure Resource Manager |
| Manages | Entra role assignments, PIM for Entra roles and groups, role-assignable groups | Azure role assignments at a scope (MG, subscription, RG, resource) |
| Grants resource access by itself? | No Azure access | No data or resource changes, but can grant itself **Owner**, so treat it as Owner-equivalent |
| Typical holder | Identity governance team, PIM-eligible | Nobody standing; the elevate-access toggle grants it at root |
| Safer alternative | PIM-eligible, approval required | **Role Based Access Control Administrator** with conditions (for example "may only assign Reader and Security Reader") |

They are not interchangeable: one controls who administers the directory, the other controls who administers Azure resources. The **Global Administrator elevate-access** switch is the bridge between them. It gives a directory admin UAA over all of Azure, which is why it must stay off.

---

## Part 7: Microsoft Entra custom role (10 min)

You created and removed a test role in August. To repeat it with a resource-scoped assignment (needs P1):

1. **Entra ID > Roles & admins > + New custom role**. Name `NCES App Credential Rotator (test)`, Baseline **Start from scratch**, then **Next**.
2. Permissions: search and tick `microsoft.directory/applications/credentials/update` and `microsoft.directory/applications/basic/update`. Then **Next > Create**.
3. Assign it **scoped to one app**: **App registrations > Pathfinder-Case-API (Day 4) > Roles and administrators**, open the new role, **+ Add assignments**, choose `dev.pathfinder`, and **Add**. (PIM-eligible is possible here too.)
4. Verify as `dev.pathfinder`: **Pathfinder-Case-API > Certificates & secrets** allows **+ New client secret**. Cancel it, do not create one. Any *other* app registration is read-only.
5. Clean up: remove the assignment, then **Roles & admins > the role > Delete**.

| | Azure custom role | Entra custom role |
|---|---|---|
| Permission format | `Microsoft.Network/*/read` (resource provider operations) | `microsoft.directory/applications/credentials/update` |
| Scopes | MG / subscription / RG / resource | Tenant, administrative unit, or a single app registration |
| License | None | Entra ID P1 |
| Limit | 5,000 per tenant | 100 per tenant |

---

## Part 8: Deferred verifications (15 min)

### 8.1 Diagnostics role cannot write an NSG (resources from Day 7)
As `security.operator`, activate **NCES Network Diagnostics Operator** on `rg-sc500-core-cc` (PIM > My roles > Activate; no approval unless you added it).

1. Read is allowed: **rg-sc500-core-cc > nsg-app > Inbound security rules** lists the rules.
2. Write is denied: **+ Add**, any test rule, then **Add**. Expected: *"does not have authorization to perform action 'Microsoft.Network/networkSecurityGroups/securityRules/write'"*.
3. Diagnostic action is allowed: **Network Watcher > Topology** (or **Effective security rules** once a NIC exists on Day 14). This works only after the `NetworkWatcherRG` assignment from Part 3.3.

CLI as security.operator:
```bash
az network nsg rule create -g rg-sc500-core-cc --nsg-name nsg-app -n d03-deny-test --priority 4000 --access Deny --protocol Tcp --destination-port-ranges 9999
# expected: (AuthorizationFailed) ... securityRules/write
```

### 8.2 Developer sees Key Vault metadata, not secrets (resource from Day 10)
Your Day 10 vault is **private-only**, so any secret read from the internet fails at the *network* layer before RBAC is evaluated. To test RBAC on its own, ask ARM what `dev.pathfinder` can do instead of trying the secret:

1. Portal as admin: **Key vault (Day 10) > Access control (IAM) > Check access**, pick `dev.pathfinder`. Expected: **Reader (inherited from rg-sc500-data-cc)** and *no* Key Vault data roles (`Key Vault Secrets User/Officer`).
2. CLI as `dev.pathfinder` (Cloud Shell):
   ```bash
   KV_ID=$(az keyvault list -g rg-sc500-data-cc --query "[0].id" -o tsv); echo $KV_ID   # metadata visible = Reader works
   az rest --method get --url "https://management.azure.com$KV_ID/providers/Microsoft.Authorization/permissions?api-version=2022-04-01" \
     --query "value[].{actions:actions, dataActions:dataActions}"
   ```
   Expected: `actions: ["*/read"]` and `dataActions: []`. **No data action means no secret read**, whatever the network allows.
3. Portal as `dev.pathfinder`: **Key vault > Secrets**. Expected: *"The operation is not allowed by RBAC"* or *"Public network access is disabled"*. Record which one appears, and explain why both are denials.

---

## Part 9: Remove excessive access and Bicep replay

### 9.1 Excessive-assignment drill (before/after)
1. Before: as admin, add an excessive assignment on purpose: subscription **IAM > Add role assignment**, **Reader** for `GRP-Pathfinder-Developers` at subscription scope.
2. Detect: `verify-rbac.sh` section 1 does not flag Reader, so check **IAM > Role assignments** filtered on the group. Note *This resource* at subscription scope, while the design allows the data group only.
3. Remove it (tick it, then **Remove**) and record before/after:

| | Scope | Role | Blast radius |
|---|---|---|---|
| Before | `/subscriptions/...` | Reader | Metadata of every group, including sec and AI |
| After | `rg-sc500-data-cc` | Reader | Data group metadata only |

### 9.2 Bicep replay
Folder: [`IaC/day-03-rbac-pim`](../../IaC/day-03-rbac-pim)

```
main.bicep             subscription scope: scratch RG + custom role (assignable ONLY to that RG)
modules/rg-access.bicep  active Reader for devs; Contributor/Security Reader/custom role as PIM-eligible (P1D) or active
main.bicepparam        three group object IDs; usePimEligibility switch
verify-rbac.sh         read-only check of your real portal build (Part 0.1)
set-pim-policy.sh      PIM activation policy as code (Part 4.2)
```

**Why a scratch group?** Portal-created role assignments and your portal custom role have random GUID names. Redeploying the same model on the same scopes therefore fails with `RoleAssignmentExists` or `RoleDefinitionWithSameNameExists`. The replay builds the identical model on an empty group, proves it, and is deleted the same session.

### 9.3 Validate and deploy (free)
```bash
source ~/d03.env; cd ~/SC-500/IaC/day-03-rbac-pim
sed -i "s|<GRP-Cloud-SecOps object id>|$SECOPS_ID|; s|<GRP-Platform-Ops object id>|$PLAT_ID|; s|<GRP-Pathfinder-Developers object id>|$DEV_ID|" main.bicepparam
az bicep build --file main.bicep
az deployment sub what-if  -l $LOC -n d03-bicep -f main.bicep -p main.bicepparam
az deployment sub create   -l $LOC -n d03-bicep -f main.bicep -p main.bicepparam
az deployment sub show -n d03-bicep --query properties.outputs.assignmentModel.value -o tsv
bash set-pim-policy.sh rg-sc500-iam-bicep-cc Contributor security.operator@$TENANT_DOMAIN $NOTIFY_EMAIL
bash verify-rbac.sh | sed -n '/== 4/,/== 5/p' | grep iam-bicep
```
Expected: four eligible rows on `rg-sc500-iam-bicep-cc` ending about 24 hours from now, plus the active developer Reader. You can repeat Part 5 against this group to rehearse without touching the real ones.

### 9.4 Teardown (same session)
```bash
az group delete -n rg-sc500-iam-bicep-cc --yes                     # removes its assignments and eligibilities
az role definition delete --name "NCES Network Diagnostics Operator (Bicep)"
az group exists -n rg-sc500-iam-bicep-cc                            # false
az role definition list --custom-role-only true --query "[].roleName" -o tsv   # only the original NCES role
```
If the role delete reports existing assignments, wait 2 minutes after the group delete and run it again. The eligibilities expire after `P1D` anyway.

---

## Part 10: Failure test matrix

| # | Test | Where | Expected | Actual |
|---|---|---|---|---|
| 1 | Platform Ops has no standing write | 5.1 | AuthorizationFailed | |
| 2 | Activation over 1 h | 5.2 slider / `PT2H` via REST | Not offered / ExpirationRule error | |
| 3 | Activation without justification | 5.2 with empty field | Blocked | |
| 4 | Approver cannot self-approve | B requests its own role | Not possible | |
| 5 | Write works only while active | 5.4 | Tag saved | |
| 6 | Write ends after deactivate/expiry | 5.5 | AuthorizationFailed | |
| 7 | Diagnostics role cannot write NSG | 8.1 | securityRules/write denied | |
| 8 | Developer has no Key Vault data actions | 8.2 | `dataActions: []` | |
| 9 | No root UAA | `verify-rbac.sh` section 2 | Empty | |
| 10 | Custom role has no write/delete | `verify-rbac.sh` section 5 | PASS | |
| 11 | Entra custom role is app-scoped | 7.4 | Other apps read-only | |

---

## Part 11: Production notes

1. **Prefer PIM for Groups for team access.** Make the *group membership* eligible (PIM for Groups), and give the group active Azure roles. One activation then grants a whole bundle (for example Contributor on three RGs plus Key Vault Secrets Officer), with one policy and one audit trail. Note that the group must be role-assignable if it also holds Entra roles.
2. **Use authentication context instead of plain MFA.** After Day 4, set activation to require a **Conditional Access authentication context** (for example "phishing-resistant + compliant device"). Then activating Contributor demands more than a normal sign-in.
3. **Use conditions to delegate role assignment safely.** Give platform leads **Role Based Access Control Administrator** with the condition "may assign only Reader, Security Reader and Key Vault Secrets User, only to groups". That replaces UAA or Owner for everyday access requests.
4. **Keep custom roles small and versioned.** Keep the JSON in Git (as this repo does), give AssignableScopes the narrowest scopes possible, review with `az role definition list --custom-role-only`, and never include `*/write` wildcards. Remember that Network Watcher and Key Vault check permissions on more than one resource.
5. **Separate the CI/CD identities.** At work: a plan/what-if identity with Reader, and a deploy identity with Contributor on the workload RGs only, with no role-assignment rights (or RBAC Admin with conditions, if the pipeline must create managed-identity assignments). Both use OIDC federation, so no secrets.
6. **Make access reviews routine.** Use quarterly **Access reviews** (Entra ID Governance) on eligible assignments and on Owner, UAA and RBAC Admin. Use PIM **alerts** ("Roles are being assigned outside of PIM", "Too many owners").
7. **License lifecycle is a security control.** Track Entra P2 renewal in the risk register. On expiry, eligibility can be removed and time-bound active assignments can become permanent. Day 30 removes all lab PIM assignments before the license ends.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| Resource group not listed in PIM | Group never discovered, or no Owner/UAA on it | **PIM > Azure resources > Discover resources**, select the group, **Manage resource** |
| **Activate** greyed out | Assignment not started yet, or MFA not satisfied | Check start time; sign out and in with MFA |
| Activated but still AuthorizationFailed | Propagation or a cached portal session | Wait 5 minutes; sign out and in; for CLI run `az account clear && az login` |
| Approver gets no email | Notification rule off, or the approver has no mailbox | Approver sees the request in **PIM > Approve requests**; set notification recipients |
| `RoleAssignmentExists` on Bicep deploy | Deploying onto a scope with a portal-made assignment | Use the scratch group (9.2) |
| `RoleDefinitionWithSameNameExists` | A role with the same `roleName` already exists | Replay uses "(Bicep)" in the name; delete leftovers from earlier attempts |
| IP flow verify AuthorizationFailed with the custom role | Role not assigned on `NetworkWatcherRG` | Part 3.3 |
| `set-pim-policy.sh`: "No PIM policy" | P2 missing, or scope not onboarded to PIM | Part 0.2; open the group once in PIM |
| Eligible rows vanished | License expired, or RG deleted (Days 15/18) | Part 0.2/0.3 |

---

## Evidence checklist

Update [`labs/completed/day-3.md`](../completed/day-3.md) and attach:

- [ ] License state with expiry (0.2)
- [ ] `verify-rbac.sh` output: sections 1, 2, 4 and 5
- [ ] Role matrix (Part 2) including the `NetworkWatcherRG` correction
- [ ] PIM settings for Contributor (section 6 output or Settings screenshot)
- [ ] **PIM lifecycle:** denied, then request, approval, write OK, deactivate, denied again, plus Resource audit rows (closes the pending item)
- [ ] NSG write denied + topology/diagnostic allowed (closes deferred test 1)
- [ ] Key Vault Check access + `dataActions: []` (closes deferred test 2)
- [ ] Entra custom role created, app-scoped assignment, removal
- [ ] Excessive-assignment before/after table
- [ ] Bicep replay output and teardown proof (`false`, role list)

Redact tenant, subscription and object IDs.

### Explain before moving on
- **Scope vs duration:** scope limits *where* a role applies, PIM limits *when*. Your design uses both.
- **Why eligible rows do not appear in `az role assignment list`:** they are schedules until someone activates them.
- **Azure custom role vs Entra custom role:** different permission models, scopes and licenses (Part 7 table).

---

## Sources

- [Azure RBAC overview](https://learn.microsoft.com/azure/role-based-access-control/overview) · [Custom roles](https://learn.microsoft.com/azure/role-based-access-control/custom-roles) · [Check access](https://learn.microsoft.com/azure/role-based-access-control/check-access)
- [Network Watcher permissions](https://learn.microsoft.com/azure/network-watcher/required-rbac-permissions)
- [PIM for Azure resources: assign](https://learn.microsoft.com/entra/id-governance/privileged-identity-management/pim-resource-roles-assign-roles) · [Configure role settings](https://learn.microsoft.com/entra/id-governance/privileged-identity-management/pim-resource-roles-configure-role-settings) · [Activate](https://learn.microsoft.com/entra/id-governance/privileged-identity-management/pim-resource-roles-activate-your-roles) · [Approve](https://learn.microsoft.com/entra/id-governance/privileged-identity-management/pim-resource-roles-approval-workflow)
- [PIM REST: eligibility](https://learn.microsoft.com/rest/api/authorization/privileged-role-eligibility-rest-sample) · [PIM REST: policy](https://learn.microsoft.com/rest/api/authorization/privileged-role-policy-rest-sample) · [roleEligibilityScheduleRequests Bicep](https://learn.microsoft.com/azure/templates/microsoft.authorization/roleeligibilityschedulerequests)
- [Entra ID Governance licensing behavior on expiry](https://learn.microsoft.com/entra/id-governance/licensing-fundamentals)
- [Entra custom roles](https://learn.microsoft.com/entra/identity/role-based-access-control/custom-overview) · [App registration permissions for custom roles](https://learn.microsoft.com/entra/identity/role-based-access-control/custom-available-permissions)
- [Delegate role assignment with conditions](https://learn.microsoft.com/azure/role-based-access-control/delegate-role-assignments-overview) · [PIM for Groups](https://learn.microsoft.com/entra/id-governance/privileged-identity-management/concept-pim-for-groups)
- [Elevate access for a Global Administrator](https://learn.microsoft.com/azure/role-based-access-control/elevate-access-global-admin)
