# Day 18 Guided Lab: Defender for Containers

> Companion to [`labs/day-18-defender-containers.md`](../day-18-defender-containers.md). Every objective in that lab is covered here as portal steps, a verification after each step, a comparison exercise, a Bicep replay and the **full teardown of the Days 16 to 18 environment**.
> Checked against Microsoft Learn on **2026-12-05**. Defender for Cloud blades and recommendation names change often. If a name differs, search the blade for the key word used here (for example "vulnerab", "root", "read-only").
> **Prerequisite:** [Day 16](day-16-guided.md) and [Day 17](day-17-guided.md) finished: `aks-sc500-cc` (stopped), `acrsc500<SUFFIX>`, `~/d16.env` and `~/d17.env`, and the security workspace `law-sc500-sec-cc` from Day 13.

| | |
|---|---|
| **Time** | 2 hours hands-on, plus **1 to 24 hours of waiting** for signals. Plan the day as: morning setup, afternoon review, teardown in the evening (Option A), or teardown next morning (Option B). |
| **Region** | Canada Central (`canadacentral`) |
| **Estimated cost** | **About US$1.50** (Option A, same-day teardown), **about US$4** (Option B, overnight for attack paths). The Defender plan itself is inside its **30-day free trial**. Details in [Budget](#budget-and-cost-estimate). |
| **Biggest risk** | Forgetting that **deleting the cluster does not turn the Defender plan off**. With no clusters left it bills nothing, but it starts billing (per vCore) the moment any new cluster or VM-based node appears after the trial. The teardown records the trial end date and the Day 30 switch-off. |

---

## Contents

0. [Start, variables, and a findings generator (10 min)](#part-0-start-variables-and-a-findings-generator-10-min)
1. [Enable Defender for Containers (15 min)](#part-1-enable-defender-for-containers-15-min)
2. [Verify the sensor, Azure Policy and agentless posture (20 min)](#part-2-verify-the-sensor-azure-policy-and-agentless-posture-20-min)
3. [Registry image assessment: coverage and cadence (15 min)](#part-3-registry-image-assessment-coverage-and-cadence-15-min)
4. [Official simulations only (20 min)](#part-4-official-simulations-only-20-min)
5. [Inspect: vulnerabilities, posture, alerts, explorer, attack paths (30 min)](#part-5-inspect-vulnerabilities-posture-alerts-explorer-attack-paths-30-min)
6. [Remediate and time the posture update (20 min + wait)](#part-6-remediate-and-time-the-posture-update-20-min--wait)
7. [Compare the four control types](#part-7-compare-the-four-control-types)
8. [Failure and coverage test matrix](#part-8-failure-and-coverage-test-matrix)
9. [Export evidence and tear down Days 16 to 18](#part-9-export-evidence-and-tear-down-days-16-to-18)
10. [Bicep replay](#part-10-bicep-replay)
11. [Production notes](#part-11-production-notes) · [Troubleshooting](#troubleshooting) · [Evidence checklist](#evidence-checklist) · [Sources](#sources)

---

## Objective map

| Lab objective (from `day-18-defender-containers.md`) | Where it is done | Evidence |
|---|---|---|
| Enable Defender for Containers for the subscription; record trial status and cost estimate | Part 1 | Plan page screenshot, `az security pricing show` |
| Start AKS; verify sensor/extension health and agentless Kubernetes posture | 0.2, Part 2 | Defender pods Running, `securityProfile.defender`, trusted access binding, inventory "On" |
| Confirm ACR image assessment coverage and scan cadence/triggers | Part 3 | Recommendation with your registry, cadence table |
| Only Microsoft's official mock image/chart or documented alert simulation | Part 4 | Simulation tool output, mock image import |
| Inspect registry/image vulnerabilities | 5.1 | Findings for `mdc-mock-0001` / your images |
| Inspect Kubernetes posture findings | 5.2 | Root / read-only FS / limits findings on `legacy` |
| Inspect runtime / control-plane alerts | 5.3 | Security alerts list from the simulation |
| Inspect Cloud Security Explorer relationships | 5.4 | Query result |
| Attack paths when they appear | 5.5 | Attack path or "requires Defender CSPM / not yet" note |
| Remediate one namespace or workload issue; record time to posture update | Part 6 | Before/after timestamps |
| Compare admission prevention, posture detection, registry VA, runtime detection | Part 7 | Completed table |
| Safety rules | Part 4 header | Statement in evidence |
| Export, delete AKS + ACR RG, confirm nodes/disks/LBs/IPs/identities/role assignments are gone; plan stays | Part 9 | Empty query outputs |

---

## Budget and cost estimate

| Item | Price used | Option A (same day) | Option B (overnight) |
|---|---|---:|---:|
| Node `Standard_D2as_v5` | about US$0.096/hr | 6 h: US$0.58 | 24 h: US$2.30 |
| Defender for Containers | **Free for the 30-day trial.** After the trial: commonly listed at about **US$6.87 per vCore per month** (confirm on the plan page). Our node has 2 vCores, about US$0.019/hr. | US$0 (trial) | US$0 (trial) |
| Registry image scans | 20 free scans per billed vCore per month are included; a handful of images | US$0 | US$0 |
| Log Analytics ingestion (sensor data into `law-sc500-sec-cc`) | Daily cap 0.2 GB from Day 13, so the worst case is about US$0.60/day | ≤ US$0.30 | ≤ US$0.60 |
| Ingress controller public IP + LB rule (Option B mock attack path only) | about US$0.03/hr | | US$0.60 |
| Day 16 standing charge (disk, LB, IP, ACR, PE) until teardown | about US$1/day | US$0.50 | US$1.00 |
| **Total** | | **about US$1.50** | **about US$4.50** |

The Day 18 cap is US$8. Both options fit. **If the plan page shows no trial** (for example it was enabled earlier on this subscription), the plan adds only about US$0.12 (Option A) or US$0.45 (Option B), because it bills per vCore-hour of running nodes and stops the moment the cluster is deleted.

**Which option?** Option A covers every objective except attack paths, which can take up to 24 hours and also need the **Defender CSPM** plan. Day 19 turns on Defender CSPM anyway. Choose **Option B** only if you want to see the container attack path today; then turn on the Defender CSPM trial a day early (5.5).

---

## Architecture you will build

```mermaid
flowchart LR
    subgraph SUB["Subscription: Defender for Containers = ON (trial)"]
      subgraph RG["rg-sc500-aks-cc"]
        ACR["ACR acrsc500SUFFIX<br/>pathfinder/*, mdc-mock-0001"]
        subgraph AKS["aks-sc500-cc"]
          SEN["Defender sensor (DaemonSet)<br/>runtime events"]
          POL["Azure Policy add-on (Gatekeeper)<br/>data-plane hardening checks"]
          NSP["pathfinder (restricted)"]
          NSL["legacy (weak on purpose)"]
          SIM["simulation tool pods (temporary)"]
        end
      end
    end
    MDC["Microsoft Defender for Cloud"]
    ACR -->|"agentless VA (Registry access): on push + daily"| MDC
    AKS -->|"agentless discovery (K8S API access, trusted access)"| MDC
    SEN -->|"runtime telemetry"| LAW["law-sc500-sec-cc (0.2 GB/day cap)"]
    SEN --> MDC
    POL --> MDC
    MDC --> OUT["Recommendations · Security alerts · Cloud Security Explorer · Attack paths (Defender CSPM)"]
```

---

## Part 0: Start, variables, and a findings generator (10 min)

### 0.1 Cost checkpoint
**Cost Management > Cost analysis > Daily costs.** Fill in the checkpoint block.

### 0.2 Start the cluster
```bash
source ~/d17.env
az aks start -g $RG_AKS -n $AKS
az aks get-credentials -g $RG_AKS -n $AKS --overwrite-existing && kubelogin convert-kubeconfig -l azurecli
kubectl get nodes && kubectl -n pathfinder get pods
```

### 0.3 Day 18 variables
```bash
cat > ~/d18.env <<'EOF'
source ~/d17.env
export RG_SEC=rg-sc500-sec-cc
export LAW=law-sc500-sec-cc
export LAW_ID=$(az monitor log-analytics workspace show -g $RG_SEC -n $LAW --query id -o tsv)
export SUB_ID=$(az account show --query id -o tsv)
EOF
source ~/d18.env && echo ${LAW_ID##*/}
cd ~/SC-500 && git pull
```

### 0.4 Deploy the deliberately weak "legacy" workload now
Posture findings take time to appear, so start the clock early. The workload is **not privileged and not exposed**. It only sleeps, but it runs as root with no limits in a namespace with no PSA.

```bash
cd ~/SC-500/IaC/day-18-defender-containers/k8s
envsubst '${ACR}' < legacy-workload.yaml | kubectl apply -f -
kubectl -n legacy get pods
date -u +"legacy deployed at %H:%M UTC"
```

---

## Part 1: Enable Defender for Containers (15 min)

### 1.1 Turn the plan on
**Microsoft Defender for Cloud > Management > Environment settings > (your subscription) > Defender plans**

1. Find the **Containers** row. Note the **Pricing** column (per vCore/month) and any **trial** text for your evidence.
2. Set **Status** to **On**.
3. In the same row select **Settings** (the "Monitoring coverage" / "Settings" link) and set every component **On**:

| Component (portal label) | What it gives you | Today |
|---|---|---|
| **Agentless scanning for machines** | Node disk and running-image scanning without the registry | On |
| **Defender sensor** | Runtime threat detection (process, network, DNS, binary drift, antimalware) | On |
| **Azure Policy** (for Kubernetes) | Data-plane hardening checks through Gatekeeper | On |
| **K8S API access** | Agentless discovery, control-plane posture, inventory (uses AKS trusted access) | On |
| **Registry access** | Agentless vulnerability assessment of registry images | On |

4. Next to **Defender sensor**, select **Edit configuration** (if offered) and choose **Custom workspace** > `law-sc500-sec-cc`. This keeps sensor data under the 0.2 GB/day cap you set on Day 13. If the option is not shown, you set it from the CLI in 2.1.
5. **Continue > Save** at the top of the plans page.

### 1.2 Record the plan state
```bash
source ~/d18.env
az security pricing show -n Containers --query "{tier:pricingTier, trialLeft:freeTrialRemainingTime, enabledAt:enablementTime, ext:extensions[].{name:name, on:isEnabled}}" -o jsonc
```
Expected: `tier: Standard`, `trialLeft` like `P29D23H...` (days left in the trial). Write the **trial end date** in your evidence and in your Day 30 checklist. If `trialLeft` is `PT0S`, there is no trial: use the after-trial figure from the Budget.

---

## Part 2: Verify the sensor, Azure Policy and agentless posture (20 min)

Auto-provisioning through policy can take **up to a few hours**. To keep the lab moving, enable the sensor and the policy add-on on this cluster directly (same result, minutes instead of hours).

### 2.1 Defender sensor on the cluster
```bash
source ~/d18.env
cat > /tmp/defender.json <<EOF
{"logAnalyticsWorkspaceResourceId": "$LAW_ID"}
EOF
az aks update -g $RG_AKS -n $AKS --enable-defender --defender-config /tmp/defender.json
az aks show -g $RG_AKS -n $AKS --query securityProfile.defender -o jsonc
kubectl -n kube-system get pods -o wide | grep -i microsoft-defender
```
Expected: `securityMonitoring.enabled: true`, the workspace ID is `law-sc500-sec-cc`, and `microsoft-defender-collector-ds-*`, `microsoft-defender-collector-misc-*` and `microsoft-defender-publisher-ds-*` pods are **Running**.

### 2.2 Azure Policy add-on (data-plane hardening)
```bash
az aks enable-addons -g $RG_AKS -n $AKS --addons azure-policy
kubectl -n kube-system get pods | grep -i azure-policy
kubectl -n gatekeeper-system get pods
```
Expected: `azure-policy-*` and `azure-policy-webhook-*` in `kube-system`, `gatekeeper-audit-*` and `gatekeeper-controller-*` in `gatekeeper-system`, all **Running**. Gatekeeper syncs policy assignments about every 15 minutes.

### 2.3 Agentless posture (K8S API access)
Defender reads the Kubernetes API through **AKS trusted access** (no credentials in the cluster):

```bash
az aks trustedaccess rolebinding list -g $RG_AKS --cluster-name $AKS --query "[].{name:name, roles:roles, source:sourceResourceId}" -o jsonc
```
Expected (can take up to an hour after 1.1): a binding whose source is a `Microsoft.Security/pricings` resource with a Defender role. Empty for now is fine. Come back to it after Part 4.

### 2.4 Check coverage in the portal
1. **Defender for Cloud > General > Inventory**: filter **Resource type = Kubernetes service**. Open `aks-sc500-cc`. **Defender for Cloud plans** shows **Containers: On**, and the **Installed applications / extensions** view lists the Defender sensor.
2. **Defender for Cloud > Recommendations**: search **"Defender profile"** or **"sensor"**. The recommendation that AKS clusters should have the Defender sensor enabled should move to **Healthy** within a few hours. Note its current state and the time.
3. **Kubernetes service > Settings > Microsoft Defender for Cloud** (or **Security** on newer portals) shows the plan status and the cluster's open recommendations.

---

## Part 3: Registry image assessment: coverage and cadence (15 min)

### 3.1 Import Microsoft's official mock image
Microsoft's attack-path test uses an image named `mdc-mock-0001` built from `alpine`. Defender treats that repository name as a **mock vulnerable image**, so findings appear without using a real vulnerable or malicious image.

```bash
source ~/d18.env
az acr import -n $ACR --source docker.io/library/alpine:latest --image mdc-mock-0001:latest
az acr repository list -n $ACR -o table
date -u +"mock image imported at %H:%M UTC"
```
> Docker Hub can rate-limit anonymous pulls. If the import fails with `toomanyrequests`, retry in a few minutes.

### 3.2 Record the scan cadence (fill into evidence)

| Trigger | Behaviour (Microsoft Learn, 2026-12) |
|---|---|
| Image pushed or imported | Scanned, typically **within a few hours** |
| Daily rescan | Images **pushed in the last 30 days**, **pulled in the last 30 days**, or **running in a monitored cluster** |
| Image not pushed/pulled for 30 days and not running | **Not rescanned**; a pull re-activates it |
| Running-container inventory | About every 24 h with agentless discovery; **near real time** with the Defender sensor |
| Deleted image | Findings usually removed within 1 hour (up to 3 days) |
| Prerequisites | **Registry access** for registry VA; Registry access + (K8S API access **or** sensor) for runtime context |

### 3.3 Where the results appear (check after a few hours)
**Defender for Cloud > Recommendations**, search **"vulnerab"**:
- **Azure registry container images should have vulnerabilities resolved** (registry view): open it, filter to `acrsc500<SUFFIX>`, open `mdc-mock-0001`. Note severity, CVE list and the **fix version** column.
- **Azure running container images should have vulnerabilities resolved** (runtime view): appears only for images actually running in a monitored cluster.

Portal shortcut from the registry side: **Container registry > Microsoft Defender for Cloud** (or **Security**) lists the same findings for this registry.

---

## Part 4: Official simulations only (20 min)

**Safety statement (copy into evidence):** Only Microsoft's official mock image/chart and the official Defender for Cloud Kubernetes alert simulation tool are used, on a dedicated lab cluster with no production data. No real malware is uploaded, no other system is targeted, and nothing is exposed to the internet except, in Option B only, Microsoft's stub mock chart behind an ingress for less than 24 hours.

### 4.1 Kubernetes alerts simulation tool (both options)
The tool is open source and maintained by Microsoft in [Defender-for-Cloud-Attack-Simulation](https://github.com/microsoft/Defender-for-Cloud-Attack-Simulation). It needs **Helm**, **Python 3.7+** and a kubeconfig with admin rights. Cloud Shell has all three.

```bash
mkdir -p ~/d18-sim && cd ~/d18-sim
curl -sO https://raw.githubusercontent.com/microsoft/Defender-for-Cloud-Attack-Simulation/refs/heads/main/simulation.py
less simulation.py          # read it before running anything (q to quit)
kubectl config current-context   # must be aks-sc500-cc
python3 simulation.py
```
When prompted, choose **all scenarios** (or run them one at a time). Write down the start time. Expected alerts (some in minutes, some up to an hour):

| Scenario | Example alerts |
|---|---|
| Reconnaissance | Possible Web Shell activity detected · Suspicious Kubernetes service account operation detected · Network scanning tool detected · Suspicious access to workload identity token or service account token detected |
| Lateral movement | Access to cloud metadata service detected |
| Secrets gathering | Sensitive files access detected · Possible secret reconnaissance detected |
| Crypto mining | Kubernetes CPU optimization detected · Command within a container accessed ld.so.preload · Possible Cryptocoinminer download detected · A drift binary detected executing in the container · Digital currency mining related behavior detected |
| Web shell / TI domain / anti-malware | Possible Web Shell activity detected · Communication with test domain identified by threat intelligence · Kubernetes Malware execution detected |

When the tool finishes, let it remove its resources (or answer yes to its cleanup prompt), then confirm:
```bash
kubectl get ns | grep -v -E "^(default|kube-|gatekeeper|pathfinder|legacy|NAME)"   # nothing left from the tool
```

### 4.2 Option B only: official mock attack-path chart (overnight)
Skip this in Option A. It deploys Microsoft's stub chart with an internet-facing ingress so that Defender can build an "exposed workload with a vulnerable image" path. Attack paths need **Defender CSPM** (turn on its trial now: **Defender plans > Defender CSPM > On**; Day 19 would turn it on anyway).

```bash
source ~/d18.env
helm install ingress-controller oci://ghcr.io/nginxinc/charts/nginx-ingress --version 1.0.1
helm install dcspmcharts oci://mcr.microsoft.com/mdc/stable/dcspmcharts --version 1.0.0 \
  --namespace mdc-dcspm-demo --create-namespace \
  --set image=$ACR.azurecr.io/mdc-mock-0001:latest --set distribution=AZURE
kubectl -n mdc-dcspm-demo get deploy,svc,ingress
kubectl get svc ingress-controller-nginx-ingress-controller    # note the EXTERNAL-IP (a new public IP)
date -u +"mock chart deployed at %H:%M UTC"
```
Expected: `pod1` and `pod2` deployments Ready, `service1`, and an ingress with the nginx class and an IP. **Remove it in Part 9 first thing tomorrow.** It can take **up to 24 hours** for the path to appear.

---

## Part 5: Inspect: vulnerabilities, posture, alerts, explorer, attack paths (30 min)

Do this in the afternoon (Option A) or the next morning (Option B). Write the time you looked at each item.

### 5.1 Registry and image vulnerabilities
**Recommendations > "Azure registry container images should have vulnerabilities resolved"** > your registry > `mdc-mock-0001`. Record severity counts, one CVE ID, and its fixed version. Check `pathfinder/api` and `pathfinder/frontend` too: Microsoft-maintained images are often clean or low-severity, which is the point of importing trusted base images on Day 16.

### 5.2 Kubernetes posture findings
**Recommendations**, filter **Resource type = Kubernetes service** (or search the names below). Open each, then **Affected resources** > `aks-sc500-cc` > the `legacy` namespace:

| Recommendation (search term) | Expected for `legacy-batch` | Expected for `pathfinder` |
|---|---|---|
| Running containers as root user should be avoided ("root") | Unhealthy | Healthy |
| Immutable (read-only) root filesystem should be enforced for containers ("read-only") | Unhealthy | **frontend and api Unhealthy** (fixed in 6.1) |
| Container CPU and memory limits should be enforced ("limits") | Unhealthy | Healthy |
| Container with privilege escalation should be avoided ("escalation") | Unhealthy | Healthy |
| Kubernetes clusters should disable automounting API credentials ("automount") | Unhealthy | Healthy |
| Control-plane items (for example "authorized IP ranges", "private cluster") | Cluster-level, Unhealthy: an accepted lab risk; see Day 16 production notes | |

Gatekeeper's own view, which is faster than the Defender UI:
```bash
kubectl get constraints 2>/dev/null | head -20
kubectl get constraints -o json 2>/dev/null | jq -r '.items[] | select(.status.totalViolations>0) | "\(.kind): \(.status.totalViolations) violations"'
```

### 5.3 Runtime and control-plane alerts
**Defender for Cloud > Security alerts**, filter **Affected resource = aks-sc500-cc**. Open two alerts and record for each: name, severity, **MITRE ATT&CK tactic**, the pod/namespace in **Alert details**, and the **Take action** recommendations.

```bash
az security alert list --query "[?contains(to_string(entities), 'aks-sc500-cc') || contains(compromisedEntity,'aks-sc500-cc')].{time:timeGeneratedUtc, alert:alertDisplayName, sev:severity}" -o table 2>/dev/null | head -20
```

### 5.4 Cloud Security Explorer
**Defender for Cloud > Cloud Security Explorer**
1. Open **Query templates** and search **"Kubernetes"** or **"container"**. Run a template such as *"Kubernetes pods running vulnerable images"* or *"Container images with high severity vulnerabilities"*.
2. Or build it: **Select resource types: Kubernetes pod** > **+ (condition) Contains** > **Container image** > **+ With vulnerability** (severity High or Critical). Search.
3. Record the relationship chain you see: **cluster > namespace > pod > container > image > vulnerability**. This graph is what "contextual risk, not only a CI image scan" means.

Some explorer queries and all attack paths need **Defender CSPM**. If a template shows a lock or "requires Defender CSPM", note it; Day 19 enables that plan.

### 5.5 Attack paths
**Defender for Cloud > Attack path analysis**, filter by `aks-sc500-cc` or `mdc-dcspm-demo`.
- **Option A:** expect none (no internet exposure, and Defender CSPM may be off). Record "No attack path: no exposure + CSPM not enabled", which is a valid result.
- **Option B:** after up to 24 hours, expect an *internet-exposed Kubernetes pod running a container with high-severity vulnerabilities* path. Open it and record the entry point, the target and the recommended remediation.

---

## Part 6: Remediate and time the posture update (20 min + wait)

### 6.1 Workload fix: read-only root filesystem on `frontend`
Day 16 left `readOnlyRootFilesystem` unset on purpose. The frontend writes nothing to disk, so the fix is safe:

```bash
kubectl -n pathfinder patch deploy frontend --type=json \
  -p='[{"op":"add","path":"/spec/template/spec/containers/0/securityContext/readOnlyRootFilesystem","value":true}]'
kubectl -n pathfinder rollout status deploy/frontend
kubectl -n pathfinder logs deploy/frontend --tail=2           # api OK
FE=$(kubectl -n pathfinder get pod -l app=frontend -o jsonpath='{.items[0].metadata.name}')
kubectl -n pathfinder exec $FE -- sh -c 'touch /x' 2>&1 | tail -1   # Read-only file system
date -u +"frontend remediated at %H:%M UTC"
```

### 6.2 Namespace fix: harden `legacy`
```bash
cd ~/SC-500/IaC/day-18-defender-containers/k8s
envsubst '${ACR}' < legacy-workload-hardened.yaml | kubectl apply -f -
kubectl -n legacy rollout status deploy/legacy-batch
kubectl get ns legacy --show-labels | grep -o "enforce=restricted"
date -u +"legacy remediated at %H:%M UTC"
```
PSA does not evict pods that already run, so the namespace label alone is not enough. The Deployment had to be replaced with a compliant spec. Proof: the old ReplicaSet scales to 0 and the new pod runs as UID 10001.

### 6.3 Time the update
| Layer | When it reflects the fix | Your time |
|---|---|---|
| Kubernetes (pod spec) | Immediately | |
| Gatekeeper constraint violations (`kubectl get constraints`) | Next audit cycle, about 15 to 30 minutes | |
| Defender recommendation (Healthy) | Usually hours, up to 24 hours | |

Record all three. The gap between "fixed" and "shows as fixed" is why you **verify in the cluster** and use Defender for trend and coverage, not as the only real-time gate.

---

## Part 7: Compare the four control types

Fill in the last column from what you saw today.

| Control | When it acts | Can it stop a bad deploy? | Example today | Blind spot | Your observation |
|---|---|---|---|---|---|
| **Admission prevention** (PSA, Azure Policy/Gatekeeper `deny`, Defender **gated deployment**) | At `kubectl apply`, before the pod exists | **Yes** | Day 16 privileged pod `Forbidden` | Only checks the spec, not the image contents or runtime behaviour. Existing pods are not evicted. | |
| **Posture detection** (Defender recommendations, Gatekeeper `audit`) | Periodically after deploy | No (reports) | `legacy` root / no limits / writable FS | Delay of minutes to hours; needs someone to act | |
| **Registry vulnerability assessment** (agentless VA) | On push/import + daily rescan | Not by itself (gated deployment can use it to block) | `mdc-mock-0001` findings | Knows CVEs, not whether the image is exposed or running | |
| **Runtime threat detection** (Defender sensor) | While containers run | No (alerts; binary drift **blocking** can stop processes) | Simulation alerts | Sees behaviour after the fact; depends on the sensor running | |

**Conclusion for NCES (your words):** defence in depth: block what can be decided at admission, scan images before and after push, monitor posture continuously, and detect runtime behaviour. Defender for Containers covers the last three and adds gated deployment for the first; PSA and Azure Policy cover admission today.

---

## Part 8: Failure and coverage test matrix

| # | Test | Command / place | Expected | Actual |
|---|---|---|---|---|
| 1 | Plan on, trial recorded | 1.2 | `Standard`, trial days left | |
| 2 | Sensor pods healthy | 2.1 | `microsoft-defender-*` Running | |
| 3 | Policy add-on healthy | 2.2 | `azure-policy*`, `gatekeeper-*` Running | |
| 4 | Trusted access binding (agentless) | 2.3 | Binding from `Microsoft.Security` | |
| 5 | Registry VA covers the registry | 3.3 / 5.1 | `mdc-mock-0001` findings | |
| 6 | Runtime alerts from simulation | 5.3 | At least 3 distinct alerts | |
| 7 | Posture finding on `legacy` | 5.2 | Root / limits / read-only FS Unhealthy | |
| 8 | Remediation in cluster | 6.1, 6.2 | Read-only FS error; UID 10001; PSA label | |
| 9 | Remediation visible in Defender | 6.3 | Healthy, with time recorded | |
| 10 | Attack path | 5.5 | Option A: none (documented); Option B: path present | |
| 11 | Teardown leaves nothing billable | 9.4 | All checks empty | |

---

## Part 9: Export evidence and tear down Days 16 to 18

### 9.1 Export manifests and evidence (no secret values)
```bash
source ~/d18.env
mkdir -p ~/d18-export && cd ~/d18-export
kubectl get ns pathfinder legacy -o yaml > namespaces.yaml
kubectl -n pathfinder get deploy,svc,sa,networkpolicy,secretproviderclass -o yaml > pathfinder.yaml
kubectl get constraints -o yaml > gatekeeper-constraints.yaml 2>/dev/null
az aks show -g $RG_AKS -n $AKS -o json > aks.json
az security alert list -o json > defender-alerts.json 2>/dev/null
ls -la ~/d18-export
```
Download the folder with **Cloud Shell > Manage files > Download**, or keep it in your Cloud Shell storage.

### 9.2 Option B: remove the internet-facing mock chart first
```bash
helm uninstall dcspmcharts -n mdc-dcspm-demo; helm uninstall ingress-controller
kubectl delete ns mdc-dcspm-demo
```

### 9.3 Remove role assignments that would outlive the resource group
Two assignments live **outside** `rg-sc500-aks-cc` and would become "Identity not found" orphans:

```bash
source ~/d18.env
# a) Day 17: the API identity's role on the Day 10 secret
az role assignment delete --assignee $UAMI_PID --role "Key Vault Secrets User" --scope "$KV_ID/secrets/$SECRET"
# b) Day 16: the cluster control-plane identity's Network Contributor on snet-aks (or vnet-aks)
CP_PID=$(az aks show -g $RG_AKS -n $AKS --query identity.principalId -o tsv)
az role assignment list --assignee $CP_PID --all --query "[].{role:roleDefinitionName, scope:scope}" -o table
for s in $(az role assignment list --assignee $CP_PID --all --query "[?roleDefinitionName=='Network Contributor'].scope" -o tsv); do
  az role assignment delete --assignee $CP_PID --role "Network Contributor" --scope "$s"; done
```
Your own **AKS RBAC Cluster Admin** assignment is on the cluster and disappears with it.

### 9.4 Delete the resource group and prove everything is gone
```bash
NODE_RG=$(az aks show -g $RG_AKS -n $AKS --query nodeResourceGroup -o tsv); echo $NODE_RG
az group delete -n $RG_AKS --yes            # 10 to 15 minutes; deletes AKS, ACR, UAMI, PE, private DNS zone
az group exists -n $RG_AKS                  # false
az group exists -n $NODE_RG                 # false (deleted with the cluster)

# Nothing billable left behind
az disk list --query "[?contains(id, '$NODE_RG') || contains(name,'aks-')].name" -o tsv
az network public-ip list --query "[?contains(id, '$NODE_RG')].name" -o tsv
az network lb list --query "[?contains(id, '$NODE_RG')].name" -o tsv
az identity list --query "[?contains(name,'pathfinder-api') || contains(name,'aks-sc500')].name" -o tsv
az acr list --query "[?starts_with(name,'acrsc500')].name" -o tsv
# No orphaned role assignments on the subnet or the Day 10 vault
az role assignment list --scope $(az network vnet subnet show -g $RG_CORE --vnet-name $VNET_AKS -n $SNET_AKS --query id -o tsv) --query "[?principalName==''].{role:roleDefinitionName, id:principalId}" -o table
az role assignment list --scope $KV_ID --include-inherited false --query "[?principalName==''].{role:roleDefinitionName, id:principalId}" -o table
```
Every command after the two `false` lines should print **nothing** (except the vault list, which may show assignments that belong to Day 10/13 identities; any line with an empty name is an orphan to delete).

### 9.5 Restore what you changed elsewhere
- If you lowered or removed an outbound NSG rule on `nsg-aks` on Day 16 (pre-flight check 4), restore it now.
- `snet-aks-pe` (Day 17) is free. Keep it for later private endpoints or delete it: `az network vnet subnet delete -g $RG_CORE --vnet-name $VNET_AKS -n snet-aks-pe`.
- The Day 10 vault is still `publicNetworkAccess: Disabled` (Day 17 closed the exception). Double-check: `az keyvault show -n $KV --query properties.publicNetworkAccess -o tsv`.

### 9.6 The Defender plan stays on (decision)
Deleting the cluster does **not** disable the plan. With no clusters it bills nothing, and Day 20 reviews all workload plans. Record:

```bash
az security pricing show -n Containers --query "{tier:pricingTier, trialLeft:freeTrialRemainingTime}" -o tsv
```
- Trial end date: ________ (put it in your Day 30 teardown list).
- If your forecast needs it, turn it off now: **Defender plans > Containers > Off > Save**, or `az security pricing create -n Containers --tier free`.
- If you enabled the **Defender CSPM** trial for Option B, note its end date too (Day 19 continues with it).

### 9.7 End-of-day cost check
**Cost Management > Cost analysis**, group by **Resource group**, last 7 days. `rg-sc500-aks-cc` and its node RG should show Days 16 to 18 only, with a total around **US$5 to US$8**. Fill in the checkpoint block.

---

## Part 10: Bicep replay

Folder: [`IaC/day-18-defender-containers`](../../IaC/day-18-defender-containers)

```
main.bicep                     subscription scope: Microsoft.Security/pricings 'Containers' (Standard/Free) with
                               Registry access (ContainerRegistriesVulnerabilityAssessments), K8S API access
                               (AgentlessDiscoveryForKubernetes), Defender sensor (ContainerSensor), agentless VM scanning
main.bicepparam                planTier = 'Standard' (set 'Free' to switch off)
k8s/legacy-workload.yaml       the weak workload used as a findings generator
k8s/legacy-workload-hardened.yaml   its remediation
```
The sensor and the Azure Policy add-on are cluster settings, so they live in the Day 16 Bicep as switches (`enableDefenderSensor`, `defenderWorkspaceResourceId`, `enableAzurePolicy`).

**Replay (only if you are rebuilding the environment with Bicep; skip if you did the portal build and already tore down):**
```bash
source ~/d18.env
cd ~/SC-500/IaC/day-18-defender-containers
az deployment sub what-if -l $LOC -n d18-plan -f main.bicep -p main.bicepparam
az deployment sub create  -l $LOC -n d18-plan -f main.bicep -p main.bicepparam

# Day 16 replay cluster with the sensor and Azure Policy on
cd ~/SC-500/IaC/day-16-aks-baseline
az deployment sub create -l $LOC -n d16-bicep -f main.bicep -p main.bicepparam \
  -p enableDefenderSensor=true defenderWorkspaceResourceId=$LAW_ID enableAzurePolicy=true
az aks show -g rg-sc500-aks-bicep-cc -n aks-sc500-bicep-cc --query "{defender:securityProfile.defender.securityMonitoring.enabled, policy:addonProfiles.azurepolicy.enabled}" -o jsonc
```
**Teardown of the replay:** `az group delete -n rg-sc500-aks-bicep-cc --yes --no-wait`, purge the Day 17 lab vault (see Day 17 Part 12), and switch the plan off when you no longer need it:
`az deployment sub create -l $LOC -n d18-plan -f main.bicep -p planTier=Free`.

---

## Part 11: Production notes

**Rollout**
- Enable Defender for Containers **at subscription or management-group level through Azure Policy** ("Configure Microsoft Defender for Containers to be enabled", plus the sensor and Azure Policy add-on auto-provisioning policies), so new clusters are covered without anyone remembering.
- Send sensor data to the **central security workspace** (the Sentinel workspace on Day 28) and connect Defender for Cloud alerts to Sentinel with the Defender XDR connector.
- Make sure private registries **allow trusted Microsoft services** (Premium ACR networking), otherwise registry VA silently stops.

**Prevention, not only detection**
- **Gated deployment**: block or audit deployments whose images violate a vulnerability policy (for example any Critical with a fix available). Start in audit, move to deny per namespace.
- **Azure Policy for AKS in `deny` mode** for the Kubernetes baseline initiative (no privileged, no root, limits required, allowed registries only = your ACR). Today's Gatekeeper ran the Defender-assigned policies in `audit`.
- **Binary drift**: start with detection, then blocking for immutable workloads (nothing should execute that was not in the image).

**Operations**
- Triage by **risk**, not by count: attack paths and Cloud Security Explorer (Defender CSPM) show which vulnerable images are actually **running and exposed**. Fix those first.
- Rebuild images on base-image updates (ACR Tasks base-image triggers or your CI) and redeploy by digest. Scanning without a rebuild pipeline only produces backlog.
- Define SLAs: Critical 7 days, High 30 days. Track with the Defender workbook or Sentinel.
- Budget: Defender for Containers bills per vCore of **running** nodes per hour. Autoscaled or stopped clusters cost less; right-size node pools.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| No `microsoft-defender-*` pods | Auto-provisioning still pending | 2.1 `az aks update --enable-defender` |
| Sensor pods `Pending` | Not enough memory on the node | `kubectl describe pod`; this is why Day 16 chose an 8 GiB node. Scale to 2 nodes for the day if needed (about US$0.10/hr more). |
| `--enable-defender` error about the workspace | Wrong workspace ID or region policy | `echo $LAW_ID`; or omit `--defender-config` to use the default workspace (then delete that default workspace in teardown if it was created only for this) |
| No registry findings after hours | Plan saved without **Registry access**, or images not pushed/pulled recently | Part 1 settings; re-import or pull the image (3.2 cadence) |
| No alerts after the simulation | Sensor not running when the tool ran, or still within the 1-hour window | Check 2.1, wait, re-run one scenario |
| Simulation tool fails on Helm | Helm missing or kubeconfig not converted | `helm version`; `kubelogin convert-kubeconfig -l azurecli` |
| Cloud Security Explorer template is locked | Needs Defender CSPM | Record it; Day 19 enables CSPM |
| `az group delete` stuck | Private endpoint or LB dependency still deleting | Wait; re-run `az group delete`; check the node RG |
| Orphan "Identity not found" assignment remains | 9.3 skipped | Delete it from **IAM > Role assignments** on the subnet or the vault |

---

## Evidence checklist

Copy [`templates/evidence-log.md`](../../templates/evidence-log.md) to `labs/completed/day-18.md` and attach:

- [ ] Cost checkpoint at start and end
- [ ] Plan page (Containers: On, components) + `az security pricing show` with trial days left and the trial end date
- [ ] Sensor + policy pods Running; `securityProfile.defender`; trusted access binding
- [ ] Inventory showing the cluster covered
- [ ] Scan cadence table (3.2) + `mdc-mock-0001` findings
- [ ] Posture findings for `legacy` and `pathfinder`
- [ ] Two alert details (name, severity, MITRE tactic, entities)
- [ ] Cloud Security Explorer result (or "requires CSPM")
- [ ] Attack path (Option B) or documented absence (Option A)
- [ ] Remediation timestamps (pod / Gatekeeper / Defender)
- [ ] Comparison table (Part 7)
- [ ] Safety statement
- [ ] Teardown outputs (all empty) and the Defender plan decision

Redact tenant/subscription IDs, object IDs and public IPs.

---

## Sources

- [Defender for Containers overview](https://learn.microsoft.com/azure/defender-for-cloud/defender-for-containers-introduction) · [Enable Defender for Containers on AKS](https://learn.microsoft.com/azure/defender-for-cloud/defender-for-containers-azure-overview) · [Verify deployment](https://learn.microsoft.com/azure/defender-for-cloud/defender-for-containers-verify-deployment)
- [Agentless vulnerability assessment for Azure (scan cadence)](https://learn.microsoft.com/azure/defender-for-cloud/agentless-vulnerability-assessment-azure)
- [Alerts for containers and the Kubernetes alerts simulation tool](https://learn.microsoft.com/azure/defender-for-cloud/alerts-containers) · [Simulation tool repository](https://github.com/microsoft/Defender-for-Cloud-Attack-Simulation)
- [Test attack paths and Cloud Security Explorer with a mock vulnerable container image](https://learn.microsoft.com/azure/defender-for-cloud/how-to-test-attack-path-and-security-explorer-with-vulnerable-container-image)
- [Kubernetes data plane hardening (Azure Policy)](https://learn.microsoft.com/azure/defender-for-cloud/kubernetes-workload-protections) · [Binary drift protection](https://learn.microsoft.com/azure/defender-for-cloud/binary-drift-detection)
- [Pricings REST API (Containers extensions)](https://learn.microsoft.com/rest/api/defenderforcloud/pricings/update) · [Defender for Cloud pricing](https://azure.microsoft.com/pricing/details/defender-for-cloud/)
- [AKS trusted access](https://learn.microsoft.com/azure/aks/trusted-access-feature) · [Azure Policy add-on for AKS](https://learn.microsoft.com/azure/governance/policy/concepts/policy-for-kubernetes)
