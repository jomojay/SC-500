# Day 12 Guided Lab: Enterprise network controls (VNet Manager, Azure Firewall, VPN, Virtual WAN, Private Access, Private Link)

> Companion to [`labs/day-12-enterprise-network-controls.md`](../day-12-enterprise-network-controls.md). Every objective in that lab is covered here as click-by-click portal steps, verification commands, a Bicep replay and a teardown.
> Checked against Microsoft Learn and the Azure retail price API on **2026-12-05**. Portal labels drift over time. If a label differs, search the blade for the setting name used here.

> **You have already completed Day 12.** Use this guide as a reference, or to redo the lab. Your Day 6 networks (`vnet-hub`, `vnet-app`, `vnet-aks`, NSGs and the two `rt-future-inspection-*` route tables in `rg-sc500-core-cc`) already exist. Nothing here deletes them. The only things you create and delete in the same session are the **paid burst items**: Azure Firewall, its two public IPs, the test container, and (optionally) the VNet Manager *deployment*. Re-running the Firewall burst is **optional**, with a hard cap of **US$2**.

| | |
|---|---|
| **Time** | About 2.5 hours (Firewall window **90 minutes or less**) |
| **Region** | Canada Central (`canadacentral`) |
| **Estimated cost** | **About US$0.80**, plan on **US$1**, hard cap **US$2** (details in [Budget](#budget-and-cost-estimate)) |
| **Biggest risks** | (1) Leaving **Azure Firewall Basic** running: about **US$9.70/day** with its IPs. (2) Leaving a **VNet Manager security admin configuration deployed**: AVNM bills per managed VNet per hour *only while a configuration is deployed*, so a forgotten deployment quietly costs money every day. [Part 0.3](#03-state-check-what-is-still-running-from-your-first-run) checks both. |

---

## Contents

0. [Prep and state check (15 min)](#part-0-prep-and-state-check-15-min)
1. [Virtual Network Manager security admin rules (35 min)](#part-1-virtual-network-manager-security-admin-rules-35-min)
2. [**Azure Firewall Basic burst (timed, 90 min max)**](#part-2-azure-firewall-basic-burst-timed-90-min-max)
3. [Architecture stations: VPN Gateway, Virtual WAN, Entra Private Access, Private Link Service (40 min)](#part-3-architecture-stations-40-min)
4. [Failure test matrix](#part-4-failure-test-matrix)
5. [Teardown and cost check](#part-5-teardown-and-cost-check)
6. [Bicep replay](#part-6-bicep-replay)
7. [Production notes](#part-7-production-notes)
8. [Troubleshooting](#troubleshooting) and [evidence checklist](#evidence-checklist)

---

## Objective map

| Lab objective (from `day-12-enterprise-network-controls.md`) | Where it is done | Evidence |
|---|---|---|
| **A1** Create a VNet Manager scoped to the subscription, after checking the estimate | 0.3, 1.1 | Manager overview, pricing note |
| **A2** Network group with the app and AKS VNets | 1.2 | Static members list |
| **A3** Security admin config denying inbound management ports from the internet | 1.3 | Rule settings screenshot |
| **A4** Deploy, compare with NSGs, explain why admin rules are evaluated first | 1.4 to 1.6 | `list-effective-security-admin-rule` output, comparison table |
| **B1** Check the live Firewall hourly estimate first | Budget, 2.1 | Review + create price |
| **B2** Lowest suitable nonproduction SKU in `AzureFirewallSubnet` with one public IP | 2.2, 2.6 | Firewall overview (Basic, private IP) |
| **B3** Network rule, application rule, threat intelligence, diagnostics, route from a test subnet | 2.4, 2.5, 2.7, 2.9 | Policy rules, TI mode, diagnostic setting, route table |
| **B4** Test allowed and denied destinations, inspect logs | 2.8, 2.10, 2.11 | Container log before/after, KQL rows |
| **B5** Remove route, delete Firewall and public IP, prove deletion | 2.12 | Empty `az resource list` output, times |
| **C** Four architecture designs (VPN, Virtual WAN, Private Access, Private Link) with portal validation and live estimates | Part 3 | Four design records |
| Decision summary | 3.5 | Decision record |

---

## Budget and cost estimate

**Why Firewall Basic?** It is the lowest SKU that meets every Part B objective (network rules, FQDN application rules, threat intelligence, Azure Monitor logs) at under a third of the Standard price. Its one gap: **threat intelligence is Alert only on Basic** (it cannot deny). Alert-and-deny needs Standard (US$1.25/hr + capacity units). You document that gap rather than pay 3x to see it.

Prices from the Azure retail price API, Canada Central, USD, 2026-12-05:

| Item | Price | Lab usage | Estimate |
|---|---|---|---:|
| Azure Firewall **Basic** deployment | US$0.395/hr | 1.5 h | US$0.59 |
| Firewall Basic data processed | US$0.065/GB | well under 0.1 GB | < US$0.01 |
| 2 x Standard public IP (data + mandatory management IP) | US$0.005/hr each | 1.5 h | US$0.02 |
| ACI test client, 1 vCPU / 1 GiB Linux | about US$0.055/hr | 1.5 h | US$0.09 |
| Firewall Policy (one or zero firewalls attached) | free | kept | US$0 |
| Virtual Network Manager | billed per managed VNet-hour **only while a configuration is deployed**. The public pricing page did not render a rate on 2026-12-05, so read it in the [pricing calculator](https://azure.microsoft.com/pricing/calculator/) before 1.4. Plan on **up to US$0.10/hr** for 2 VNets. | 1 h deployed | up to US$0.10 |
| Log Analytics (`law-sc500-sec-cc`, 0.2 GB/day cap) | 5 GB/month free | < 5 MB | US$0 |
| VPN Gateway, Virtual WAN hub, Load Balancer, Private Access | **not deployed** (validation only) | | US$0 |
| **Total** | | | **about US$0.80 (cap US$2)** |

**Rules for this lab**

1. Do Part 1 and the free prep in Part 2 (2.2 to 2.5) first. Start the Firewall only when the policy, subnet and workspace are ready.
2. Write down the time you click **Create** on the Firewall. Set a timer for **75 minutes**. At 90 minutes, delete it whatever state the tests are in.
3. Delete the Firewall and both public IPs **before** writing up evidence.
4. Run the [cost checkpoint](../../docs/cost-control.md#daily-cost-checkpoint) at the start and end.

---

## Architecture you will build

```mermaid
flowchart LR
    subgraph AVNM["avnm-sc500-cc (scope: subscription)"]
      SAC["sac-sc500-baseline<br/>Deny TCP 22,3389 from Internet<br/>(evaluated before NSGs)"]
    end
    subgraph HUB["vnet-hub 10.20.0.0/16"]
      AFW["afw-sc500-hub (Basic)<br/>AzureFirewallSubnet 10.20.0.0/26<br/>private IP 10.20.0.4"]
      MGMT["AzureFirewallManagementSubnet<br/>10.20.0.64/26 (Microsoft-only traffic)"]
    end
    subgraph APP["vnet-app 10.21.0.0/16"]
      ACI["aci-sc500-fwtest<br/>snet-fwtest 10.21.6.0/27<br/>rt-future-inspection-app: 0.0.0.0/0 -> 10.20.0.4"]
    end
    AKS["vnet-aks 10.22.0.0/16"]
    ACI -->|"peering (forwarded traffic)"| AFW
    AFW -->|"SNAT to pip-afw-sc500-hub"| NET(("Internet"))
    AFW -.->|"AZFW* resource-specific logs"| LAW["law-sc500-sec-cc"]
    SAC -.->|"network group ng-sc500-spokes"| APP
    SAC -.-> AKS
```

---

## Part 0: Prep and state check (15 min)

### 0.1 Cost checkpoint
Open **Cost Management > Cost analysis**, set **Group by: Resource**, range **Last 30 days**, and fill in the checkpoint block in your evidence log. Look specifically for **Azure Firewall**, **Virtual Network Manager** and **public IP** lines from your first Day 12 run.

### 0.2 Cloud Shell variables
Open **Cloud Shell (Bash)**. Save the variables to a file because Cloud Shell forgets them when it times out:

```bash
cat > ~/d12.env <<'EOF'
export LOC=canadacentral
export RG_CORE=rg-sc500-core-cc
export RG_SEC=rg-sc500-sec-cc
export HUB=vnet-hub
export APP_VNET=vnet-app
export AKS_VNET=vnet-aks
export AVNM=avnm-sc500-cc            # change if your first-run manager has another name
export NG=ng-sc500-spokes
export SAC=sac-sc500-baseline
export AFW=afw-sc500-hub
export AFWP=afwp-sc500-hub
export PIP=pip-afw-sc500-hub
export PIP_MGMT=pip-afw-sc500-hub-mgmt
export TEST_SUBNET=snet-fwtest
export TEST_PREFIX=10.21.6.0/27
export RT=rt-future-inspection-app
export ACI=aci-sc500-fwtest
export LAW=law-sc500-sec-cc
EOF
source ~/d12.env      # run again every time Cloud Shell restarts
az config set extension.use_dynamic_install=yes_without_prompt   # VNet Manager commands live in an extension
```

### 0.3 State check: what is still running from your first run?
```bash
source ~/d12.env
# Any firewall or public IP still billing?
az resource list --resource-type Microsoft.Network/azureFirewalls --query "[].{name:name,rg:resourceGroup}" -o table
az network public-ip list --query "[].{name:name,rg:resourceGroup,ip:ipAddress,attachedTo:ipConfiguration.id}" -o table

# VNet Manager: does one exist, and is a security admin configuration DEPLOYED (= billing)?
az network manager list --query "[].{name:name,rg:resourceGroup,features:networkManagerScopeAccesses}" -o table
az network manager list-deploy-status -g $RG_CORE -n $AVNM --regions $LOC --deployment-types SecurityAdmin \
  --query "value[].{region:region,status:deploymentStatus,configs:configurationIds}" -o json

# Any route still steering a spoke at a firewall that no longer exists?
for rt in rt-future-inspection-app rt-future-inspection-aks; do
  echo "== $rt"; az network route-table show -g $RG_CORE -n $rt --query "{routes:routes[].{name:name,prefix:addressPrefix,nextHop:nextHopIpAddress},subnets:subnets[].id}" -o json
done

# Hub subnets (is AzureFirewallManagementSubnet already there?)
az network vnet subnet list -g $RG_CORE --vnet-name $HUB --query "[].{name:name,prefix:addressPrefix}" -o table
```

**What you want to see:**

| Check | Good | If not |
|---|---|---|
| Firewalls | empty | Delete it now (Part 5 commands). It is about US$9.70/day. |
| Public IPs | none called `*afw*` | Delete unattached ones you created on Day 12. |
| AVNM list | your manager, or empty | If empty, Part 1 creates it. If it exists under another name, set `AVNM` in `~/d12.env` and **reuse it**. Azure refuses a second manager with security admin on the same subscription scope. |
| Deploy status | empty, or a deployment you intend to keep | A deployment from your first run has been billing since then. Decide in [1.6](#16-decide-keep-the-deployment-or-remove-it). |
| Route tables | no routes, no subnets | A leftover `0.0.0.0/0` route to a deleted firewall black-holes that subnet's internet traffic. Remove it (Part 5). |

---

## Part 1: Virtual Network Manager security admin rules (35 min)

### 1.0 How security admin rules fit (2-minute read)

| | Security admin rules (AVNM) | NSG rules |
|---|---|---|
| Owner | Central network or security team | Application team |
| Applies to | Every VNet in a network group, across subscriptions | One subnet or NIC |
| Order | **Evaluated first** | Evaluated after admin rules |
| Actions | **Deny** (stop, NSG never sees it), **Always allow** (allow, NSG cannot block it), **Allow** (pass on to NSGs) | Allow / Deny |
| New VNets | Covered automatically when they join the group | Someone has to remember to attach an NSG |

That order is the point of the lab: an app team that adds `Allow 22 from Internet` to its NSG still cannot open SSH, because the central **Deny** is evaluated first and is terminating. Admin rules do **not** apply inside subnets that hold Azure Firewall, Bastion, VPN or ExpressRoute gateways, Route Server, Virtual WAN, or (usually) Application Gateway. By default they also skip whole VNets that contain SQL Managed Instance or Databricks.

### 1.1 Create the network manager (skip if 0.3 found one)
**Portal search: Network managers > + Create**

| Tab | Field | Value |
|---|---|---|
| Basics | Resource group | `rg-sc500-core-cc` |
| | Name | `avnm-sc500-cc` |
| | Region | **Canada Central** (this is only where the manager object lives; it can manage VNets in any region) |
| | Description | `SC-500 central security admin rules` |
| | Features | Tick **Security admin** only. Leave Connectivity, User-defined routing and IP address management off. |
| Management scope | + Add | Your lab **subscription** |

**Review + create > Create.** Creating the manager costs nothing. Billing starts only when you deploy a configuration (1.4).

### 1.2 Network group with the app and AKS spokes
**avnm-sc500-cc > Settings > Network groups > + Create**

- Name `ng-sc500-spokes`, Description `Day 6 spokes`, **Member type: Virtual network** > **Create**.
- Open `ng-sc500-spokes` > **Static members** (or **Add virtual networks**) > tick `vnet-app` and `vnet-aks` > **Add**.

Leave `vnet-hub` out on purpose. The hub holds Firewall and Bastion subnets, which ignore admin rules anyway, and the original objective names the app and AKS VNets.

```bash
source ~/d12.env
az network manager group static-member list -g $RG_CORE --network-manager-name $AVNM --network-group-name $NG \
  --query "[].properties.resourceId" -o tsv     # expect vnet-app and vnet-aks
```

### 1.3 Security admin configuration: deny management ports from the internet
**avnm-sc500-cc > Settings > Configurations > + Create > Security admin configuration**

1. **Basics:** Name `sac-sc500-baseline`, Description `Deny SSH/RDP from internet before NSGs`. **Deployment option for NIP virtual networks: None** (do not push Deny rules into SQL MI / Databricks VNets).
2. **Rule collections > + Add:** Name `rc-deny-mgmt-internet`, **Target network groups:** `ng-sc500-spokes`.
3. Inside the collection, **+ Add** a rule:

| Field | Value |
|---|---|
| Name | `deny-ssh-rdp-from-internet` |
| Description | `No SSH/RDP from the internet, whatever the NSGs say` |
| Priority | `100` |
| Action | **Deny** |
| Direction | **Inbound** |
| Protocol | **TCP** |
| Source type / Source IP addresses or service tag | **Service tag** / `Internet` |
| Source port | `*` |
| Destination type / Destination | **IP address** / `*` |
| Destination port | `22, 3389` |

4. **Add > Add > Review + create > Create.** The configuration exists but enforces nothing yet.

### 1.4 Deploy the configuration (AVNM billing clock starts)
Write down the time. **avnm-sc500-cc > Settings > Deployments > Deploy configurations** (or select the configuration > **Deploy**):

- **Include security admin configurations in your goal state:** tick, select `sac-sc500-baseline`.
- **Target regions:** **Canada Central** (the region of the *VNets*).
- **Next > Deploy.** Status moves from *Deploying* to *Succeeded* in a minute or two. VNets receive rules with a short delay (eventual consistency).

### 1.5 Verify, then compare with NSGs
**Portal:** **Virtual networks > vnet-app > Settings > Network manager > Security admin configurations.** You should see `sac-sc500-baseline` and the rule.

```bash
source ~/d12.env
az network manager list-deploy-status -g $RG_CORE -n $AVNM --regions $LOC --deployment-types SecurityAdmin \
  --query "value[].{status:deploymentStatus,configs:configurationIds}" -o json      # Succeeded
for v in $APP_VNET $AKS_VNET $HUB; do
  echo "== $v"
  az network manager list-effective-security-admin-rule -g $RG_CORE --vnet-name $v \
    --query "value[].{rule:name,access:access,dir:direction,ports:destinationPortRanges,src:sources[0].addressPrefix,prio:priority}" -o table
done
```

Expected: `deny-ssh-rdp-from-internet | Deny | Inbound | [22, 3389] | Internet | 100` on `vnet-app` and `vnet-aks`. **Nothing** on `vnet-hub` (not in the group). That empty hub result is your proof that scope is controlled by group membership.

**The NSG comparison (the misconfiguration test).** Simulate an app team mistake:

1. **Network security groups > nsg-app > Inbound security rules > + Add:** Source **Service Tag `Internet`**, Destination **Any**, Service **SSH**, Action **Allow**, Priority `110`, Name `TEMP-allow-ssh-internet` > **Add**.
2. Look at it side by side with the admin rule. The NSG says *Allow*. The admin rule says *Deny* and is evaluated first and is terminating, so SSH from the internet to anything in `snet-app` stays blocked. If you have Defender for Cloud open, the recommendation about management ports open to the internet may also flag this rule.
3. **Delete `TEMP-allow-ssh-internet` now.** Do not leave a deliberate misconfiguration behind, even one that the admin rule neutralises.

> **Why there is no packet test here:** there is no VM in `vnet-app` today, and Network Watcher IP flow verify needs a VM NIC. This guide does not claim a connectivity test it did not run. The evidence is the effective admin rule listing plus the documented evaluation order. Day 14 creates a VM in `vnet-app`. If the configuration is still deployed then, you can run IP flow verify for TCP 22 from an internet address against it as a bonus.

Fill this table into your evidence:

| Traffic (inbound to `vnet-app`) | Admin rule | NSG `nsg-app` | Result | Why |
|---|---|---|---|---|
| TCP 22 from Internet | Deny (prio 100) | TEMP Allow (prio 110) | **Denied** | Admin Deny is evaluated first and stops evaluation |
| TCP 443 from Internet | no match | default `DenyAllInBound` | Denied | Falls through to the NSG |
| TCP 443 from `asg-web` to `asg-api` | no match | Day 7 allow rule | Allowed | Admin rules only cover what they match |
| TCP 22 from the hub (`10.20.0.0/16`) | no match (source is `VirtualNetwork`, not `Internet`) | NSG decides | NSG decides | Bastion/jump traffic from inside is still governed by NSGs and JIT |

### 1.6 Decide: keep the deployment, or remove it
The deployment bills per managed VNet-hour (2 VNets here) for as long as it stays deployed. None of Days 13 to 30 depends on it. There is also a practical side effect: **admin Deny beats NSG and JIT Allow rules**, so while it is deployed, an SSH path from an internet source into `vnet-app` (for example a Day 14 JIT request from "My IP") is blocked.

**Recommended:** capture the evidence, then **remove the deployment but keep the objects** (manager, group, configuration are free and can be redeployed in two minutes):

**avnm-sc500-cc > Deployments > Deploy configurations** > **Security admin**: choose **None - Remove existing security admin configurations**, Target region **Canada Central** > **Next > Deploy**.

```bash
# CLI alternative: commit with no configuration IDs (= "None" goal state). If the CLI rejects it, use the portal path above.
az network manager post-commit -g $RG_CORE -n $AVNM --commit-type SecurityAdmin --target-locations $LOC
az network manager list-deploy-status -g $RG_CORE -n $AVNM --regions $LOC --deployment-types SecurityAdmin -o json   # empty, or no configs
```

Write down the time. That closes the AVNM clock.

---

## Part 2: Azure Firewall Basic burst (timed, 90 min max)

### 2.0 What you will prove
A container in a test subnet of the app spoke prints, every 30 seconds, its **egress IP** and an **HTTP code** for six destinations. You start it **before** the route exists (baseline), then add `0.0.0.0/0 -> firewall`, and the same lines change: the egress IP becomes the firewall's public IP, allowed destinations still answer, everything else is denied, and every decision appears in the firewall logs.

| Test line | Destination | Rule that decides | Before route | After route |
|---|---|---|---|---|
| `egress IP` | `https://api.ipify.org` | app rule `allow-egress-ip-check` | some Azure IP | **= `pip-afw-sc500-hub`** |
| `net-allow-1.1.1.1` | `http://1.1.1.1` (TCP 80) | network rule `allow-cloudflare-http` | 301 | **301** |
| `no-rule-1.0.0.1` | `http://1.0.0.1` | none (default deny) | 301 | **470** (or 000) |
| `app-allow-learn` | `https://learn.microsoft.com/en-us/` | app rule `allow-learn` | 200 | **200** |
| `app-deny-example-http` | `http://www.example.com` | none (default deny) | 200 | **470** |
| `app-deny-bing-https` | `https://www.bing.com` | none (default deny) | 200 | **000** (TLS reset) |
| `ti-test-domain` | Microsoft's TI test FQDN, pinned to a dummy IP | threat intelligence, then app rule `allow-ti-test` | 000 | 000 or 5xx, **plus an alert in `AZFWThreatIntel`** |

How to read codes: **2xx/3xx** = the site answered. **470** = the firewall denied a plain-HTTP request and said so. **000** = no HTTP answer (for HTTPS the firewall resets the TLS handshake because it never decrypts). `1.1.1.1` vs `1.0.0.1` is deliberate: same provider and same port, one IP allowed, so the difference can only be the firewall.

### 2.1 Check the live price (before anything)
Firewall Basic in Canada Central: **US$0.395/hour** plus US$0.065/GB on 2026-12-05. You will see the portal estimate on **Review + create** in 2.6. Record both in your evidence. Abort if the estimate is materially higher.

### 2.2 Hub: management subnet for Firewall Basic (free, keep it)
Firewall Basic **always** has a management NIC. It needs a subnet named exactly `AzureFirewallManagementSubnet` (/26 minimum) and a second public IP that carries only Microsoft management traffic.

**Virtual networks > vnet-hub > Settings > Subnets.** If 0.3 already listed `AzureFirewallManagementSubnet`, skip. Otherwise **+ Subnet**:
- **Subnet purpose: Firewall Management (forced tunneling)** (or name it `AzureFirewallManagementSubnet` manually)
- Starting address `10.20.0.64`, size **/26** (`10.20.0.64 - 10.20.0.127`, free space right after `AzureFirewallSubnet 10.20.0.0/26`)
- No NSG, no route table > **Add**

> **IaC drift warning.** `IaC/networking-foundations` declares subnets *inline*. Re-running that Day 6 deployment would try to remove subnets you added in the portal (and fail on any that are in use). Add new subnets to the Bicep before you ever re-run it.

### 2.3 App spoke: test subnet for the container (free while empty)
**Virtual networks > vnet-app > Settings > Subnets > + Subnet**

| Field | Value |
|---|---|
| Name | `snet-fwtest` |
| Starting address / size | `10.21.6.0` / **/27** (free: Day 13 uses `10.21.4.0/24`, Day 14 `10.21.5.0/24`) |
| Enable private subnet (no default outbound access) | **Unticked** for this lab, so the "before route" baseline can reach the internet. Production keeps it ticked (see Part 7). |
| Network security group / Route table | None / None (the route is added in 2.9, after the container is running) |
| Subnet delegation | `Microsoft.ContainerInstance/containerGroups` |

**Save.**

### 2.4 Firewall Policy and rules (free, no clock yet)
**Portal search: Firewall Policies > + Create**

- **Basics:** Resource group `rg-sc500-core-cc`, Name `afwp-sc500-hub`, Region **Canada Central**, **Policy tier: Basic**, Parent policy **None**.
- **Threat intelligence** tab (if shown): mode **Alert**. Basic offers nothing else; that is the gap you record.
- **Review + create > Create.**

Open `afwp-sc500-hub`:

**Settings > Network rules > + Add a rule collection**

| Field | Value |
|---|---|
| Name / Type / Priority / Action | `net-allow` / Network / `200` / **Allow** |
| Rule collection group | `DefaultNetworkRuleCollectionGroup` |
| Rule | Name `allow-cloudflare-http`, Source type **IP Address**, Source `10.21.6.0/27`, Protocol **TCP**, Destination ports `80`, Destination type **IP Address**, Destination `1.1.1.1` |

**Settings > Application rules > + Add a rule collection**

| Field | Value |
|---|---|
| Name / Type / Priority / Action | `app-allow` / Application / `300` / **Allow** |
| Rule collection group | `DefaultApplicationRuleCollectionGroup` |
| Rule 1 | `allow-learn`, Source `10.21.6.0/27`, Protocol `https:443`, Destination type **FQDN**, `learn.microsoft.com` |
| Rule 2 | `allow-egress-ip-check`, Source `10.21.6.0/27`, `https:443`, FQDN `api.ipify.org` |
| Rule 3 | `allow-ti-test`, Source `10.21.6.0/27`, `http:80`, FQDN `testmaliciousdomain.eastus.cloudapp.azure.com` (Microsoft's documented threat-intel test name) |

**Processing order to remember (exam favourite):** threat intelligence first, then DNAT, then **all network rules, then application rules**, regardless of collection priorities. A broad network rule such as "allow TCP 443 to Any" silently bypasses every application rule. That is why the network rule here is a single IP and port.

### 2.5 Security workspace for logs (free)
```bash
source ~/d12.env
az monitor log-analytics workspace show -g $RG_SEC -n $LAW --query "{id:id,cap:workspaceCapping.dailyQuotaGb}" -o json
```
If it does not exist yet (Day 13 normally creates it), create it now exactly as Day 13 step 0.3 describes: `rg-sc500-sec-cc`, `law-sc500-sec-cc`, Canada Central, **Daily cap 0.2 GB**. Day 13 and Day 28 then reuse it.

### 2.6 Create the Firewall (start the clock)
**Portal search: Firewalls > + Create**

| Field | Value |
|---|---|
| Resource group | `rg-sc500-core-cc` (the firewall must sit in the same resource group as `vnet-hub`) |
| Name | `afw-sc500-hub` |
| Region / Availability zone | **Canada Central** / **None** |
| Firewall SKU | **Basic** |
| Firewall management | **Use a Firewall Policy to manage this firewall** |
| Firewall policy | `afwp-sc500-hub` |
| Choose a virtual network | **Use existing** > `vnet-hub` (`AzureFirewallSubnet` and `AzureFirewallManagementSubnet` are picked up automatically) |
| Public IP address | **Add new** > `pip-afw-sc500-hub` |
| Management public IP address | **Add new** > `pip-afw-sc500-hub-mgmt` |
| Enable Firewall Management NIC | already on and locked for Basic |

**Review + create:** record the **estimated price**. Then **Create**, and **write down the time**. Deployment takes about 10 to 15 minutes. Do 2.8 while you wait.

When it finishes: **afw-sc500-hub > Overview**, note **Firewall private IP** (expected `10.20.0.4`, the first usable address in the subnet) and the public IP.

```bash
source ~/d12.env
FW_IP=$(az resource show -g $RG_CORE -n $AFW --resource-type Microsoft.Network/azureFirewalls --query "properties.ipConfigurations[0].properties.privateIPAddress" -o tsv)
FW_PIP=$(az network public-ip show -g $RG_CORE -n $PIP --query ipAddress -o tsv)
echo "private=$FW_IP public=$FW_PIP"; echo "export FW_IP=$FW_IP FW_PIP=$FW_PIP" >> ~/d12.env
```

### 2.7 Diagnostics to the security workspace (before any test)
**afw-sc500-hub > Monitoring > Diagnostic settings > + Add diagnostic setting**

- Name `to-law-sc500-sec`
- Logs: **Azure Firewall Network Rule**, **Azure Firewall Application Rule**, **Azure Firewall Threat Intelligence**, **Azure Firewall Nat Rule** (leave the legacy "Azure Firewall … (Legacy Azure Diagnostics)" categories off)
- **Send to Log Analytics workspace:** `law-sc500-sec-cc`, **Destination table: Resource specific**
- **Save**

Resource-specific tables (`AZFWNetworkRule`, `AZFWApplicationRule`, `AZFWThreatIntel`) are typed, cheaper to query and what Sentinel content expects.

### 2.8 Start the test client (baseline, before the route)
Run this while the firewall deploys. The container lives in `snet-fwtest` with a private IP only. `restart-policy Never` plus a forever loop means it just keeps printing until you delete it.

```bash
source ~/d12.env
T='t(){ printf "%s %-24s %s\n" "$(date -u +%T)" "$1" "$(curl -s -o /dev/null -m 8 -w %{http_code} "${@:3}" "$2")"; }; while true; do echo "--- egress IP: $(curl -s -m 8 https://api.ipify.org)"; t net-allow-1.1.1.1 http://1.1.1.1; t no-rule-1.0.0.1 http://1.0.0.1; t app-allow-learn https://learn.microsoft.com/en-us/; t app-deny-example-http http://www.example.com; t app-deny-bing-https https://www.bing.com; t ti-test-domain http://testmaliciousdomain.eastus.cloudapp.azure.com --resolve testmaliciousdomain.eastus.cloudapp.azure.com:80:1.2.3.4; sleep 30; done'

az container create -g $RG_CORE -n $ACI --image mcr.microsoft.com/azure-cli:latest --os-type Linux \
  --cpu 1 --memory 1 --restart-policy Never \
  --vnet $(az network vnet show -g $RG_CORE -n $APP_VNET --query id -o tsv) --subnet $TEST_SUBNET \
  --command-line "/bin/bash -c '$T'"

sleep 90; az container logs -g $RG_CORE -n $ACI | tail -8
```

Baseline should look like the **Before route** column in 2.0 (egress IP = some Azure address, most codes 200/301, TI line 000 because `1.2.3.4` does not answer). Save it as evidence.

> **Portal alternative:** **Container instances > + Create**, image source *Other registry* `mcr.microsoft.com/azure-cli:latest`, OS Linux, size 1 vCPU / 1 GiB; **Networking: Private**, `vnet-app` / `snet-fwtest`; **Advanced: Restart policy Never**, **Command override** `["/bin/bash","-c","<paste the text of $T>"]`. The CLI is used here only because pasting the loop into the JSON box by hand is error-prone.

### 2.9 Route the test subnet through the firewall
Only after the firewall shows **Succeeded** and you know `FW_IP`.

**Route tables > rt-future-inspection-app** (the Day 6 table, which exists for exactly this purpose):

1. **Settings > Routes > + Add:** Route name `default-via-afw`, Destination type **IP Addresses**, Destination `0.0.0.0/0`, Next hop type **Virtual appliance**, Next hop address `10.20.0.4` (your `FW_IP`) > **Add**.
2. **Settings > Subnets > + Associate:** Virtual network `vnet-app`, Subnet **`snet-fwtest` only** > **OK**.

Do **not** associate `snet-app`, `snet-private-endpoints` or Day 13's `snet-appgw`. A `0.0.0.0/0` UDR to a firewall is not supported on a public Application Gateway subnet.

```bash
source ~/d12.env
az network route-table show -g $RG_CORE -n $RT --query "{routes:routes[].{n:name,p:addressPrefix,hop:nextHopIpAddress},subnets:subnets[].id}" -o json
az network vnet peering show -g $RG_CORE --vnet-name $HUB -n hub-to-app --query "{state:peeringState,fwd:allowForwardedTraffic}" -o table   # Connected / True
```

### 2.10 Read the results
Wait 60 to 90 seconds, then:

```bash
az container logs -g $RG_CORE -n $ACI | tail -16
echo "firewall public IP: $FW_PIP"
```

Compare with the **After route** column in 2.0. The single most convincing line is `egress IP` = `FW_PIP`: every packet from that subnet now leaves through the firewall. Save the before and after blocks next to each other.

### 2.11 Inspect the firewall logs (KQL)
**law-sc500-sec-cc > Logs** (first rows can take 5 to 10 minutes):

```kusto
// L1: application rule decisions (allow + deny)
AZFWApplicationRule
| where TimeGenerated > ago(1h)
| project TimeGenerated, SourceIp, Fqdn, DestinationPort, Protocol, Action, RuleCollection, Rule, ActionReason
| order by TimeGenerated desc

// L2: network rule decisions
AZFWNetworkRule
| where TimeGenerated > ago(1h)
| project TimeGenerated, SourceIp, DestinationIp, DestinationPort, Protocol, Action, RuleCollection, Rule, ActionReason
| order by TimeGenerated desc

// L3: threat intelligence alerts (Basic = Alert only)
AZFWThreatIntel
| where TimeGenerated > ago(1h)
| project TimeGenerated, SourceIp, DestinationIp, Fqdn, Action, ThreatDescription

// L4: one-line summary for your evidence
union withsource=Table AZFWApplicationRule, AZFWNetworkRule, AZFWThreatIntel
| where TimeGenerated > ago(1h)
| summarize Hits = count() by Table, Action, Target = coalesce(Fqdn, DestinationIp), Rule
| order by Table, Action
```

Expected: `Allow` rows for `learn.microsoft.com`, `api.ipify.org` and `1.1.1.1` with the rule names from 2.4. `Deny` rows for `www.example.com`, `www.bing.com` and `1.0.0.1` with an empty rule and an `ActionReason` like *No rule matched*. An `Alert` row in `AZFWThreatIntel` for `testmaliciousdomain.eastus.cloudapp.azure.com`.

**Threat intelligence note for the record:** Basic only alerts. On Standard or Premium you would set **Alert and deny**, and that same request would be dropped before any rule ran. Write this down as the TI objective result: "Alert mode verified; deny mode requires Standard (US$1.25/hr), not purchased for the POC."

### 2.12 Same-session teardown (stop the clock)
Order matters: route first (so nothing is black-holed), then the client, then the firewall and IPs.

1. **rt-future-inspection-app > Subnets:** select `snet-fwtest` > **Dissociate**. **Routes:** delete `default-via-afw`.
2. Delete the container, the firewall and both public IPs:

```bash
source ~/d12.env
az network vnet subnet update -g $RG_CORE --vnet-name $APP_VNET -n $TEST_SUBNET --route-table "" -o none 2>/dev/null
az network route-table route delete -g $RG_CORE --route-table-name $RT -n default-via-afw
az container delete -g $RG_CORE -n $ACI --yes -o none
az resource delete -g $RG_CORE -n $AFW --resource-type Microsoft.Network/azureFirewalls     # about 5-10 min
az network public-ip delete -g $RG_CORE -n $PIP
az network public-ip delete -g $RG_CORE -n $PIP_MGMT
date -u    # end time for your evidence
```

3. **Prove it** (paste the output into your evidence):

```bash
az resource list -g $RG_CORE --query "[?type=='Microsoft.Network/azureFirewalls' || type=='Microsoft.Network/publicIPAddresses' || type=='Microsoft.ContainerInstance/containerGroups'].name" -o tsv   # empty
az network route-table show -g $RG_CORE -n $RT --query "{routes:length(routes),subnets:subnets}" -o json   # 0 routes, no subnets
```

4. After about 10 minutes (the container's subnet link needs time to clear), remove the test subnet: **vnet-app > Subnets > snet-fwtest > Delete**, or `az network vnet subnet delete -g $RG_CORE --vnet-name $APP_VNET -n $TEST_SUBNET`.

**Keep (free):** `afwp-sc500-hub` (no firewall attached = no charge, and it documents your rules), `AzureFirewallManagementSubnet`, the route table, the AVNM objects.

---

## Part 3: Architecture stations (40 min)

For each station: open the portal create flow, fill it in, select **Review + create** and stop at **Validation passed**. **Do not select Create.** Copy the design record into `labs/completed/day-12.md`. Prices are Canada Central, 2026-12-05, 730 hours per month.

### 3.1 VPN Gateway: point-to-site for administrators
**Portal: Virtual network gateways > + Create**

| Field | Value | Why |
|---|---|---|
| Name / Region | `vgw-sc500-p2s` / Canada Central | |
| Gateway type | **VPN** | |
| SKU | **VpnGw1AZ** | **Basic cannot do Entra ID authentication** (no OpenVPN). AZ = zone-redundant |
| Generation | Generation1 | VpnGw1 is Gen1 |
| Virtual network | `vnet-hub` | Hub owns shared connectivity |
| Gateway subnet address range | `10.20.3.0/27` (portal offers to create `GatewaySubnet`) | /27 is the recommended minimum; free space in the hub |
| Public IP | Create new `pip-vgw-sc500` | |
| Active-active / BGP | Disabled / Disabled | single admin entry point |

Stop at **Validation passed** and screenshot the page.

**Design record (copy and complete):**

- **Authentication:** **Point-to-site configuration > Configure now:** Address pool `172.16.201.0/24` (must not overlap 10.20-10.22 or home networks), Tunnel type **OpenVPN (SSL)**, Authentication type **Microsoft Entra ID**, Tenant `https://login.microsoftonline.com/<tenant-id>`, Audience `c632b3df-fb67-4d84-bdcf-b95ad541b5c8` (the Microsoft-registered Azure VPN Client; no app registration needed), Issuer `https://sts.windows.net/<tenant-id>/` (trailing slash required). Assign the enterprise app *Azure VPN Client* to `GRP-Platform-Ops` only, and add a **Conditional Access** policy requiring MFA and a compliant device for that app.
- **Certificate alternative:** upload a root CA public key; issue per-admin client certs; revoke by thumbprint. Use it only for break-glass or non-Entra clients, because certificates don't carry MFA or CA.
- **Client routes:** P2S clients learn the hub prefix. To reach `vnet-app` and `vnet-aks`, set **Allow gateway transit** on `hub-to-app`/`hub-to-aks` and **Use remote gateways** on the spoke side, then re-download the client profile. Keep NSGs and JIT as the second gate.
- **Cost:** VpnGw1AZ US$0.21/hr = **US$153/month**, plus US$0.01 per P2S connection-hour and the public IP (US$3.65/month). Deployment takes about 45 minutes, which is why it is not built for a screenshot.
- **Decision:** For the POC, Bastion (Day 14) covers admin access at near-zero cost. P2S is the production answer once admins need private IP access to many services.

### 3.2 Virtual WAN: secured hub for five offices
**Portal: Virtual WANs > + Create.** Basics: RG `rg-sc500-core-cc`, Region Canada Central, Name `vwan-sc500`, **Type: Standard**. **Review + create** shows validation. (The Virtual WAN object itself is free; the cost is in hubs. Still stop at validation.) If you want to see the hub form: open **Hubs > + New Hub** in a *created* WAN only. Otherwise read the fields from the docs: hub address space `10.100.0.0/23`, hub routing capacity 2 units, Site-to-site gateway 1 scale unit.

**Design record:**

- **Topology:** one Standard hub in Canada Central. Five branch offices connect as S2S VPN sites (one VPN site per office, BGP on, two tunnels each). Spokes `vnet-app`/`vnet-aks` become hub *connections* instead of manual peerings.
- **Secured virtual hub:** deploy Azure Firewall into the hub through **Firewall Manager**, using a parent policy (central rules) plus child policies per environment.
- **Routing intent:** **Internet traffic** and **Private traffic** policies both pointing at the hub firewall. Every branch-to-spoke, spoke-to-spoke and spoke-to-internet flow is inspected, with no route tables to hand-maintain.
- **Cost (per month):** Standard hub US$0.25/hr = **US$182.50**; S2S gateway 1 scale unit US$0.361/hr = **US$263.53**; 5 S2S connections × US$0.05/hr = **US$182.50**; secured-hub Firewall Standard US$1.25/hr = **US$912.50**. Total about **US$1,541/month before data**. The POC hub-spoke with a Basic firewall would be about US$288/month, and today you paid under US$1.
- **Why it is excessive for this POC:** there are no branches today. Managed routing pays off at many sites/regions. Revisit when the office count passes about three, or a second region appears.

### 3.3 Microsoft Entra Private Access
**Portal: Microsoft Entra admin center > Global Secure Access.** Open, but do not complete:

1. **Connect > Connectors:** note the **Download connector service** button and **connector groups** (create `cg-sc500-cc` only if you will install a connector).
2. **Applications > Enterprise applications > + New application** (Global Secure Access application): fill Name `Pathfinder-Internal-API`, connector group `cg-sc500-cc`, **Add application segment:** FQDN `api.pathfinder.internal`, port `443`, TCP. Stop before **Save** if you have no connector.
3. **Connect > Traffic forwarding:** note the **Private access profile** toggle (it stays off).

**Design record:**

- **Pieces:** a private network connector (Windows Server VM, outbound-only HTTPS to Microsoft, at least two for HA) in `snet-shared` of the hub; connector group `cg-sc500-cc`; a per-app enterprise application with narrow segments (FQDN + port), never a whole `/16`; the **Global Secure Access client** on managed devices; users assigned per app.
- **Conditional Access:** target the Private Access enterprise app. Require MFA + compliant device, block high sign-in risk. This is the advantage over VPN: per-application CA, not network-wide trust.
- **Licensing:** Microsoft Entra ID P1 (your E5 demo tenant has it) **plus** Entra Private Access (about US$5/user/month standalone) or **Microsoft Entra Suite** (about US$12/user/month, includes Internet Access, ID Governance and Verified ID). A 30-day Entra Suite trial may be available in the Microsoft 365 admin center (check before Day 27 to avoid wasting it). Plus the connector VM cost.
- **Boundary to remember:** Private Access is **user-to-private-app** access (replaces admin/user VPN). It does **not** connect VNets to VNets, branches to Azure, or workloads to each other. That is peering, VPN/ExpressRoute or Virtual WAN.

### 3.4 Private Link Service: publishing to partner VNets
**Portal: Private Link Center > Private link services > + Create.** The flow needs an existing *Standard internal* load balancer, so validation stops at "load balancer required". That is fine: record the screens and fill the design from the form fields.

**Design record:**

- **Provider side:** internal **Standard Load Balancer** (frontend in `snet-app`, backend = the Pathfinder API instances, health probe on `/health`). **Private Link Service** `pls-pathfinder-api` attached to that frontend, with a NAT IP from a dedicated provider subnet `snet-pls-nat` that has *private link service network policies disabled*.
- **Consumer side:** the partner creates a **private endpoint** in *their* VNet against your PLS alias or resource ID. No peering and no overlapping-CIDR problem, and the only reachable thing is that one frontend.
- **Approval workflow:** **Visibility** = specific partner subscriptions only; **Auto-approval** empty, so every connection is manual. Approve or reject in **Private endpoint connections** with a ticket reference. Remove the connection to cut access instantly.
- **NAT source behaviour:** your backend sees traffic from the **PLS NAT IPs**, not the partner's client IPs. Size NAT IPs for port exhaustion (64k ports per IP) and enable **TCP Proxy Protocol v2** if the app must log or authorise the original source.
- **Cost:** PLS itself is free; Standard LB about US$0.025/hr (≈ US$18/month) plus data processed; the consumer pays about US$0.01/hr per private endpoint plus per-GB.

### 3.5 Decision summary
Use [`templates/decision-record.md`](../../templates/decision-record.md):

> **Decision:** Hub-spoke with central security admin rules (AVNM) and a short-lived Azure Firewall Basic for the POC. **Production:** Firewall Standard or Premium (alert-and-deny TI, IDPS on Premium, DNS proxy for network FQDN rules), Entra Private Access for user-to-app access, Private Link Service for partner publishing, and a Virtual WAN re-evaluation when branch count or regions justify managed routing. **Rejected for POC:** Virtual WAN (about US$1.5k/month without branches), standing VPN Gateway (US$153/month for a need Bastion covers).

---

## Part 4: Failure test matrix

| # | Test | Where | Expected | Actual |
|---|---|---|---|---|
| 1 | Admin rule present on group members only | 1.5 CLI | Deny on `vnet-app`/`vnet-aks`, nothing on `vnet-hub` | |
| 2 | NSG Allow 22 from Internet vs admin Deny | 1.5 table | Deny wins (evaluated first, terminating) | |
| 3 | Egress IP after route | 2.10 | = firewall public IP | |
| 4 | Network-rule allow (1.1.1.1:80) | 2.10 / L2 | 301, `Allow`, rule `allow-cloudflare-http` | |
| 5 | Same port, unlisted IP (1.0.0.1) | 2.10 / L1-L2 | 470 or 000, `Deny`, no rule matched | |
| 6 | App-rule allow (learn.microsoft.com) | 2.10 / L1 | 200, `Allow`, rule `allow-learn` | |
| 7 | HTTP to unlisted FQDN | 2.10 / L1 | 470, `Deny` | |
| 8 | HTTPS to unlisted FQDN | 2.10 / L1 | 000 (reset), `Deny` | |
| 9 | Threat intel test FQDN | L3 | `Alert` row (Basic cannot deny) | |
| 10 | Firewall, IPs, container gone; no route left | 2.12 | empty / 0 routes | |
| 11 | AVNM deployment removed (if you chose to) | 1.6 | no configs in deploy status | |

---

## Part 5: Teardown and cost check

**Must be gone today (paid):**
```bash
source ~/d12.env
az resource list --resource-type Microsoft.Network/azureFirewalls -o table                      # empty
az network public-ip list -g $RG_CORE -o table                                                    # no *afw* IPs
az container list -g $RG_CORE -o table                                                            # empty
az network route-table route list -g $RG_CORE --route-table-name rt-future-inspection-app -o table   # empty
az network route-table route list -g $RG_CORE --route-table-name rt-future-inspection-aks -o table   # empty
az network manager list-deploy-status -g $RG_CORE -n $AVNM --regions $LOC -o json                 # empty, unless you chose to keep it
```

**Keep until Day 30 (free):** `vnet-hub`/`vnet-app`/`vnet-aks`, NSGs, ASGs, route tables (no routes), `AzureFirewallManagementSubnet`, `afwp-sc500-hub`, and the AVNM manager, network group and configuration (not deployed). Day 30's final teardown removes the resource groups.

**End-of-day cost check:** **Cost Management > Cost analysis**, Group by **Resource**, last 7 days. Firewall should show only today's hours. Record the checkpoint block.

---

## Part 6: Bicep replay

Folder: [`IaC/day-12-network-controls`](../../IaC/day-12-network-controls)

```
main.bicep               subscription-scope orchestrator (creates rg-sc500-net-bicep-cc)
main.bicepparam          your values (no secrets); cost switches default OFF
modules/network.bicep    vnet-hub-bicep 10.120/16 (AzureFirewallSubnet + AzureFirewallManagementSubnet), vnet-spoke-bicep 10.121/16
                         (snet-fwtest: private subnet, ACI delegation, route table), peering both ways, 0.0.0.0/0 -> firewall only when deployFirewall
modules/avnm.bicep       network group (static members) + security admin config + rule collection + deny 22/3389 from Internet
modules/firewall.bicep   Firewall Basic + mgmt IP config + Basic policy (TI Alert, net-allow, app-allow) + resource-specific diagnostics
modules/testclient.bicep the same ACI curl loop as 2.8
```

It uses its own resource group and its own address space (10.120 / 10.121), so it never touches your Day 6 networks. Defaults cost **US$0**.

**One AVNM rule to know:** Azure allows only **one** network manager with the security admin feature per subscription scope. So `avnmMode = 'existing'` (default) adds `ng-sc500-bicep` and `sac-sc500-bicep` **into your portal manager**. Use `'new'` only if you have no portal manager, or `'none'` to skip.

### 6.1 Validate (free)
```bash
source ~/d12.env
cd ~/SC-500 && git pull && cd IaC/day-12-network-controls
nano main.bicepparam     # check existingNetworkManagerName; optionally set workspaceResourceId
az bicep build --file main.bicep && az bicep lint --file main.bicep
az deployment sub what-if -l $LOC -n d12-bicep -f main.bicep -p main.bicepparam
```

### 6.2 Deploy the free baseline (networks + AVNM objects, nothing enforced)
```bash
az deployment sub create -l $LOC -n d12-bicep -f main.bicep -p main.bicepparam
az deployment sub show -n d12-bicep --query properties.outputs -o json
```

### 6.3 Optional: commit the replay security admin config (AVNM clock)
Committing makes `sac-sc500-bicep` the goal state for Canada Central. Only one security admin configuration can be deployed per region, so this **replaces** any portal deployment. Commit, check, and then commit "None":
```bash
OUT=$(az deployment sub show -n d12-bicep --query properties.outputs -o json)
NM=$(echo $OUT | jq -r .networkManagerName.value); NMRG=$(echo $OUT | jq -r .networkManagerResourceGroup.value); CFG=$(echo $OUT | jq -r .securityAdminConfigId.value)
az network manager post-commit -g $NMRG -n $NM --commit-type SecurityAdmin --target-locations $LOC --configuration-ids $CFG
sleep 120; az network manager list-effective-security-admin-rule -g rg-sc500-net-bicep-cc --vnet-name vnet-spoke-bicep -o table
az network manager post-commit -g $NMRG -n $NM --commit-type SecurityAdmin --target-locations $LOC    # remove (or portal: None)
```

### 6.4 Optional: Firewall replay inside a 30-minute window (about US$0.25)
```bash
LAW_ID=$(az monitor log-analytics workspace show -g $RG_SEC -n $LAW --query id -o tsv)
az deployment sub create -l $LOC -n d12-bicep-fw -f main.bicep -p main.bicepparam \
  -p deployFirewall=true deployTestClient=true workspaceResourceId=$LAW_ID
az deployment sub show -n d12-bicep-fw --query "properties.outputs.{expected:expectedFirewallPrivateIp.value,actual:firewallPrivateIp.value,pip:firewallPublicIp.value}" -o table
sleep 120; az container logs -g rg-sc500-net-bicep-cc -n aci-sc500-fwtest-bicep | tail -8
# then IMMEDIATELY tear down (6.5)
```
The replay subnet is a **private subnet** (no default outbound access), which is the production pattern: the firewall route is the only way out. That is why the policy also allows `mcr.microsoft.com` for the image pull. `expected` and `actual` private IP must match, because the route is written with `10.120.0.4`.

### 6.5 Teardown
```bash
az group delete -n rg-sc500-net-bicep-cc --yes --no-wait
# avnmMode = existing: remove the replay objects from your portal manager (they are free, but keep things tidy)
az network manager security-admin-config delete -g $RG_CORE --network-manager-name $AVNM -n sac-sc500-bicep --force --yes
az network manager group delete -g $RG_CORE --network-manager-name $AVNM -n ng-sc500-bicep --force --yes
az group show -n rg-sc500-net-bicep-cc 2>/dev/null || echo "deleted"
```

---

## Part 7: Production notes

**Egress and inspection (this ties directly into your WAF work)**
- **WAF and Firewall do different jobs.** WAF (Day 13) inspects *inbound HTTP(S)* for OWASP attacks. Azure Firewall controls *egress and east-west* traffic at L3-L7. Production web apps usually have both: Application Gateway WAF for ingress, Firewall for everything leaving the spokes.
- **Pick a documented pattern** for combining them: *Firewall and Application Gateway in parallel* (most common: WAF for web ingress, Firewall for egress/non-web), *Application Gateway before Firewall* (WAF first, then Firewall Premium TLS inspection to the backend), or *Firewall before Application Gateway*. Remember that the App Gateway subnet cannot take a `0.0.0.0/0` UDR to a firewall when the gateway has a public frontend.
- **Private subnets + firewall route:** keep *default outbound access* off on every workload subnet, so a missing route fails closed instead of leaking out through a random Azure IP.
- **SKU:** Standard for alert-and-deny threat intel, **DNS proxy** (required for FQDNs in *network* rules) and web categories. Premium for **TLS inspection** and **IDPS** in regulated workloads. Basic is for under 250 Mbps SMB sites.
- **Rule hygiene:** network rules always run before application rules, so never write broad `Any:443` network rules. Use **IP Groups** for source sets, a **parent policy** (Firewall Manager) for org-wide rules with child policies per environment, and keep the policy in Bicep with `what-if` in CI.
- **SNAT scale:** each public IP gives about 2,500 SNAT ports per backend instance. Add IPs or attach a **NAT Gateway** to `AzureFirewallSubnet` for heavy egress.
- **HA:** availability zones, and Standard/Premium autoscale. Non-prod firewalls can be **deallocated** (`$azfw.Deallocate()` / `Allocate()` in PowerShell) to stop the hourly charge without losing configuration. The public IPs still bill.

**Central guardrails (AVNM)**
- Use **dynamic network groups** (Azure Policy, for example tag `env=prod`), so new VNets are protected the moment they are created.
- Baseline admin rules: Deny 22/3389/445/5900 from Internet; **Always allow** only for scanners and monitoring that must never be blocked by an app NSG; leave everything else to NSGs.
- Roll out by region and group (dev first). Deployments are eventually consistent. Remember the services that ignore admin rules (Firewall, Bastion, gateways, Route Server, usually App Gateway subnets).
- Admin Deny beats JIT and NSG Allow, so align with the team that owns break-glass access before deploying.

**Governance and detection**
- Azure Policy: deny public IPs on NICs, require a route table on spoke subnets, audit that diagnostic settings for firewalls go to the Sentinel workspace.
- Sentinel (Day 28/29): the Azure Firewall solution from Content Hub, workbooks on `AZFW*` tables, and analytics for threat-intel alerts, deny spikes from one source, and policy changes (Activity log: `firewallPolicies/ruleCollectionGroups/write`).
- IaC drift: declare subnets once (not inline in two places). Re-running a VNet template that lists subnets inline removes subnets that were added elsewhere.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| AVNM create fails with an overlapping scope error | A manager with security admin already covers this subscription | Reuse it (set `AVNM` in `~/d12.env`) |
| Deploy shows *Succeeded* but no effective rules | Eventual consistency, or the VNet isn't in the group | Wait 2-5 min; check static members (1.2) |
| `az network manager ...` asks to install an extension | The commands live in the `virtual-network-manager` extension | Accept, or run the `az config set extension.use_dynamic_install` line from 0.2 |
| Firewall create error about the management subnet or IP | Basic requires `AzureFirewallManagementSubnet` (/26) + a management public IP | Step 2.2, then **Add new** management IP in 2.6 |
| `vnet-hub` not offered in the firewall form | Firewall resource group differs from the VNet's | Use `rg-sc500-core-cc` |
| Container create fails on the subnet | Missing delegation or the subnet is too small | Delegate to `Microsoft.ContainerInstance/containerGroups`, use /27 |
| Every line is 000 after the route, including allowed ones | Firewall not finished, wrong next hop IP, or route on the wrong subnet | Check `FW_IP` = route next hop; firewall *Succeeded*; route on `snet-fwtest` only |
| Every line is 000 *before* the route | Subnet is private (no default outbound) | Fine. Skip the baseline, or untick private subnet (2.3) |
| `www.example.com` still 200 after the route | The route isn't effective yet, or a broad network rule matches first | Wait 1 min; check that `net-allow` has only `1.1.1.1:80` |
| No rows in `AZFW*` tables | 5-10 min delay, or *Azure diagnostics* destination chosen | Wait; or query `AzureDiagnostics \| where Category startswith "AzureFirewall"` and fix the setting |
| `snet-fwtest` delete fails ("in use") | The container's service association link is still being removed | Wait 10 min after deleting the container, retry |
| SSH into a later Day 14 VM blocked unexpectedly | AVNM Deny 22 from Internet is still deployed | 1.6: deploy *None* for security admin |

---

## Evidence checklist

Copy [`templates/evidence-log.md`](../../templates/evidence-log.md) to `labs/completed/day-12.md` (or append "Redo" to your existing log) and attach:

- [ ] Cost checkpoint at start and end, Firewall Review + create estimate, AVNM pricing-calculator rate
- [ ] State check output (0.3)
- [ ] AVNM: manager features + scope, group members, admin rule settings, deploy status *Succeeded*, effective rules per VNet (hub empty)
- [ ] NSG vs admin rule comparison table (1.5), and the TEMP rule deleted
- [ ] AVNM deployment removed (or a written reason to keep it), with times
- [ ] Firewall overview (Basic, private IP), policy rules, TI mode *Alert*, diagnostic setting (resource specific)
- [ ] Route table with route + association (during), container log **before** and **after**
- [ ] KQL L1-L4 results
- [ ] Deletion proof (2.12) with start and end times
- [ ] Four architecture design records with validation screenshots and costs, plus the decision record
- [ ] Failure test matrix filled in

Redact tenant/subscription IDs and any public IPs that are still in use.

---

## Sources

- [Security admin rules](https://learn.microsoft.com/azure/virtual-network-manager/concept-security-admins) · [Network manager scopes (no overlapping managers with the same feature)](https://learn.microsoft.com/azure/virtual-network-manager/concept-network-manager-scope) · [AVNM FAQ (billing per VNet with a deployed configuration, removing deployments)](https://learn.microsoft.com/azure/virtual-network-manager/faq) · [AVNM pricing](https://azure.microsoft.com/pricing/details/virtual-network-manager/) · [`az network manager` CLI](https://learn.microsoft.com/cli/azure/network/manager)
- [Azure Firewall Basic features and limits](https://learn.microsoft.com/azure/firewall/basic-features) · [Deploy Firewall Basic with a policy (portal)](https://learn.microsoft.com/azure/firewall/deploy-firewall-basic-portal-policy) · [Management NIC](https://learn.microsoft.com/azure/firewall/management-nic) · [Rule processing order](https://learn.microsoft.com/azure/firewall/rule-processing) · [Threat intelligence filtering and test FQDN](https://learn.microsoft.com/azure/firewall/threat-intel) · [Features by SKU](https://learn.microsoft.com/azure/firewall/features-by-sku)
- [VPN Gateway overview](https://learn.microsoft.com/azure/vpn-gateway/vpn-gateway-about-vpngateways) · [P2S with Microsoft Entra ID (Microsoft-registered app)](https://learn.microsoft.com/azure/vpn-gateway/point-to-site-entra-gateway)
- [Virtual WAN overview](https://learn.microsoft.com/azure/virtual-wan/virtual-wan-about)
- [Entra Private Access](https://learn.microsoft.com/entra/global-secure-access/concept-private-access) · [Entra pricing](https://www.microsoft.com/security/business/microsoft-entra-pricing)
- [Private Link Service](https://learn.microsoft.com/azure/private-link/private-link-service-overview)
- Prices: Azure retail price API (`prices.azure.com`), Canada Central, retrieved 2026-12-05 (Firewall Basic US$0.395/hr + US$0.065/GB; Standard US$1.25/hr; VpnGw1AZ US$0.21/hr; Virtual WAN Standard hub US$0.25/hr, S2S scale unit US$0.361/hr, S2S connection US$0.05/hr; Standard public IP US$0.005/hr)
