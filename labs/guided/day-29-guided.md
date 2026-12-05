# Day 29 Guided Lab: Sentinel collection, detection and automation

> Companion to [`labs/day-29-sentinel-detections.md`](../day-29-sentinel-detections.md). Every objective in that lab is covered here as click-by-click portal steps, verification queries, a Bicep replay and a teardown.
> Checked against Microsoft Learn on **2026-12-05**. Sentinel is managed in the **Defender portal** (security.microsoft.com). If a label differs, search the Sentinel menu for the feature name used here.

| | |
|---|---|
| **Time** | 90–120 minutes, including an optional **45-minute Linux VM window** |
| **Region** | Canada Central (`canadacentral`) |
| **Estimated cost** | **About US$0.10** (US$0 if you skip the VM). Plan on **US$0.50**. |
| **Biggest risk** | Leaving the burst VM running, or collecting broad Syslog/Windows events. Both are capped here: the VM is deleted inside the window, and every DCR collects a short list of facilities or event IDs. |

---

## Contents

0. [Prep (10 min)](#part-0-prep-10-min)
1. [Data collection: Linux Syslog and CEF via AMA (25 min, optional VM)](#part-1-data-collection-linux-syslog-and-cef-via-ama-25-min)
2. [Data collection: Windows Security Events via AMA and the WEF design (15 min)](#part-2-data-collection-windows-security-events-and-wef-15-min)
3. [Scheduled analytics rule for privileged role assignments (20 min)](#part-3-scheduled-analytics-rule-20-min)
4. [Trigger a benign incident (10 min)](#part-4-trigger-a-benign-incident-10-min)
5. [Automation rule (10 min)](#part-5-automation-rule-10-min)
6. [Managed-identity playbook (15 min)](#part-6-managed-identity-playbook-15-min)
7. [Investigate and close the incident (10 min)](#part-7-investigate-and-close-the-incident-10-min)
8. [Purview Audit and Day 27 correlation](#part-8-purview-audit-and-day-27-correlation)
9. [Failure test matrix](#part-9-failure-test-matrix)
10. [Teardown](#part-10-teardown)
11. [Bicep replay](#part-11-bicep-replay)
12. [Production notes](#part-12-production-notes)
13. [Troubleshooting](#troubleshooting), [evidence checklist](#evidence-checklist), [sources](#sources)

---

## Objective map

| Lab objective (from `day-29-sentinel-detections.md`) | Where it is done | Evidence | Lane |
|---|---|---|---|
| Build or inspect an AMA DCR for a lab VM | 1.2–1.4 | DCR JSON + association | Hands-on (VM optional) |
| Narrow Linux Syslog facility/severity set | 1.2 | `Syslog` rows from `auth` only | Hands-on |
| CEF via AMA connector and forwarder requirements | 1.5 | `CommonSecurityLog` row or forwarder design | Hands-on / design |
| Selected Windows Security event IDs via AMA | 2.1 | DCR with XPath | Hands-on (no VM needed) |
| WEF source-initiated subscription → collector → AMA → DCR → workspace | 2.2 | Diagram | Design |
| No expensive hosts just for volume | 1.0 decision, 2.1 | Cost note | Rule |
| Scheduled rule on Azure role assignment creation, entity mapping | Part 3 | Rule settings | Hands-on |
| Create and remove a temporary Reader assignment | Part 4 | Activity rows + incident | Hands-on |
| Tune frequency, lookback, grouping, suppression, incident settings | 3.3–3.5 | Settings table | Hands-on |
| Automation rule: tag, assign, severity by scope, tasks | Part 5 (+ dynamic severity in 3.2) | Incident shows tags/owner/tasks | Hands-on |
| Managed-identity playbook with scoped permissions | Part 6 | Run history + role assignments | Hands-on |
| Investigate, record entities/timeline, close as benign test | Part 7 | Closed incident | Hands-on |
| Purview Audit correlation with Sentinel | Part 8 | Query + correlation note | Trial / hands-on via `AuditLogs` |

---

## Budget and cost estimate

| Item | Price used (check the portal) | Lab usage | Estimate |
|---|---|---|---:|
| Linux VM **Standard_B2ats_v2** (2 vCPU burstable, 1 GiB) | about US$0.01/hr; plan on **US$0.02/hr** | 45 min | US$0.02 |
| Standard SSD 30 GiB OS disk (E4) | about US$2.40/month, billed hourly | 45 min | < US$0.01 |
| Defender for Servers (if still on from Day 15) | about US$0.007–0.02/server/hr | 45 min | < US$0.02 |
| Syslog/CEF/SecurityEvent ingestion | free under the Sentinel trial (10 GB/day) | < 1 MB | US$0 |
| Analytics rule, automation rule, DCRs | free | | US$0 |
| Logic App playbook (consumption) | about US$0.000025/action + US$0.000125/standard connector call | < 20 runs | < US$0.01 |
| **Total** | | | **about US$0.05–0.10** |

Day 29 cap in the project plan: **US$3**. No public IP, no Bastion, no Windows VM.

**Rules for this lab**

1. The VM has **no public IP**. You drive it with **Run Command**, which needs no inbound port.
2. Write down the time you create the VM. Delete it at the end of Part 1 (45 minutes max).
3. Each DCR collects only what is listed here. Never tick "all facilities" or "All Security Events".

---

## Architecture you will build

```mermaid
flowchart LR
    subgraph COLLECT["Collection (Part 1-2)"]
      VM["vm-sc500-d29 (Linux, no public IP)<br/>AMA + rsyslog"] -->|"auth Warning+  /  local4 CEF"| DCRL["dcr-sc500-linux-syslog"]
      WIN["Windows hosts (design)<br/>WEF collector + AMA"] -.->|"9 Security event IDs"| DCRW["dcr-sc500-windows-secevents"]
    end
    DCRL & DCRW --> LAW["law-sc500-sec-cc<br/>(Sentinel)"]
    ACT["Azure Activity log"] --> LAW
    LAW --> RULE["Scheduled rule<br/>SC500 - Azure role assignment created<br/>every 5 min, 1 h lookback, suppress 1 h"]
    RULE --> INC["Incident<br/>Account / IP / AzureResource entities"]
    INC --> AR["Automation rule<br/>tags, owner, 3 tasks, run playbook"]
    AR --> PB["pb-sc500-triage-comment<br/>Logic App, system MI<br/>Sentinel Responder on RG"]
    PB -->|"adds comment"| INC
```

---

## Part 0: Prep (10 min)

### 0.1 Cost checkpoint
**Cost Management > Cost analysis > Daily costs.** Fill in the checkpoint block. Confirm Day 28 added about US$0.

### 0.2 Variables

```bash
cat > ~/d29.env <<'EOF'
export LOC=canadacentral
export RG_SEC=rg-sc500-sec-cc
export RG_VM=rg-sc500-vm-cc
export RG_CORE=rg-sc500-core-cc
export LAW=law-sc500-sec-cc
export SUB_ID=$(az account show --query id -o tsv)
export LAW_ID=$(az monitor log-analytics workspace show -g rg-sc500-sec-cc -n law-sc500-sec-cc --query id -o tsv)
export ME=$(az ad signed-in-user show --query id -o tsv)
export TEST_USER=CHANGE_ME     # a Day 2 synthetic user UPN, used for the temporary Reader assignment
EOF
nano ~/d29.env && source ~/d29.env
cd ~/SC-500 && git pull
```

### 0.3 Confirm Day 28 is in place

```kusto
union withsource=Table AzureActivity, AppSecEvents_CL, SecurityAlert
| where TimeGenerated > ago(2d)
| summarize Rows = count(), Last = max(TimeGenerated) by Table
```

You need `AzureActivity` rows. If there are none, finish Day 28 Part 4.1 first: the detection in Part 3 depends on it.

---

## Part 1: Data collection: Linux Syslog and CEF via AMA (25 min)

### 1.0 Decide: VM or validation only
The Day 15 VM was deleted. The repo lab says not to rebuild expensive hosts for volume. A **B2ats_v2** Linux VM for 45 minutes costs about two cents and gives you real `Syslog` and `CommonSecurityLog` rows, so this guide uses one. If you prefer zero cost, do 1.2 and 1.5 without the VM (the DCRs are free) and label the data steps *validated by configuration*.

### 1.1 Burst Linux VM (start the clock)
**Virtual machines > + Create > Azure virtual machine**

| Tab | Setting | Value |
|---|---|---|
| Basics | RG / Name / Region | `rg-sc500-vm-cc` / `vm-sc500-d29` / Canada Central |
| | Security type | **Trusted launch** |
| | Image | **Ubuntu Server 24.04 LTS - x64 Gen2** |
| | Size | **Standard_B2ats_v2** (choose **See all sizes** if hidden) |
| | Authentication | **SSH public key**, generate new key pair (you will not use it; Run Command needs no SSH) |
| | Public inbound ports | **None** |
| Disks | OS disk type | **Standard SSD**, **Delete with VM** ticked |
| Networking | VNet / subnet | `vnet-app` (`rg-sc500-core-cc`) / any workload subnet |
| | Public IP | **None** |
| | NIC NSG | **None** (the subnet NSG from Day 7 applies) |
| | Delete NIC when VM is deleted | ticked |
| Management | System assigned managed identity | **On** (AMA uses it) |
| Monitoring | Boot diagnostics | **Enable with managed storage account** |

**Review + create** (record the estimated price) **> Create.** Write down the time.

Equivalent CLI:

```bash
source ~/d29.env
SUBNET_ID=$(az network vnet subnet list -g $RG_CORE --vnet-name vnet-app --query "[?name!='snet-appgw' && name!='AzureBastionSubnet'] | [0].id" -o tsv)
az vm create -g $RG_VM -n vm-sc500-d29 -l $LOC --image Ubuntu2404 --size Standard_B2ats_v2 \
  --security-type TrustedLaunch --enable-secure-boot true --enable-vtpm true \
  --subnet "$SUBNET_ID" --public-ip-address "" --nsg "" --assign-identity \
  --generate-ssh-keys --os-disk-delete-option Delete --nic-delete-option Delete \
  --tags project=sc500-30d day=29 lifetime=delete-same-session
date -u +"VM created at %H:%M UTC"
```

### 1.2 Linux Syslog DCR (narrow facility set)
Install the **Syslog** solution from **Content hub** if it is not there (**Microsoft Sentinel > Content management > Content hub > Syslog > Install**). Then:

**Microsoft Sentinel > Configuration > Data connectors > Syslog via AMA > Open connector page > + Create data collection rule**

| Tab | Setting | Value |
|---|---|---|
| Basics | Rule name / RG | `dcr-sc500-linux-syslog` / `rg-sc500-sec-cc` |
| Resources | | Expand the subscription > `rg-sc500-vm-cc` > tick **vm-sc500-d29** (skip if no VM) |
| Collect | Minimum log level per facility | `LOG_AUTH` = **LOG_WARNING**, `LOG_AUTHPRIV` = **LOG_WARNING**, every other facility = **none** |

**Review + create > Create.** Sentinel installs the **Azure Monitor Agent** extension on the VM and associates the DCR.

Why only `auth`/`authpriv` at Warning and above: that is where failed logins, sudo failures and privilege changes land, and it is a tiny volume. `daemon`, `kern`, `user` at Info would flood a real fleet.

**Verify the DCR is narrow (Cloud Shell):**

```bash
az monitor data-collection rule show -g $RG_SEC -n dcr-sc500-linux-syslog \
  --query "dataSources.syslog[].{facilities:facilityNames, levels:logLevels, streams:streams}" -o json
az monitor data-collection rule association list --resource \
  $(az vm show -g $RG_VM -n vm-sc500-d29 --query id -o tsv) -o table
az vm extension list -g $RG_VM --vm-name vm-sc500-d29 --query "[].{name:name,state:provisioningState}" -o table
```

Expected: facilities `auth`, `authpriv`; levels Warning and higher; association present; `AzureMonitorLinuxAgent` **Succeeded**.

### 1.3 Generate Syslog events with Run Command

```bash
az vm run-command invoke -g $RG_VM -n vm-sc500-d29 --command-id RunShellScript --scripts \
  "logger -p auth.warning 'SC500-D29 synthetic auth warning: failed sudo for labuser'" \
  "logger -p authpriv.err 'SC500-D29 synthetic authpriv error: invalid key for labuser'" \
  "logger -p daemon.info  'SC500-D29 daemon info: SHOULD NOT BE COLLECTED'" \
  --query "value[0].message" -o tsv
```

After 5–10 minutes:

```kusto
Syslog
| where TimeGenerated > ago(1h)
| where SyslogMessage has "SC500-D29"
| project TimeGenerated, Computer, Facility, SeverityLevel, SyslogMessage
```

Expected: **2 rows** (`auth` warning, `authpriv` err). The `daemon.info` line is **absent**. That is your proof the DCR filters at the source.

### 1.4 Inspect the DCR JSON
**Monitor > Data Collection Rules > dcr-sc500-linux-syslog > JSON View** (set the API version to the latest). Screenshot `dataSources.syslog`, `destinations.logAnalytics` and `dataFlows`. These three blocks are what every DCR review checks.

### 1.5 CEF via AMA (forwarder)
CEF appliances (firewalls, proxies) cannot run an agent. They send CEF over Syslog to a **Linux forwarder** that runs AMA. The forwarder needs:
- rsyslog or syslog-ng listening on **TCP/UDP 514** from the appliances only (NSG rule: source = appliance IPs).
- AMA plus a DCR with the **CommonSecurityLog** stream on the facility the appliance uses.
- Sizing: about 8,500 events/second per 4 vCPU forwarder; two forwarders behind a load balancer for HA.
- Appliance-side filtering first: send only deny/threat events, not every allowed flow.

**Hands-on with the burst VM (logger plays the appliance):**

1. **Content hub > Common Event Format > Install.** **Data connectors > Common Event Format (CEF) via AMA > Open connector page > + Create data collection rule:** name `dcr-sc500-cef`, RG `rg-sc500-sec-cc`, resource `vm-sc500-d29`, **Collect**: `LOG_LOCAL4` = **LOG_INFO**, everything else none. **Create.**
2. Send one CEF event from the VM itself (no listener needed when the message originates locally):

```bash
az vm run-command invoke -g $RG_VM -n vm-sc500-d29 --command-id RunShellScript --scripts \
  "logger -p local4.warn 'CEF:0|NCES|LabFirewall|1.0|100|SC500-D29 synthetic deny|5|src=10.21.1.4 dst=10.21.2.10 dpt=1433 act=deny'" \
  --query "value[0].message" -o tsv
```

3. After 5–10 minutes:

```kusto
CommonSecurityLog
| where TimeGenerated > ago(1h)
| where Activity has "SC500-D29"
| project TimeGenerated, DeviceVendor, DeviceProduct, Activity, SourceIP, DestinationIP, DestinationPort, DeviceAction
```

Expected: one row, `DeviceVendor = NCES`, `DeviceAction = deny`. For a real forwarder you would also run Microsoft's forwarder installation script from the connector page to open port 514; skip that in the lab.

### 1.6 Delete the VM (stop the clock)

```bash
az vm delete -g $RG_VM -n vm-sc500-d29 --yes
az resource list -g $RG_VM --query "[].{name:name,type:type}" -o table   # expect: nothing from vm-sc500-d29
date -u +"VM deleted at %H:%M UTC"
```

The DCRs stay (free). Their associations are removed with the VM.

---

## Part 2: Data collection: Windows Security Events and WEF (15 min)

### 2.1 Windows Security Events DCR (selected event IDs, no VM needed)
Install **Windows Security Events** from Content hub. The connector page's DCR wizard wants a VM, so create the rule from Azure Monitor instead (same result, no resource required):

**Monitor > Settings > Data Collection Rules > + Create**

| Tab | Setting | Value |
|---|---|---|
| Basics | Name / RG / Region | `dcr-sc500-windows-secevents` / `rg-sc500-sec-cc` / Canada Central |
| | Platform type | **Windows** |
| Resources | | none (add servers later) |
| Collect and deliver | + Add data source | **Windows Event Logs** > **Custom** |
| | XPath | `Security!*[System[(EventID=4624 or EventID=4625 or EventID=4672 or EventID=4688 or EventID=4720 or EventID=4728 or EventID=4732 or EventID=4740 or EventID=1102)]]` > **Add** |
| | Destination | **Azure Monitor Logs** > `law-sc500-sec-cc` |

**Review + create > Create.** Rules for the **Windows Security Events via AMA** connector send to the `SecurityEvent` table; confirm in **JSON View** that the stream is `Microsoft-SecurityEvent`. If it shows `Microsoft-Event`, the rule was created as a generic event rule; delete it and create it from the connector page once a Windows host exists.

Why these IDs:

| Event ID | Meaning | Detection use |
|---|---|---|
| 4624 / 4625 | Logon success / failure | Brute force, impossible logon patterns |
| 4672 | Special privileges assigned at logon | Admin logons |
| 4688 | Process creation (enable command-line auditing) | LOLBins, malware execution |
| 4720 | User account created | Persistence |
| 4728 / 4732 | Member added to global / local security group | Privilege escalation |
| 4740 | Account locked out | Spray detection |
| 1102 | Security log cleared | Defense evasion |

That is about 10% of the volume of "Common" and far less than "All Security Events", while covering the detections NCES needs.

### 2.2 WEF design (source-initiated)
Windows Event Forwarding moves events from many Windows hosts to one collector, so only the collector needs AMA.

```mermaid
flowchart LR
    GPO["GPO: Configure target Subscription Manager<br/>Server=http://wec01.nces.local:5985/wsman/SubscriptionManager/WEC,Refresh=60<br/>+ Event Log Readers: NETWORK SERVICE"] --> S1 & S2 & S3
    S1["Workstations/servers<br/>(WinRM, Kerberos)"] -->|"source-initiated push<br/>selected event IDs"| WEC
    S2["Domain controllers"] --> WEC
    S3["Member servers"] --> WEC
    WEC["WEC collector (wec01)<br/>Subscription: SC500-SecuritySelected<br/>ForwardedEvents log"] --> AMA["Azure Monitor Agent<br/>(Arc if on-premises)"]
    AMA --> DCRF["DCR: ForwardedEvents!*[System[(EventID=4624 or ... )]]<br/>stream Microsoft-SecurityEvent"]
    DCRF --> LAW2["law-sc500-sec-cc / SecurityEvent"]
```

Design points to record:
- The collector's DCR XPath reads the **ForwardedEvents** channel: `ForwardedEvents!*[System[(EventID=4624 or EventID=4625 ...)]]`.
- Filter in the **WEF subscription** too, so you do not move events you will drop.
- Collector sizing: roughly 3,000–5,000 events/second per collector; split DCs onto their own collector.
- On-premises collectors need **Azure Arc** to run AMA. Use a private link scope (AMPLS) if outbound internet is restricted.
- **Do not** run the legacy Log Analytics agent (MMA). It was retired in 2024.

---

## Part 3: Scheduled analytics rule (20 min)

### 3.1 Test the query first
**Microsoft Sentinel > Search** (or the workspace **Logs**), last 7 days:

```kusto
AzureActivity
| where OperationNameValue =~ "MICROSOFT.AUTHORIZATION/ROLEASSIGNMENTS/WRITE"
| project TimeGenerated, Caller, CallerIpAddress, ResourceGroup, ActivityStatusValue, CorrelationId
```

Each role assignment shows several rows (Start, Accept, Success) with the same `CorrelationId`. The rule below keeps only successful ones, so each change alerts once.

### 3.2 Create the rule
**Defender portal > Microsoft Sentinel > Configuration > Analytics > + Create > Scheduled query rule**

**General**

| Setting | Value |
|---|---|
| Name | `SC500 - Azure role assignment created` |
| Description | `Role assignment created. Subscription/management-group scope = High, narrower = Medium.` |
| Severity | Medium (overridden per alert below) |
| MITRE ATT&CK | **Privilege Escalation**, **Persistence** > T1098 Account Manipulation |
| Status | Enabled |

**Set rule logic: rule query**

```kusto
AzureActivity
| where OperationNameValue =~ "MICROSOFT.AUTHORIZATION/ROLEASSIGNMENTS/WRITE"
| where ActivityStatusValue in~ ("Success", "Succeeded")
| extend Scope = tostring(parse_json(Properties).entity)
| extend ScopeLevel = case(
    isempty(ResourceGroup) or Scope matches regex @"^/subscriptions/[^/]+/providers/Microsoft.Authorization", "Subscription",
    Scope has "/providers/Microsoft.Management/managementGroups/", "ManagementGroup",
    "ResourceGroupOrResource")
| extend DynamicSeverity = iff(ScopeLevel in ("Subscription", "ManagementGroup"), "High", "Medium")
| project TimeGenerated, Caller, CallerIpAddress, ResourceGroup, ActivityStatusValue, CorrelationId, Scope, ScopeLevel, DynamicSeverity, _ResourceId
```

**Alert enhancement**

| Section | Setting | Value |
|---|---|---|
| Entity mapping | Account | Identifier **FullName** > column `Caller` |
| | IP | **Address** > `CallerIpAddress` |
| | Azure resource | **ResourceId** > `_ResourceId` |
| Custom details | | `Scope` → `Scope`, `ScopeLevel` → `ScopeLevel`, `CorrelationId` → `CorrelationId` |
| Alert details | Alert name format | `Role assignment by {{Caller}} at {{ScopeLevel}} scope` |
| | Severity | **DynamicSeverity** (column) |

This is how the lab's "set severity based on scope" is implemented: the rule decides severity per alert, so a subscription-wide grant arrives as **High** before any automation runs.

**Query scheduling and tuning**

| Setting | Value | Why |
|---|---|---|
| Run query every | **5 minutes** | Fast enough for the lab; production 15–60 min is common |
| Lookup data from the last | **1 hour** | Activity log can arrive 5–20 minutes late; a 5-minute window would miss events |
| Start running | Automatically | |
| Alert threshold | Number of query results **is greater than 0** | |
| Event grouping | **Trigger an alert for each event** | One alert per role assignment, each with its own entities |
| Suppression | **On**, stop running query for **1 hour** after an alert | Without it, the 1-hour lookback re-alerts the same event 12 times |

**Incident settings**

| Setting | Value |
|---|---|
| Create incidents from alerts | **Enabled** |
| Alert grouping | **Enabled**, limit to alerts created within **5 hours** |
| Group alerts | **Grouping alerts into a single incident if the selected entity types and details match** > **Account** |
| Re-open closed matching incidents | Disabled |

**Automated response:** leave empty (Part 5 adds the automation rule). **Review + create > Save.**

### 3.3 Why these tuning choices (write in your evidence)

| Knob | Lab value | Trade-off |
|---|---|---|
| Frequency | 5 min | Lower = faster detection, more query load |
| Lookback | 1 h | Must exceed ingestion delay; larger lookback needs suppression or dedupe |
| Grouping (alert) | per event | Per result gives precise entities; "group all events" gives one alert per run |
| Suppression | 1 h | Prevents duplicates; risk: a second malicious change within the hour does not alert separately (incident grouping still adds the alert if the rule fires again later) |
| Incident grouping | by Account, 5 h | One incident per caller's burst of changes |

> Alternative: an **NRT** rule (runs every minute, no lookback setting, no suppression needed because each event is processed once). Use it for the highest-value detections. `AzureActivity` is supported.

### 3.4 Verify the rule

```bash
source ~/d29.env
az rest --method get --url "https://management.azure.com${LAW_ID}/providers/Microsoft.SecurityInsights/alertRules?api-version=2024-09-01" \
  --query "value[?properties.displayName=='SC500 - Azure role assignment created'].{name:properties.displayName, every:properties.queryFrequency, lookback:properties.queryPeriod, suppress:properties.suppressionDuration, enabled:properties.enabled}" -o table
```

---

## Part 4: Trigger a benign incident (10 min)

Create a harmless **Reader** assignment for a synthetic user, then remove it.

```bash
source ~/d29.env
RG_SCOPE=$(az group show -n $RG_SEC --query id -o tsv)
az role assignment create --assignee "$TEST_USER" --role Reader --scope "$RG_SCOPE" -o none && date -u +"Assigned at %H:%M UTC"
sleep 60
az role assignment delete --assignee "$TEST_USER" --role Reader --scope "$RG_SCOPE" && date -u +"Removed at %H:%M UTC"
```

Optional second test for **High** severity (still harmless, removed within a minute):

```bash
az role assignment create --assignee "$TEST_USER" --role Reader --scope "/subscriptions/$SUB_ID" -o none
sleep 60
az role assignment delete --assignee "$TEST_USER" --role Reader --scope "/subscriptions/$SUB_ID"
```

Within 10–25 minutes (Activity log delay + 5-minute schedule): **Defender portal > Investigation & response > Incidents & alerts > Incidents.** Expected: an incident **Role assignment by \<you\> at ResourceGroupOrResource scope** (Medium), and if you did the second test, a **High** alert grouped into the same incident (same Account within 5 hours).

---

## Part 5: Automation rule (10 min)

**Microsoft Sentinel > Configuration > Automation > + Create > Automation rule**

| Setting | Value |
|---|---|
| Name | `SC500 - triage role assignment incidents` |
| Trigger | **When incident is created** |
| Conditions | **Analytic rule name** > **Contains** > `SC500 - Azure role assignment created` |
| Actions (in order) | 1. **Add tags**: `privileged-change`, `sc500-lab` |
| | 2. **Assign owner**: yourself (or the Responder persona from Day 28) |
| | 3. **Add task**: `1. Confirm the change` / *Find the change ticket or ask the caller. No ticket = suspicious.* |
| | 4. **Add task**: `2. Check role and scope` / *Owner, User Access Administrator or Contributor at subscription scope is critical.* |
| | 5. **Add task**: `3. Contain or close` / *Remove if unapproved; approved test = benign positive.* |
| Rule expiration | Indefinite |
| Order | 1 |

**Apply.**

**Severity by scope (second rule, optional):** **+ Create > Automation rule**, name `SC500 - escalate subscription-scope grants`, trigger *When incident is created*, conditions *Analytic rule name contains SC500* **and** *Severity equals High*, action **Change status: Active** and **Add tags** `escalate-subscription-scope`. This shows how automation reacts to the severity the rule already set.

**Test:** rerun the Part 4 commands with a different synthetic user (or wait 1 hour for suppression to end). On the new incident, the **Tasks** pane shows 3 tasks, **Tags** shows both tags and **Owner** is set within a few seconds of creation. Automation rules only run on incidents created **after** the rule exists.

---

## Part 6: Managed-identity playbook (15 min)

The lab allows a playbook only if it fits the budget. A consumption Logic App with one action costs fractions of a cent per run, so build it.

### 6.1 Create the playbook
**Microsoft Sentinel > Configuration > Automation > + Create > Playbook with incident trigger**

| Tab | Setting | Value |
|---|---|---|
| Basics | RG / Name / Region | `rg-sc500-sec-cc` / `pb-sc500-triage-comment` / Canada Central |
| | Log Analytics diagnostics | off |
| Connections | Microsoft Sentinel | **Connect with managed identity** |

**Create and continue to designer.** In the designer:
1. The trigger **Microsoft Sentinel incident** is already there.
2. **+ New step** > search **Microsoft Sentinel** > **Add comment to incident (V3)**.
   - **Incident ARM id**: dynamic content **Incident ARM ID**
   - **Incident comment message**: `Playbook pb-sc500-triage-comment: received at ` + expression `utcNow()` + `. Check the three tasks. Synthetic lab data only.`
3. **Save.**

Check **Logic App > Settings > Identity > System assigned: On** (the wizard enables it).

### 6.2 Scope the playbook's permissions
The playbook's identity needs to comment on incidents, which is **Microsoft Sentinel Responder** on the workspace's RG. Nothing more.

```bash
source ~/d29.env
PB_MI=$(az resource show -g $RG_SEC -n pb-sc500-triage-comment --resource-type Microsoft.Logic/workflows --query identity.principalId -o tsv)
az role assignment create --assignee-object-id $PB_MI --assignee-principal-type ServicePrincipal \
  --role "Microsoft Sentinel Responder" --scope $(az group show -n $RG_SEC --query id -o tsv)
az role assignment list --assignee $PB_MI --all --query "[].{role:roleDefinitionName,scope:scope}" -o table
```

Expected: exactly one row, Sentinel Responder on `rg-sc500-sec-cc`.

### 6.3 Let Sentinel run playbooks in that RG
**Defender portal > System > Settings > Microsoft Sentinel > (workspace) > General / Settings > Playbook permissions > Configure permissions** > tick `rg-sc500-sec-cc` > **Apply.**
(Azure portal equivalent: **Microsoft Sentinel > Settings > Settings > Playbook permissions**.)

This grants the **Azure Security Insights** service principal **Microsoft Sentinel Automation Contributor** on that RG only. Verify:

```bash
SI_SP=$(az ad sp show --id 98785600-1bb7-4fb9-b9fa-19afe2c8a360 --query id -o tsv)
az role assignment list --assignee $SI_SP --all --query "[].{role:roleDefinitionName,scope:scope}" -o table
```

### 6.4 Wire it into the automation rule and test
Edit `SC500 - triage role assignment incidents` > **+ Add action > Run playbook** > `pb-sc500-triage-comment` > **Apply.** Trigger another benign assignment (Part 4, new synthetic user). Then:
- **Logic App > Overview > Runs history**: one **Succeeded** run.
- Incident > **Activity log / Comments**: the playbook comment.

**Who can run it manually:** the Day 28 **Playbook Operator** persona can see and run the playbook from an incident (**Run playbook**) but cannot open it in the designer. Test it if you have that user.

---

## Part 7: Investigate and close the incident (10 min)

Open the incident in **Incidents & alerts**.

1. **Attack story / Overview:** note the alerts, severity, and the custom details `Scope`, `ScopeLevel`, `CorrelationId`.
2. **Assets / Entities:** the **Account** (you), the **IP** (Cloud Shell egress) and the **Azure resource** (`rg-sc500-sec-cc`). Open the account entity page and look at its recent activity.
3. **Timeline:** build it in your evidence:

| Time (UTC) | Source | Event |
|---|---|---|
| | AzureActivity | `ROLEASSIGNMENTS/WRITE` Reader for TEST_USER on rg-sc500-sec-cc |
| | AzureActivity | `ROLEASSIGNMENTS/DELETE` same assignment |
| | Sentinel | Alert created (rule run) |
| | Sentinel | Incident created; automation: tags, owner, tasks; playbook comment |

Supporting query (the delete pairs with the create):

```kusto
AzureActivity
| where TimeGenerated > ago(4h)
| where OperationNameValue has "ROLEASSIGNMENTS" and ActivityStatusValue in~ ("Success", "Succeeded")
| project TimeGenerated, OperationNameValue, Caller, CallerIpAddress, Scope = tostring(parse_json(Properties).entity)
| order by TimeGenerated asc
```

4. **Tasks:** mark all three complete, with a note on each.
5. **Close:** **Resolve incident** > classification **Informational, expected activity** > determination **Security testing**, comment `Planned SC-500 Day 29 benign test; assignment removed at <time>; no further action.` (In Sentinel API terms this is *BenignPositive – SuspiciousButExpected*.)

**Least-privilege check:** as the Day 28 **Reader** persona, open the incident. You can read it but **Resolve** and **Assign** are unavailable. As **Responder**, you can assign and close but cannot edit the analytics rule.

---

## Part 8: Purview Audit and Day 27 correlation

**Licensed lane (E5 / Purview Audit in Defender XDR):** **Defender portal > Hunting > Advanced hunting:**

```kusto
CloudAppEvents
| where Timestamp > ago(7d)
| where Application has "SharePoint" and (ActionType has "Sharing" or ObjectName has "partner-roster")
| project Timestamp, AccountDisplayName, ActionType, ObjectName, IPAddress
| order by Timestamp asc
```

Also **Purview portal > Audit > Search** for the Day 27 agent/SharePoint changes (*Shared file, folder, or site*, *Removed permission*).

**Works on any tenant: Entra audit in Sentinel.** Day 28 connected Entra **audit logs**, so the Day 27 agent identity changes (blueprint, FIC, `accountEnabled=false`) are in `AuditLogs`. Correlate them with Azure role changes by the same caller:

```kusto
let agentChanges = AuditLogs
| where TimeGenerated > ago(14d)
| where TargetResources has_any ("Pathfinder Case Summary", "pcs-dev", "pcs-prod")
| project TimeGenerated, Source = "Entra", Actor = tostring(InitiatedBy.user.userPrincipalName), Operation = OperationName,
          Target = tostring(TargetResources[0].displayName);
let roleChanges = AzureActivity
| where TimeGenerated > ago(14d)
| where OperationNameValue has "ROLEASSIGNMENTS" and ActivityStatusValue in~ ("Success", "Succeeded")
| project TimeGenerated, Source = "Azure", Actor = Caller, Operation = OperationNameValue,
          Target = tostring(parse_json(Properties).entity);
union agentChanges, roleChanges
| order by TimeGenerated asc
```

Expected: the Day 27 *Add service principal* / *Update service principal* rows and the Day 27 2.3 **Storage Blob Data Reader** grant for `pcs-dev`, in one timeline. Record how this would correlate in a real investigation: *same actor, same hour, identity created then granted data access* is exactly the pattern Day 30's capstone investigates.

---

## Part 9: Failure test matrix

| # | Test | How | Expected | Actual |
|---|---|---|---|---|
| 1 | Facility filter | 1.3 `daemon.info` line | Not in `Syslog` | |
| 2 | CEF parsed | 1.5 | `CommonSecurityLog` row, `DeviceAction=deny` | |
| 3 | Windows DCR is narrow | 2.1 JSON view | 9 event IDs only | |
| 4 | Rule fires once per change | Part 4 | 1 alert per assignment (suppression) | |
| 5 | Severity by scope | Part 4 optional test | RG = Medium, subscription = High | |
| 6 | Automation applies | Part 5 | Tags, owner, 3 tasks | |
| 7 | Playbook identity scoped | 6.2 | Only Sentinel Responder on the RG | |
| 8 | Playbook runs | 6.4 | Run Succeeded + comment | |
| 9 | Reader cannot close | Part 7 | Resolve unavailable | |
| 10 | Burst VM gone | 1.6 | No `vm-sc500-d29` resources | |

---

## Part 10: Teardown

**Today:**

```bash
source ~/d29.env
az resource list -g $RG_VM --query "[?contains(name,'d29')].{name:name,type:type}" -o table   # must be empty
az role assignment list --assignee "$TEST_USER" --all -o table                              # no leftover Reader
```

**Keep until Day 30** (free, used by the capstone): the analytics rule, both automation rules, the playbook (it only runs on matching incidents), and the DCRs.

**End-of-day cost check:** **Cost Management > Cost analysis** grouped by **Resource**, last 7 days. The VM and disk should show only today's minutes. Record the checkpoint block.

---

## Part 11: Bicep replay

Folder: [`IaC/day-29-sentinel-detections`](../../IaC/day-29-sentinel-detections)

```
main.bicep                       resource-group scope; targets an EXISTING Sentinel workspace
main.bicepparam                  defaults to the Day 28 replay workspace (law-sc500-sec-bicep-cc)
modules/detection.bicep          scheduled rule (same query, entities, custom details, dynamic severity, 5m/1h, suppression 1h,
                                 incident grouping by Account) + automation rule (tags, optional owner, 3 tasks, optional playbook)
modules/playbook.bicep           consumption Logic App, system MI, Sentinel connection with MI auth, add-comment action,
                                 Sentinel Responder for the MI on the RG, Automation Contributor for Azure Security Insights
modules/collection-rules.bicep   Linux DCR (auth/authpriv Warning+, CEF on local4) + Windows DCR (9 event IDs), optional VM associations
modules/dcr-association.bicep    association helper (works across resource groups)
```

### 11.1 Validate and deploy onto the Day 28 replay (safest)

```bash
source ~/d29.env
cd ~/SC-500/IaC/day-29-sentinel-detections
az bicep build --file main.bicep
az deployment group what-if -g rg-sc500-sec-bicep-cc -f main.bicep -p main.bicepparam -p incidentOwnerObjectId=$ME
az deployment group create -g rg-sc500-sec-bicep-cc -n d29-bicep -f main.bicep -p main.bicepparam -p incidentOwnerObjectId=$ME
```

With the playbook:

```bash
SI_SP=$(az ad sp show --id 98785600-1bb7-4fb9-b9fa-19afe2c8a360 --query id -o tsv)
az deployment group create -g rg-sc500-sec-bicep-cc -n d29-bicep -f main.bicep -p main.bicepparam \
  -p incidentOwnerObjectId=$ME deployPlaybook=true sentinelServicePrincipalObjectId=$SI_SP
```

The replay workspace only sees Azure Activity if you deployed Day 28 with `connectAzureActivity=true`. Then repeat Part 4 and watch the incident appear in that workspace.

### 11.2 Teardown

```bash
az group delete -n rg-sc500-sec-bicep-cc --yes --no-wait   # removes the Day 28 + Day 29 replay together
```

If you deployed onto the portal workspace instead, delete the replay objects individually:

```bash
for r in $(az resource list -g $RG_SEC --tag day=29 --query "[].id" -o tsv); do az resource delete --ids $r; done
# Analytics and automation rules are child resources of the workspace: delete them in the Sentinel UI (Analytics / Automation).
```

---

## Part 12: Production notes

**Detection engineering**
- Store rules as code (this Bicep or Sentinel **Repositories**) and promote them through dev → prod workspaces with PR review.
- Start every new rule with a **7-day dry run** (incident creation off, or a test workspace) and review false positives before enabling incidents.
- Enrich instead of filtering: join role assignments with **PIM** activations (`AuditLogs` *Add member to role completed (PIM activation)*) so approved just-in-time changes drop to Low.
- Watch the most dangerous roles specifically: Owner, User Access Administrator, Role Based Access Control Administrator, Contributor at subscription scope, Key Vault Administrator.

**Automation**
- Automation rules for routing (tags, owners, severity, tasks). Playbooks only for actions that need external systems (ticketing, Teams, containment).
- Playbooks use **managed identity** with the narrowest Sentinel role (Responder), plus a separate role only on the resource they contain (for example *User Access Administrator* scoped to one RG for an auto-remove playbook, behind an approval step).
- Grant **Playbook permissions** only on the playbook RG. Keep playbooks in their own RG.

**Collection**
- One DCR per purpose, assigned by Azure Policy to tagged servers. Review DCRs quarterly for creep.
- CEF/Syslog forwarders in pairs behind a load balancer, filtered at the appliance, with ingestion-time DCR transformations to drop noise.
- Windows: start from the event ID list above; add 4698/4702 (scheduled tasks), 7045 (service install), 4104 (PowerShell script block, from the PowerShell channel) when you have the budget.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| No `Syslog` rows | AMA not installed or no association; DCR created before the VM's identity existed | 1.2 verify commands; re-save the DCR resources tab |
| `daemon.info` row appears | Facility set too broad | Edit the DCR: only auth/authpriv at Warning |
| No `CommonSecurityLog` row | Message not CEF-formatted, or facility differs from the DCR | Message must start with `CEF:0|`; facility `local4` |
| Rule never fires | No `AzureActivity` data; or `ActivityStatusValue` values differ | 0.3; run the query without the status filter |
| Duplicate alerts | Suppression off with 1 h lookback | Turn suppression on (3.2) |
| Automation rule did not apply | Incident created before the rule existed, or the condition name differs | Trigger a new incident; check condition text |
| Playbook not listed in *Run playbook* | Playbook permissions not granted for the RG | 6.3 |
| Playbook run fails 403 on comment | Logic App MI lacks Sentinel Responder | 6.2, wait 5 min |
| `az vm create` size not available | B2ats_v2 capacity in the region | Use `Standard_B1s` (similar price) |

---

## Evidence checklist

Copy [`templates/evidence-log.md`](../../templates/evidence-log.md) to `labs/completed/day-29.md` and attach:

- [ ] Cost checkpoint at start and end; VM create and delete times
- [ ] Linux DCR JSON (facilities, levels), association, AMA extension state, `Syslog` rows without the daemon line
- [ ] CEF DCR and `CommonSecurityLog` row (or forwarder design)
- [ ] Windows DCR XPath and the event ID table; WEF diagram
- [ ] Rule settings (query, entities, custom details, dynamic severity, 5m/1h, suppression, grouping)
- [ ] Role assignment create/delete commands with times; incident screenshot
- [ ] Automation rule; incident with tags, owner, tasks
- [ ] Playbook designer, MI role assignment (one row), Playbook permissions, successful run, comment on incident
- [ ] Timeline table, closure classification, Reader vs Responder check
- [ ] Correlation query output (Part 8)
- [ ] Failure test matrix filled in

Redact subscription IDs, object IDs and IP addresses.

---

## Sources

- [Syslog and CEF via AMA](https://learn.microsoft.com/azure/sentinel/connect-cef-syslog-ama) · [CEF via AMA connector](https://learn.microsoft.com/azure/sentinel/data-connectors/common-event-format-cef-via-ama) · [Data collection rules overview](https://learn.microsoft.com/azure/azure-monitor/data-collection/data-collection-rule-overview)
- [Windows Security Events via AMA](https://learn.microsoft.com/azure/sentinel/data-connectors/windows-security-events-via-ama) · [Collect Windows events with AMA (XPath)](https://learn.microsoft.com/azure/azure-monitor/agents/data-collection-windows-events) · [Windows Event Forwarding](https://learn.microsoft.com/windows/security/operating-system-security/device-management/use-windows-event-forwarding-to-assist-in-intrusion-detection)
- [Create scheduled analytics rules](https://learn.microsoft.com/azure/sentinel/create-analytics-rules) · [Alert details and dynamic severity](https://learn.microsoft.com/azure/sentinel/customize-alert-details) · [Entity mapping](https://learn.microsoft.com/azure/sentinel/map-data-fields-to-entities) · [NRT rules](https://learn.microsoft.com/azure/sentinel/near-real-time-rules)
- [Automation rules](https://learn.microsoft.com/azure/sentinel/automate-incident-handling-with-automation-rules) · [Incident tasks](https://learn.microsoft.com/azure/sentinel/incident-tasks) · [Playbooks and permissions](https://learn.microsoft.com/azure/sentinel/automation/automate-responses-with-playbooks) · [Authenticate playbooks with managed identity](https://learn.microsoft.com/azure/sentinel/automation/authenticate-playbooks-to-sentinel)
- [Investigate incidents in the Defender portal](https://learn.microsoft.com/defender-xdr/investigate-incidents) · [CloudAppEvents table](https://learn.microsoft.com/defender-xdr/advanced-hunting-cloudappevents-table)
- [Sentinel alertRules REST/Bicep reference](https://learn.microsoft.com/azure/templates/microsoft.securityinsights/alertrules) · [automationRules reference](https://learn.microsoft.com/azure/templates/microsoft.securityinsights/automationrules)
