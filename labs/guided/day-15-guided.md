# Day 15 Guided Lab: Defender for Servers, MDVM, Arc and Machine Configuration

> Companion to [`labs/day-15-defender-servers.md`](../day-15-defender-servers.md). Every objective in that lab is covered here as click-by-click portal steps, verification commands, a Bicep replay and a teardown.
> Checked against Microsoft Learn and the Azure retail price API on **2026-12-05**. Portal labels drift over time. If a label differs, search the blade for the setting name used here.
> **Builds on [Day 14](day-14-guided.md).** You need `vm-sc500-conv01` (deallocated), its NSG with JIT, Bastion Developer, and Defender for Servers Plan 2 switched on in Day 14 step 0.4.

| | |
|---|---|
| **Time** | About 2.5 hours, plus waiting time for Defender data (start Part 0 early) |
| **Region** | Canada Central (`canadacentral`) |
| **Estimated cost** | **About US$0.25 to US$0.60** (details in [Budget](#budget-and-cost-estimate)) |
| **Biggest risk** | Leaving **Defender for Servers P2** and the VMs running after today. P2 costs US$0.02/server/hr once the trial ends, and an Arc server adds Machine Configuration charges. A second risk is leaking the **Arc onboarding secret**: you delete that service principal as soon as onboarding finishes. |

---

## Contents

0. [Prep (15 min)](#part-0-prep-15-min)
1. [Plan status and coverage (10 min)](#part-1-plan-status-and-coverage-10-min)
2. [Defender for Endpoint provisioning and health (15 min)](#part-2-defender-for-endpoint-provisioning-and-health-15-min)
3. [Vulnerability findings (MDVM) and agentless scanning (20 min)](#part-3-vulnerability-findings-mdvm-and-agentless-scanning-20-min)
4. [JIT and File Integrity Monitoring (20 min)](#part-4-jit-and-file-integrity-monitoring-20-min)
5. [Recommendations and extensions (10 min)](#part-5-recommendations-and-extensions-10-min)
6. [Harmless alert validation (15 min)](#part-6-harmless-alert-validation-15-min)
7. [Investigation: trace a safe weakness (15 min)](#part-7-investigation-trace-a-safe-weakness-15-min)
8. [Decision record: Plan 1 vs Plan 2 (10 min)](#part-8-decision-record-plan-1-vs-plan-2-10-min)
9. [**Hybrid lane: Arc-enabled server (40 min)**](#part-9-hybrid-lane-arc-enabled-server-40-min)
10. [Machine Configuration on Azure VM and Arc server (20 min)](#part-10-machine-configuration-on-azure-vm-and-arc-server-20-min)
11. [Failure test matrix](#part-11-failure-test-matrix)
12. [Teardown and cost check](#part-12-teardown-and-cost-check)
13. [Bicep replay](#part-13-bicep-replay)
14. [Production notes for server protection at scale](#part-14-production-notes-for-server-protection-at-scale)
15. [Troubleshooting](#troubleshooting) and [evidence checklist](#evidence-checklist)

---

## Objective map

| Lab objective (from `day-15-defender-servers.md`) | Where it is done | Evidence |
|---|---|---|
| Confirm Defender for Servers P2 trial status and covered resources | 1 | Plan/trial output, coverage query |
| Defender for Endpoint provisioning and health | 2 | `MDE.Linux` extension, `mdatp health`, device in Defender portal |
| MDVM findings | 3.1 to 3.2 | Recommendation with CVEs, advanced hunting result |
| Agentless VM scanning status | 3.3 | Setting On, scan results |
| JIT and FIM configuration | 4 | JIT configured tab, `MDCFileIntegrityMonitoringEvents` row |
| Relevant recommendations and extensions | 5 | Recommendation list, extension list |
| Supported harmless alert validation (no malware) | 6 | EICAR alert, sample alerts |
| Plan 1 vs Plan 2 decision record | 8 | Decision record |
| Arc onboarding with a scoped service principal | 9.1 to 9.5 | Connected machine resource, `azcmagent show` |
| Connected machine, extension management, Defender coverage | 9.6 | Extension list, Defender coverage |
| One Machine Configuration definition on Azure and Arc servers, compliance | 10 | Compliant then NonCompliant then Compliant |
| Arc endpoints and permissions documented | 9.7 | Endpoint and permission table |
| Safe weakness: recommendation → resource → owner → telemetry | 7 | Trace table |
| Agentless scanning vs agent-based EDR | 3.4 | Comparison table |
| Delete VM RG, Arc machine, onboarding credentials, no trial servers left | 12 | Empty listings, plan Off |

---

## Budget and cost estimate

| Item | Price (Canada Central) | Lab usage | Estimate |
|---|---|---|---:|
| `vm-sc500-conv01` Standard_B2als_v2 | US$0.0418/hr | about 3 h | US$0.13 |
| `vm-sc500-arc01` Standard_B2als_v2 (simulated on-premises server) | US$0.0418/hr | about 1.5 h | US$0.06 |
| OS disks, Standard SSD E4 | about US$0.08/day each | 1 day | US$0.16 |
| Defender for Servers P2 | US$0.02/server/hr; **US$0 during the trial** | 3 servers (2 VMs + 1 Arc), a few hours | US$0 (trial) or about US$0.15 |
| Arc-enabled server (control plane) | free | | US$0 |
| Machine Configuration | free on Azure VMs; small per-server monthly charge on Arc, prorated | 1.5 h | < US$0.01 |
| FIM data in `law-sc500-sec-cc` | first 5 GB/month free per billing account; P2 adds a daily ingestion benefit; daily cap 0.2 GB | a few KB | US$0 |
| Bastion Developer | free | | US$0 |
| **Total** | | | **about US$0.35 (US$0.60 worst case)** |

Days 14 and 15 together stay under US$1.20, well inside the US$11 combined cap in the plan.

**Rules for this lab**
1. Start the VM **first** (Part 0). Defender data accumulates while you read.
2. Delete the Arc onboarding service principal **the moment** onboarding succeeds (9.5), not at the end.
3. Teardown (Part 12) deletes both VMs, the Arc resource and the policy assignment, and turns Defender for Servers off.

---

## Architecture you will build

```mermaid
flowchart LR
    subgraph az["Azure: rg-sc500-vm-cc"]
      VM1["vm-sc500-conv01<br/>Azure VM (Day 14)<br/>MDE.Linux + Machine Config ext"]
      VM2["vm-sc500-arc01<br/>Azure VM pretending to be on-prem<br/>guest agent off, IMDS blocked"]
      ARC["arc-sc500-onprem01<br/>Microsoft.HybridCompute/machines"]
    end
    VM2 -->|"azcmagent connect<br/>(scoped SP, deleted after)"| ARC
    MDC["Defender for Cloud<br/>Servers P2: MDE, MDVM,<br/>agentless scan, JIT, FIM"] --> VM1
    MDC --> ARC
    POL["Azure Policy: Machine Configuration<br/>Audit Linux accounts without passwords<br/>IncludeArcMachines = true"] --> VM1
    POL --> ARC
    VM1 & ARC -.->|"FIM events"| LAW["law-sc500-sec-cc"]
    VM1 & ARC -.->|"EDR telemetry, alerts"| XDR["Microsoft Defender portal<br/>(Defender XDR)"]
```

---

## Part 0: Prep (15 min)

### 0.1 Cost checkpoint and start the VM
Run the cost checkpoint in **Cost Management > Cost analysis > Daily costs**. Then:

```bash
cat > ~/d15.env <<'EOF2'
export LOC=canadacentral
export RG_VM=rg-sc500-vm-cc
export RG_CORE=rg-sc500-core-cc
export RG_SEC=rg-sc500-sec-cc
export VNET=vnet-app
export SUBNET=snet-vm
export NSG=nsg-vm-sc500
export VM=vm-sc500-conv01
export ARCVM=vm-sc500-arc01
export ARCNAME=arc-sc500-onprem01
export LAW=law-sc500-sec-cc
export SUB_ID=$(az account show --query id -o tsv)
export TENANT_ID=$(az account show --query tenantId -o tsv)
EOF2
source ~/d15.env
az vm start -g $RG_VM -n $VM --no-wait
```

### 0.2 Register the providers Arc and Machine Configuration need (free)
```bash
for p in Microsoft.HybridCompute Microsoft.GuestConfiguration Microsoft.HybridConnectivity Microsoft.AzureArcData; do az provider register -n $p; done
az provider list --query "[?namespace=='Microsoft.HybridCompute' || namespace=='Microsoft.GuestConfiguration' || namespace=='Microsoft.HybridConnectivity' || namespace=='Microsoft.AzureArcData'].{ns:namespace, state:registrationState}" -o table
```
Wait until all four show `Registered` before Part 9.

---

## Part 1: Plan status and coverage (10 min)

### 1.1 Plan and trial
**Defender for Cloud > Environment settings >** your subscription **> Defender plans.** The Servers row shows **On**, Plan **Plan 2**, and a trial banner or remaining days.

```bash
az security pricing show -n VirtualMachines \
  --query "{tier:pricingTier, plan:subPlan, trialLeft:freeTrialRemainingTime, extensions:extensions[].{name:name, on:isEnabled}}" -o jsonc
```
Expect `Standard`, `P2`, a `P2xD...` trial value, and `AgentlessVmScanning` `True`.

### 1.2 Covered resources
**Defender for Cloud > Inventory**. Filter **Resource type = Virtual machines**. The **Defender for Cloud** column for `vm-sc500-conv01` shows **On**, and the agent monitoring column shows the Defender for Endpoint status.

```bash
az graph query -q "resources
| where type =~ 'microsoft.compute/virtualmachines' or type =~ 'microsoft.hybridcompute/machines'
| where resourceGroup =~ 'rg-sc500-vm-cc'
| project name, type, location, power=tostring(properties.extended.instanceView.powerState.code)" -o table
```
(Answer **Y** if `az graph` asks to install the `resource-graph` extension.)

---

## Part 2: Defender for Endpoint provisioning and health (15 min)

Defender for Servers deploys Defender for Endpoint (MDE) as the `MDE.Linux` VM extension. The first deployment in a tenant can take **up to 12 hours**, which is why Day 14 enabled the plan early.

### 2.1 Extension state
```bash
source ~/d15.env
az vm extension list -g $RG_VM --vm-name $VM --query "[].{name:name, type:typePropertiesType, state:provisioningState}" -o table
# Expect MDE.Linux | MDE.Linux | Succeeded   (plus GuestAttestation from Day 14)
```
Portal: **VM > Settings > Extensions + applications** shows `MDE.Linux` **Provisioning succeeded**.

If `MDE.Linux` is missing, open **Defender for Cloud > Recommendations**, search *EDR solution should be installed on Virtual Machines*, and check that the VM is listed as **Unhealthy** with a **Fix** button. Select **Fix**, then continue with Part 3 while it installs.

### 2.2 Health inside the VM (JIT first)
Request JIT access exactly as in Day 14 step 5.4 (port 22, source `168.63.129.16`, 1 hour). Then **VM > Connect > Bastion** with your `.pem`.

```bash
mdatp health --field healthy                        # true
mdatp health --field licensed                       # true
mdatp health --field real_time_protection_enabled   # true
mdatp health --field passive_mode_enabled           # true or false; see note
mdatp health --field edr_machine_id                 # a GUID = device ID in the Defender portal
mdatp health --field definitions_status             # up_to_date
```
> **Passive vs active.** In passive mode MDE detects and reports but does not remediate. That is enough for today's alert test. Production servers with no other antivirus should run in active mode. The mode is set in the Defender portal's endpoint security policies.

### 2.3 Device in the Defender portal
Go to **security.microsoft.com > Assets > Devices** and search `vm-sc500-conv01`. Open it and note the **Onboarding status: Onboarded**, **Health state: Active**, **Exposure level** and the **Security recommendations** tab.

**Screenshot:** `mdatp health` output and the device page.

---

## Part 3: Vulnerability findings (MDVM) and agentless scanning (20 min)

### 3.1 Findings in Defender for Cloud
**Defender for Cloud > Recommendations**, search **Machines should have vulnerability findings resolved**. Open it, then select `vm-sc500-conv01` under **Affected resources**. You see a list of CVEs with severity, affected package and fix version.

The Ubuntu image is usually a few weeks old, so you should see some findings. If the list is empty, the first scan has not finished yet (up to 24 hours for agentless, a few hours for MDE). Come back after Part 9.

### 3.2 Same data in the Defender portal (MDVM)
**security.microsoft.com > Endpoints > Vulnerability management > Weaknesses** (CVE view) or **> Inventories** (software view). Filter to the device.

**Advanced hunting** (security.microsoft.com > Investigation & response > Hunting > Advanced hunting):
```kusto
DeviceTvmSoftwareVulnerabilities
| where DeviceName startswith "vm-sc500"
| summarize CVEs = dcount(CveId), Packages = make_set(SoftwareName, 10) by DeviceName, VulnerabilitySeverityLevel
| order by DeviceName asc, VulnerabilitySeverityLevel asc
```

### 3.3 Agentless scanning status
**Environment settings > subscription > Defender plans > Servers > Settings**: **Agentless scanning for machines** is **On**. Select **Edit configuration** to see the exclusion-tags option. You would use it to skip, for example, machines tagged `noscan=true`.

How it works: every 24 hours Defender takes a **snapshot of the OS disk**, mounts it in an isolated Microsoft-managed environment, and inventories packages, finds vulnerabilities, secrets and malware. The snapshot is then deleted. Nothing runs inside your VM.

Evidence of agentless results:
```bash
az graph query -q "securityresources
| where type =~ 'microsoft.security/assessments/subassessments'
| where tolower(id) contains 'vm-sc500-conv01'
| extend sev = tostring(properties.status.severity), title = tostring(properties.displayName)
| summarize count() by sev
| order by sev asc" -o table
```
Also check **Defender for Cloud > Recommendations**, search **Machines should have secrets findings resolved**. It is Healthy unless the disk contains plaintext keys.

### 3.4 Agentless scanning vs agent-based EDR (fill into your evidence)

| | Agentless scanning (P2) | Defender for Endpoint EDR (P1 and P2) |
|---|---|---|
| How | Disk snapshot, analysed outside the VM | Sensor in the guest kernel/user space |
| Freshness | About every 24 h | Real time |
| Finds | Vulnerable packages, secrets on disk, malware at rest, configuration | Process, network, file and login behavior; attacks in progress; can isolate and remediate |
| Needs | Nothing in the VM; works on stopped VMs | Agent, outbound connectivity, CPU/RAM |
| Blind spots | Memory-only attacks, anything between scans | Machines where the agent is missing or unhealthy |
| Use it for | Coverage of everything, including unmanaged VMs | Detection and response on important servers |

Conclusion for your notes: **they solve different problems**. Agentless is broad and fast to deploy. EDR is deep and real time. P2 gives both, and they cross-check each other's coverage.

---

## Part 4: JIT and File Integrity Monitoring (20 min)

### 4.1 JIT configuration (from Day 14)
**Defender for Cloud > Workload protections > Just-in-time VM access > Configured** tab. `vm-sc500-conv01` is listed with port 22, and the **Last access** column shows today's request.

```bash
az security jit-policy list --query "[].{name:name, rg:resourceGroup, vms:virtualMachines[].id}" -o jsonc
az network nsg rule list -g $RG_VM --nsg-name $NSG --query "[?contains(name,'JIT')].{access:access, source:sourceAddressPrefix, dest:destinationAddressPrefix}" -o table
```

### 4.2 Enable File Integrity Monitoring
FIM in P2 uses the Defender for Endpoint sensor (no other agent) and stores events in a Log Analytics workspace you choose.

1. **Environment settings > subscription > Defender plans > Servers > Settings**.
2. **File Integrity Monitoring**: toggle **On**, then select **Edit configuration**.
3. **Workspace:** `law-sc500-sec-cc` (from Day 13; daily cap 0.2 GB).
4. **Recommended to monitor > Edit**: Status **Enabled**, keep all recommended Linux entities and all change types. Select **Apply**.
5. **Apply > Continue**, then **Save** on the Defender plans page.
6. **Workload protections > File Integrity Monitoring > Settings**: check for missing prerequisites and apply the fixes it suggests.

### 4.3 Generate a harmless change and find it
In the Bastion session:
```bash
echo "# sc500 day15 FIM test $(date -u +%FT%TZ)" | sudo tee -a /etc/hosts
sudo sed -i '/sc500 day15 FIM test/d' /etc/hosts      # revert: produces a second change event
```
FIM events take **30 to 60 minutes** to arrive the first time. Carry on and check later in **law-sc500-sec-cc > Logs**:
```kusto
MDCFileIntegrityMonitoringEvents
| where TimeGenerated > ago(4h)
| project TimeGenerated, Computer, ChangeType, MonitoredEntityType, FilePath, FileName, InitiatingProcessName, InitiatingProcessAccountName
| order by TimeGenerated desc
```
Expect `/etc/hosts` with ChangeType **Modified**, initiated by `tee` and `sed` as `root`. The portal view is **Workload protections > File Integrity Monitoring > Changes**.

---

## Part 5: Recommendations and extensions (10 min)

```bash
source ~/d15.env
az vm extension list -g $RG_VM --vm-name $VM --query "[].{name:name, publisher:publisher, autoUpgrade:enableAutomaticUpgrade, state:provisioningState}" -o table

az graph query -q "securityresources
| where type == 'microsoft.security/assessments'
| where tolower(tostring(properties.resourceDetails.Id)) contains 'vm-sc500-conv01'
| project recommendation=tostring(properties.displayName), status=tostring(properties.status.code), severity=tostring(properties.metadata.severity)
| order by status desc, severity asc" -o table
```
Note for each **Unhealthy** item who would own it at NCES (platform team, app owner, security). Typical items on this VM:
- *Machines should have vulnerability findings resolved* (Part 3)
- *System updates should be installed on your machines (powered by Azure Update Manager)* (Part 7)
- *Machines should be configured securely* / OS baseline findings (P2 OS configuration assessment)
- *EDR configuration issues should be resolved* if MDE is in passive mode or has an issue

---

## Part 6: Harmless alert validation (15 min)

Use only Microsoft's documented test methods. **Never download real malware.** EICAR is a harmless industry-standard test string that every antivirus treats as a detection.

### 6.1 EICAR on the Linux VM (Defender for Endpoint)
In the Bastion session:
```bash
cd /tmp && curl -O https://secure.eicar.org/eicar.com.txt
mdatp threat list            # shows the EICAR detection
```
Within about 10 minutes, **Defender for Cloud > Security alerts** shows an alert for `vm-sc500-conv01` (for example *"EICAR_Test_File malware was detected"*), and **security.microsoft.com > Incidents & alerts** shows the same alert with the full process tree.

### 6.2 Sample alerts (no VM needed)
**Defender for Cloud > Security alerts > Sample alerts** > select the subscription > plan **Servers** > **Create sample alerts**. These are labelled **Sample alert** and point at simulated resources.

### 6.3 Close them out
Open each alert, set **Status: Resolved** (Defender for Cloud) or **Classify: Informational, expected activity: Security testing** (Defender portal). Classifying test activity keeps your detections clean.

**Screenshot:** the EICAR alert in both portals.

---

## Part 7: Investigation: trace a safe weakness (15 min)

The weakness is **missing OS updates**, which is built in and harmless. Day 14 enabled **periodic assessment**, so Update Manager has already scanned the VM.

1. **VM > Operations > Updates** shows pending updates by classification (Security, Other). Select **Check for updates** if it is empty.
2. **Defender for Cloud > Recommendations > System updates should be installed on your machines (powered by Azure Update Manager)**. The VM is **Unhealthy**.
3. Fill in the trace:

| Step | Value |
|---|---|
| Recommendation | System updates should be installed on your machines |
| Affected resource | `vm-sc500-conv01` (Azure VM, Canada Central) |
| Evidence | Update Manager assessment: N security updates pending (list 2 to 3 packages) |
| Remediation owner | Platform/OS team (NCES: server operations), with app owner sign-off for the reboot window |
| Remediation | Update Manager **One-time update** (classification Security, reboot if required), or a maintenance configuration for recurring patching |
| Expected telemetry after the fix | Update Manager history shows Succeeded. MDVM CVE count for the affected packages drops. The recommendation turns Healthy after the next assessment (up to 24 h). |
| Detection if not fixed | Secure score stays lower; Sentinel could alert on critical CVEs older than SLA |

4. Optional fix now (about 5 minutes): **VM > Updates > One-time update**: classification **Security**, reboot option **Reboot if required**, **Install**.

---

## Part 8: Decision record: Plan 1 vs Plan 2 (10 min)

| Capability | Plan 1 (about US$0.0067/server/hr) | Plan 2 (US$0.02/server/hr) |
|---|:-:|:-:|
| Defender for Endpoint EDR + core MDVM | ✓ | ✓ |
| Agentless scanning (vulnerabilities, secrets, malware) | | ✓ |
| Premium MDVM (baselines, browser extensions, certificates, firmware) | | ✓ |
| OS configuration assessment (MCSB compute baselines) | | ✓ |
| OS updates assessment in Defender for Cloud | | ✓ |
| File Integrity Monitoring | | ✓ |
| Just-in-time machine access | | ✓ |
| Network map, free data ingestion benefit | | ✓ |
| Enable per resource | ✓ | subscription only (can disable per resource) |

Copy [`templates/decision-record.md`](../../templates/decision-record.md) to `labs/completed/day-15-servers-plan.md`. A model answer you can adapt:

> **Decision:** **Plan 2** for the Pathfinder production subscription. **Plan 1** (per-resource) for dev/test VMs that hold synthetic data only.
> **Requirements that force P2:** JIT for vendor access (Day 14), FIM on systems that store case notes (integrity evidence), agentless coverage for VMs where the agent cannot run, and premium MDVM baselines.
> **Cost:** about US$15/server/month vs US$5. For NCES's handful of servers the difference is small next to the incident-response value.
> **Revisit:** if the server count grows past 50, or a third-party EDR replaces MDE.

---

## Part 9: Hybrid lane: Arc-enabled server (40 min)

You need a disposable "on-premises" Linux server. Microsoft documents how to **evaluate Arc on an Azure VM**: disable the Azure guest agent and block the Azure Instance Metadata Service (IMDS), so the Arc agent does not detect Azure. This is for **evaluation only**, never for production. It costs about 6 cents and needs no home lab.

### 9.1 Create the disposable server
**Virtual machines > + Create > Azure virtual machine**. Use the same values as Day 14 step 2.1, with these differences:

| Setting | Value |
|---|---|
| Name | `vm-sc500-arc01` |
| Security type | Trusted launch, Secure Boot ✓, vTPM ✓, **Integrity monitoring off** (no extension) |
| SSH public key source | **Use existing key stored in Azure** > `vm-sc500-conv01_key` (same `.pem`) |
| Encryption at host | optional |
| Management | system-assigned identity **off**, auto-shutdown ✓, periodic assessment **off** |
| Boot diagnostics | Enable with managed storage account |

Select **Create**.

### 9.2 Create a scoped onboarding service principal
The principal can only create Arc machines in **one resource group**. It is a secret-bearing credential, so it lives for minutes.

```bash
source ~/d15.env
az role definition list --name "Azure Connected Machine Onboarding" --query "[].{name:roleName, id:name}" -o table
SP=$(az ad sp create-for-rbac -n sp-sc500-arc-onboard --role "Azure Connected Machine Onboarding" \
      --scopes /subscriptions/$SUB_ID/resourceGroups/$RG_VM -o json)
SP_APPID=$(echo $SP | jq -r .appId); echo "appId=$SP_APPID"
echo $SP | jq -r .password      # copy it now; you paste it once into the VM in 9.4
```
Portal alternative: **Azure Arc > Additional setup (or Management) > Service principals > + Add**, with the role **Azure Connected Machine Onboarding** and scope `rg-sc500-vm-cc`.

> The portal flow **Azure Arc > Machines > Onboard/Create > Onboard existing machines** generates the same script that 9.4 runs by hand. Walk through it with **Authenticate machines automatically** and your service principal, and download `OnboardingScript.sh` to compare.

### 9.3 Prepare the VM for evaluation
1. **`vm-sc500-arc01` > Settings > Extensions + applications.** Uninstall anything listed. If Defender already pushed `MDE.Linux`, uninstall it. Wait until the list is empty.
2. Connect with **Connect > Bastion** (`azureuser`, same `.pem`). No JIT policy exists on this VM, so the default rules let Bastion in. That is a good reminder that JIT protects only the VMs you enrol.
3. In the Bastion session:
```bash
export MSFT_ARC_TEST=true
sudo systemctl set-environment MSFT_ARC_TEST=true
sudo systemctl stop walinuxagent && sudo systemctl disable walinuxagent
sudo iptables -I OUTPUT 1 -d 169.254.169.254 -j REJECT     # block Azure IMDS (not persistent; do not reboot)
curl -s -m 3 -H Metadata:true "http://169.254.169.254/metadata/instance?api-version=2021-02-01" || echo "IMDS blocked: OK"
```
Use `iptables` rather than `ufw`. Enabling `ufw` with its default inbound deny can cut your Bastion session.

### 9.4 Install the Connected Machine agent and connect
Still in the Bastion session. Replace the three values with your own:
```bash
wget -q https://gbl.his.arc.azure.com/azcmagent-linux -O ~/install_linux_azcmagent.sh
sudo bash ~/install_linux_azcmagent.sh
azcmagent version

sudo azcmagent check --location canadacentral          # outbound endpoint test; every row should be reachable

read -r  -p "SP appId: " SP_APPID
read -rs -p "SP secret: " SP_SECRET; echo
sudo azcmagent connect \
  --service-principal-id "$SP_APPID" --service-principal-secret "$SP_SECRET" \
  --tenant-id "<tenant-id>" --subscription-id "<subscription-id>" \
  --resource-group "rg-sc500-vm-cc" --location "canadacentral" \
  --resource-name "arc-sc500-onprem01" --tags "project=sc500,day=15,lifetime=delete-today"
unset SP_SECRET
sudo azcmagent show        # Agent Status: Connected
```

### 9.5 Delete the onboarding credential now
The connected machine has its own managed identity from now on. The service principal is no longer needed.
```bash
source ~/d15.env
az role assignment delete --assignee $SP_APPID -g $RG_VM   # remove the role first, so no orphaned assignment is left
az ad app delete --id $SP_APPID                            # deletes the app registration, its secret and its service principal
az ad sp show --id $SP_APPID 2>/dev/null || echo "onboarding SP deleted"
az role assignment list -g $RG_VM --query "[?roleDefinitionName=='Azure Connected Machine Onboarding']" -o table   # expect empty
```

### 9.6 Verify the connected machine, extensions and Defender coverage
```bash
az connectedmachine show -g $RG_VM -n $ARCNAME --query "{status:status, os:osSku, agent:agentVersion, identity:identity.type}" -o table   # Connected
az connectedmachine extension list -g $RG_VM --machine-name $ARCNAME --query "[].{name:name, state:provisioningState}" -o table
```
Portal: **Azure Arc > Machines > arc-sc500-onprem01**: Status **Connected**, **Extensions** blade, and **Microsoft Defender for Cloud** blade.

Defender for Servers P2 covers Arc machines at subscription level and pushes `MDE.Linux` to them. The extension appears in the list within about 30 to 60 minutes. Check again after Part 10. **Defender for Cloud > Inventory** now lists `arc-sc500-onprem01` with type *Azure Arc machine*.

> Lab artefact: the same box now appears twice (`vm-sc500-arc01` as an Azure VM and `arc-sc500-onprem01` as Arc). Each is a separate billed server for Defender. Real on-premises servers appear only once.

### 9.7 Document what onboarding needs (for a real on-premises rollout)

| Need | Value |
|---|---|
| Outbound (TCP 443) | `management.azure.com`, `login.microsoftonline.com`, `login.windows.net`, `pas.windows.net`, `*.his.arc.azure.com`, `*.guestconfiguration.azure.com`, `guestnotificationservice.azure.com` / `*.guestnotificationservice.azure.com`, `azgn*.servicebus.windows.net`, `*.waconazure.com` (optional), `download.microsoft.com` and `packages.microsoft.com` (agent install), Defender for Endpoint URLs. Run `azcmagent check` to confirm. |
| Proxy / private | `azcmagent config set proxy.url`, or Azure Arc **Private Link Scope** with private endpoints over VPN/ExpressRoute |
| Permissions to onboard | **Azure Connected Machine Onboarding** on the target RG (create/read machines only) |
| Permissions to manage | **Azure Connected Machine Resource Administrator** (extensions, delete), **Reader** for viewers |
| Local permissions | root/sudo to install the agent |
| Providers | Microsoft.HybridCompute, Microsoft.GuestConfiguration, Microsoft.HybridConnectivity, Microsoft.AzureArcData |
| Credential hygiene | Short-lived secret or certificate, scoped to one RG, deleted after the wave; never stored in scripts or repos |

---

## Part 10: Machine Configuration on Azure VM and Arc server (20 min)

You assign one built-in **Machine Configuration** (guest configuration) audit to both machines: **Audit Linux machines that have accounts without passwords**.

### 10.1 Prerequisites on the Azure VM
Arc machines have the machine configuration agent built in. Azure VMs need a system-assigned identity (enabled on Day 14) and the extension:
```bash
source ~/d15.env
az vm extension set -g $RG_VM --vm-name $VM -n ConfigurationforLinux --publisher Microsoft.GuestConfiguration --enable-auto-upgrade true -o none
az vm extension list -g $RG_VM --vm-name $VM --query "[?publisher=='Microsoft.GuestConfiguration'].{name:name,state:provisioningState}" -o table
```

### 10.2 Assign the policy (portal)
**Policy > Authoring > Definitions**, search **Audit Linux machines that have accounts without passwords** > **Assign policy**.

| Tab | Setting | Value |
|---|---|---|
| Basics | Scope | your subscription / `rg-sc500-vm-cc` |
| | Assignment name | `SC-500 Day 15: Audit Linux machines that have accounts without passwords` |
| | Policy enforcement | Enabled |
| Parameters | Untick **Only show parameters that need input or review** | |
| | **Include Arc connected servers** | **true** |
| | Effect | AuditIfNotExists |
| Remediation | | nothing (audit only) |
| Non-compliance messages | | `A local Linux account has an empty password. Lock it (passwd -l) or delete it.` |

**Review + create > Create.** Then start an evaluation:
```bash
az policy state trigger-scan -g $RG_VM --no-wait
```
The first results take **15 to 30 minutes**. The guest agent checks every 15 minutes after that.

### 10.3 Check compliance
```bash
az graph query -q "guestconfigurationresources
| where tolower(id) contains '/resourcegroups/rg-sc500-vm-cc/'
| where name contains 'LinuxPassword'
| project machine=tostring(split(id,'/')[8]), assignment=name, status=tostring(properties.complianceStatus), checked=tostring(properties.lastComplianceStatusChecked)" -o table
```
Portal: **Policy > Compliance >** the assignment, or search the portal for **Guest Assignments**. **Expected:** both `vm-sc500-conv01` and `arc-sc500-onprem01` are **Compliant**.

### 10.4 Make one machine non-compliant safely, then fix it
On the **Arc** server (Bastion session), create a throwaway account with an empty password. Password SSH is disabled and `sshd` refuses empty passwords, so the account cannot be used remotely:
```bash
sudo useradd -m sc500-nopw && sudo passwd -d sc500-nopw
sudo awk -F: '($2==""){print "empty password:", $1}' /etc/shadow
```
Wait 15 to 30 minutes and rerun the 10.3 query. `arc-sc500-onprem01` turns **NonCompliant**. Open the guest assignment to see the reason naming `sc500-nopw`. Then fix it:
```bash
sudo userdel -r sc500-nopw
```
After the next check the machine returns to **Compliant**. If you are short on time, record NonCompliant and move on to teardown. The fix is proven by `userdel`.

---

## Part 11: Failure test matrix

| # | Test | Command / place | Expected | Actual |
|---|---|---|---|---|
| 1 | P2 active with trial | 1.1 | `Standard`, `P2` | |
| 2 | MDE healthy | 2.2 | `healthy true`, `licensed true` | |
| 3 | Vulnerability findings present and traceable | 3.1, 3.2 | CVE list for the VM | |
| 4 | Agentless results exist without any agent action | 3.3 | Sub-assessments for the VM | |
| 5 | SSH closed without JIT | Bastion to `vm-sc500-conv01` with no active request | Fails | |
| 6 | FIM records a change to `/etc/hosts` | 4.3 | Rows in `MDCFileIntegrityMonitoringEvents` | |
| 7 | EICAR raises an alert | 6.1 | Alert in Defender for Cloud and the Defender portal | |
| 8 | Arc install refuses to run on an unprepared Azure VM | Skip 9.3 on a fresh VM (optional) | Installer detects Azure and exits | |
| 9 | Onboarding credential no longer exists | `az ad sp show --id $SP_APPID` (do not `az login` as the SP in Cloud Shell; it replaces your session) | "does not exist" | |
| 10 | Machine Configuration detects empty password | 10.4 | NonCompliant, then Compliant after `userdel` | |
| 11 | Same policy evaluates Azure VM and Arc server | 10.3 | Two rows | |

---

## Part 12: Teardown and cost check

Order matters. The NSG is attached to a subnet in the core RG, so delete the VMs, then the subnet, then the resource group.

```bash
source ~/d15.env
# 1) Policy assignment (stops Arc Machine Configuration charges and guest assignments)
ASSIGN=$(az policy assignment list -g $RG_VM --query "[?contains(displayName,'Day 15')].name" -o tsv); echo $ASSIGN
[ -n "$ASSIGN" ] && az policy assignment delete -g $RG_VM -n $ASSIGN

# 2) Arc resource (the VM is deleted next, so no agent uninstall is needed)
az connectedmachine delete -g $RG_VM -n $ARCNAME --yes

# 3) VMs (OS disks and NICs have delete-with-VM set)
az vm delete -g $RG_VM -n $ARCVM --yes
az vm delete -g $RG_VM -n $VM --yes

# 4) Subnet and Bastion Developer in the core VNet
az network vnet subnet delete -g $RG_CORE --vnet-name $VNET -n $SUBNET
az network bastion list --query "[?sku.name=='Developer'].{name:name, rg:resourceGroup}" -o tsv | while read n g; do az network bastion delete -n "$n" -g "$g"; done

# 5) Whatever is left in the VM RG (NSG, JIT policy, SSH key resource), then the RG
az resource list -g $RG_VM --query "[].{name:name, type:type}" -o table
az group delete -n $RG_VM --yes
```

**Turn Defender for Servers off** (Day 19 and Day 20 can switch it on again; re-enabling inside the 30-day trial window stays free):
```bash
az security pricing create -n VirtualMachines --tier free
az security pricing show -n VirtualMachines --query "{tier:pricingTier, plan:subPlan}" -o table   # Free
```
Portal equivalent: **Environment settings > subscription > Defender plans > Servers > Off > Save.** This also removes FIM collection.

**Prove nothing is left:**
```bash
az vm list --query "[?starts_with(name,'vm-sc500')].name" -o tsv                 # empty
az connectedmachine list --query "[].name" -o tsv                                 # empty
az disk list --query "[?contains(name,'sc500')].name" -o tsv                      # empty
az network public-ip list --query "[].name" -o tsv                                # nothing from Days 14-15
az ad sp list --display-name sp-sc500-arc-onboard --query "[].appId" -o tsv       # empty
az group show -n $RG_VM 2>/dev/null || echo "rg-sc500-vm-cc deleted"
```
**Keep:** `law-sc500-sec-cc`, which still holds the FIM rows for evidence and is reused by Sentinel on Day 28.

**End-of-day cost check:** **Cost Management > Cost analysis**, grouped by **Resource**, last 7 days. Expect only cents for the two VMs and disks. Record the checkpoint block.

---

## Part 13: Bicep replay

Folder: [`IaC/day-15-defender-servers`](../../IaC/day-15-defender-servers)

```
main.bicep                          subscription scope
  Microsoft.Security/pricings       Defender for Servers P2 / P1 / Off, agentless scanning, optional FIM workspace
modules/machine-config-audit.bicep  policy assignment (IncludeArcMachines = true) on the VM resource group
modules/arc-onboarding-role.bicep   optional: Azure Connected Machine Onboarding role for an existing SP
main.bicepparam                     your values (no secrets)
```

**Why the Arc install itself is not in Bicep.** Installing the Connected Machine agent is a guest-OS action on a non-Azure machine. ARM cannot reach it. At scale you run the onboarding script with Ansible, Group Policy, Configuration Manager or a golden image, and Bicep owns everything around it: the RG, the role assignment, policies, Private Link Scope and Defender plans. The onboarding service principal is also not in Bicep, because its secret would land in deployment history.

Run the replay **before** teardown (while the VM, Arc machine and RG still exist), or after re-running the Day 14 Bicep with `policyResourceGroup=rg-sc500-vm-bicep-cc`.

### 13.1 Validate and deploy
```bash
source ~/d15.env
cd ~/SC-500 && git pull && cd IaC/day-15-defender-servers
LAW_ID=$(az monitor log-analytics workspace show -g $RG_SEC -n $LAW --query id -o tsv)
# Remove the portal assignment from 10.2 first so you can see Bicep recreate the result
az policy assignment list -g $RG_VM --query "[?contains(displayName,'Day 15')].name" -o tsv | xargs -r -I{} az policy assignment delete -g $RG_VM -n {}

az bicep build --file main.bicep
az deployment sub what-if  -l $LOC -n d15-bicep -f main.bicep -p main.bicepparam -p fimWorkspaceResourceId=$LAW_ID
az deployment sub create   -l $LOC -n d15-bicep -f main.bicep -p main.bicepparam -p fimWorkspaceResourceId=$LAW_ID
```
If the deployment rejects the `FileIntegrityMonitoring` extension (its property names are thinly documented in the API reference), redeploy with `fimWorkspaceResourceId=''` and keep FIM configured from the portal (4.2).

### 13.2 Verify
```bash
az security pricing show -n VirtualMachines --query "{tier:pricingTier, plan:subPlan, ext:extensions[].{n:name,on:isEnabled}}" -o jsonc
az policy assignment show -g $RG_VM -n sc500-d15-linux-nopw-audit --query "{name:displayName, arc:parameters.IncludeArcMachines.value}" -o table
az policy state trigger-scan -g $RG_VM --no-wait
```

### 13.3 Teardown with Bicep
```bash
az deployment sub create -l $LOC -n d15-bicep-off -f main.bicep -p main.bicepparam -p serversPlan=Off assignMachineConfigurationAudit=false
az policy assignment delete -g $RG_VM -n sc500-d15-linux-nopw-audit   # Bicep incremental mode does not delete; remove it explicitly
```
Then complete [Part 12](#part-12-teardown-and-cost-check) for the VMs, Arc machine and RG.

---

## Part 14: Production notes for server protection at scale

**Plan rollout**
- Enable Defender for Servers at the **management group** with Azure Policy (*Configure Microsoft Defender for Servers to be enabled* / plan-specific built-ins), so new subscriptions are covered automatically. Use resource-level **P1** or per-resource P2 exclusion for genuinely low-value VMs.
- Agentless exclusions by **tag** for appliances where snapshots are not allowed. Document each one.

**Defender for Endpoint**
- Run **active mode** on Linux servers that have no other antivirus. Manage exclusions centrally (Defender portal or Intune for servers), never with local `mdatp` edits.
- Monitor sensor health with the *EDR configuration issues should be resolved* recommendation and the Defender portal's device health views. Alert on devices that stop reporting.

**Vulnerability and patch flow**
- MDVM findings → owner by tag (`owner=`, `app=`) → **Azure Update Manager** maintenance configurations with SLA by severity (for example critical in 7 days). Track exceptions in Defender for Cloud **exemptions** with an expiry date.

**FIM**
- Monitor only what matters: system binaries, `/etc`, SSH config, cron, web roots and app config. Noisy paths burn ingestion and attention. Route FIM tables to the Sentinel workspace and alert on changes outside change windows.

**Arc at scale**
- Onboard with a **certificate-based** service principal or with Configuration Manager / Group Policy / Ansible, one principal per wave, deleted after. Use an **Arc Private Link Scope** when servers cannot reach public endpoints.
- Lock down local extension use with `azcmagent config set extensions.allowlist` (or blocklist), and disable guest configuration or remote features you do not use (`azcmagent config set incomingconnections.enabled false`, `config.mode monitor` for read-only machines).
- RBAC: onboarding role for the pipeline only, **Resource Administrator** for the platform team, and monitor `Microsoft.HybridCompute/machines/extensions/write` in the Activity log, because extensions run as root/SYSTEM.

**Machine Configuration**
- Assign the **Linux/Windows security baseline** initiatives in audit first, then **DeployIfNotExists** prerequisites (*Deploy prerequisites to enable Guest Configuration policies on virtual machines*) so new Azure VMs get the extension and identity automatically.
- Author custom configurations with the GuestConfiguration PowerShell module, store packages in a private storage account, and use **ApplyAndAutoCorrect** only after testing.

**Integration:** connect **Microsoft Defender XDR** and **Defender for Cloud** to Sentinel (Day 28). Use the P2 data ingestion benefit for security tables, and keep server telemetry in the same workspace as identity and cloud signals.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| `MDE.Linux` missing after hours | First tenant onboarding still running, or no outbound access | Check the *EDR solution should be installed* recommendation **Fix**; confirm the subnet has outbound access (Day 14 step 1.2) |
| `mdatp health` → `licensed false` | Onboarding package not applied yet | Wait 30 minutes; check **security.microsoft.com > Settings > Endpoints > Onboarding** |
| No vulnerability findings | First scan pending (up to 24 h for agentless) | Do Parts 9 and 10 first; check again before teardown, or record "pending" with the scan status |
| No `MDCFileIntegrityMonitoringEvents` table | FIM just enabled, or workspace prerequisite missing | Wait up to 60 minutes; **FIM > Settings** lists missing prerequisites |
| EICAR download produces no alert | Real-time protection off, or the alert is still processing | `mdatp health --field real_time_protection_enabled`; wait 10 minutes; use Sample alerts as the fallback |
| Arc install says "running on Azure VM" | A step in 9.3 was skipped or IMDS is reachable | Repeat 9.3 (all extensions removed, guest agent stopped, IMDS blocked), then rerun the installer |
| `azcmagent connect` 403 | Role not yet propagated, or the scope is the wrong RG | Wait 2 to 5 minutes; check the role assignment on `rg-sc500-vm-cc` |
| Arc machine shows **Disconnected** later | VM rebooted (iptables rule lost, guest agent states) or VM stopped | Expected in the lab; it does not matter once you delete it |
| No guest assignment for the Azure VM | Extension or system identity missing | 10.1; check **VM > Identity** is On |
| Subnet delete fails "in use" | A NIC still exists in `snet-vm` | Make sure both VMs are deleted: `az network nic list -g $RG_VM -o table` |
| `az group delete` fails on the NSG | Subnet still associated | Delete the subnet first (Part 12, step 4) |

---

## Evidence checklist

Copy [`templates/evidence-log.md`](../../templates/evidence-log.md) to `labs/completed/day-15.md` and attach:

- [ ] Cost checkpoint at start and end
- [ ] Plan 2 + trial status, coverage query
- [ ] `MDE.Linux` extension, `mdatp health`, device page in the Defender portal
- [ ] MDVM recommendation with CVEs, advanced hunting result, agentless sub-assessment counts
- [ ] Agentless vs EDR comparison table
- [ ] JIT configured tab, FIM settings, FIM KQL result
- [ ] EICAR alert in both portals, sample alerts, classification
- [ ] Missing-updates trace table
- [ ] Plan 1 vs Plan 2 decision record
- [ ] Arc: `azcmagent check` + `azcmagent show`, connected machine resource, extension list, SP deletion proof
- [ ] Arc endpoints and permissions table
- [ ] Machine Configuration: Compliant → NonCompliant → Compliant (or NonCompliant + `userdel`)
- [ ] Failure test matrix filled in
- [ ] Teardown proof: empty listings, Defender for Servers `Free`

Redact subscription and tenant IDs, the SP appId and every secret.

---

## Sources

- [Defender for Servers overview](https://learn.microsoft.com/azure/defender-for-cloud/defender-for-servers-overview) · [Choose a plan](https://learn.microsoft.com/azure/defender-for-cloud/plan-defender-for-servers-select-plan) · [Defender for Cloud pricing](https://azure.microsoft.com/pricing/details/defender-for-cloud/)
- [Agentless machine scanning](https://learn.microsoft.com/azure/defender-for-cloud/concept-agentless-data-collection) · [Defender Vulnerability Management](https://learn.microsoft.com/defender-vulnerability-management/defender-vulnerability-management)
- [FIM with Defender for Endpoint](https://learn.microsoft.com/azure/defender-for-cloud/file-integrity-monitoring-enable-defender-endpoint) · [MDCFileIntegrityMonitoringEvents table](https://learn.microsoft.com/azure/azure-monitor/reference/tables/mdcfileintegritymonitoringevents)
- [Alert validation (EICAR, sample alerts)](https://learn.microsoft.com/azure/defender-for-cloud/alert-validation)
- [Evaluate Arc-enabled servers on an Azure VM](https://learn.microsoft.com/azure/azure-arc/servers/plan-evaluate-on-azure-virtual-machine) · [Onboard at scale with a service principal](https://learn.microsoft.com/azure/azure-arc/servers/onboard-service-principal) · [Network requirements](https://learn.microsoft.com/azure/azure-arc/servers/network-requirements) · [Agent security and config](https://learn.microsoft.com/azure/azure-arc/servers/security-overview)
- [Machine Configuration overview](https://learn.microsoft.com/azure/governance/machine-configuration/overview) · [Arc servers built-in policies](https://learn.microsoft.com/azure/azure-arc/servers/policy-reference)
- [Pricings REST API (Defender plans and extensions)](https://learn.microsoft.com/rest/api/defenderforcloud/pricings/update)
