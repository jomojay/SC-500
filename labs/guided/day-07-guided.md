# Day 7 Guided Lab: NSGs, ASGs and Network Watcher

> Companion to [`labs/day-07-nsg-asg-network-watcher.md`](../day-07-nsg-asg-network-watcher.md). Every objective in that lab is covered here as click-by-click portal steps, verification commands, a Bicep replay and production notes.
> Checked against Microsoft Learn and the Azure retail price API on **2026-12-05**. Portal labels drift over time. If a label differs, search the blade for the setting name used here.

| | |
|---|---|
| **Time** | About 2 hours |
| **Region** | Canada Central (`canadacentral`) |
| **Estimated cost** | **About US$0.10.** Two `Standard_B2ats_v2` test VMs for 2 to 3 hours. **Cap: US$0.25.** Details in [Budget](#budget-and-cost-estimate). |
| **Biggest risk** | Leaving the intentional *allow any inbound* rule (Part 5) in `nsg-app`, or forgetting the two test VMs. Second risk: a **Deny VirtualNetwork** rule without an explicit load-balancer allow silently breaks health probes, because the `VirtualNetwork` tag includes the host IP `168.63.129.16`. |

> **You already completed Day 7.** `nsg-app`, its custom rules and the ASGs stay through Day 30. This guide never asks you to delete them. The only paid items are the two test VMs, and they are **optional** for a reference read-through.
>
> - **Reference lane (US$0):** check your existing ASGs and rules against Parts 1 and 2, then read Parts 4 to 6 without VMs.
> - **Redo lane (about US$0.10):** recreate the test VMs and run every diagnostic again. If your first run used different rule names or priorities, keep yours when they implement the same intent, and compare them with the table in 2.1.
> - **Doing Day 8 in the same session?** Keep `vm-sc500-web` running at the end and delete it after Day 8. Day 8 uses it as the "workload inside the VNet".

---

## Contents

0. [Prep (10 min)](#part-0-prep-10-min)
1. [Create the application security groups (5 min)](#part-1-create-the-application-security-groups-5-min)
2. [ASGs and the NSG rule set (25 min)](#part-2-asgs-and-the-nsg-rule-set-25-min)
3. [Two tiny test VMs in the ASGs (20 min)](#part-3-two-tiny-test-vms-in-the-asgs-20-min)
4. [Network Watcher: prove allowed, denied, and why (30 min)](#part-4-network-watcher-prove-allowed-denied-and-why-30-min)
5. [The overly broad rule: create, detect, remove (15 min)](#part-5-the-overly-broad-rule-create-detect-remove-15-min)
6. [Subnet NSG plus NIC NSG: the combined effect (15 min)](#part-6-subnet-nsg-plus-nic-nsg-the-combined-effect-15-min)
7. [Failure test matrix](#part-7-failure-test-matrix)
8. [End of session: delete test VMs, keep NSG and ASGs](#part-8-end-of-session-delete-test-vms-keep-nsg-and-asgs)
9. [Bicep replay](#part-9-bicep-replay)
10. [Production notes for network segmentation](#part-10-production-notes-for-network-segmentation)
11. [Troubleshooting](#troubleshooting) and [evidence checklist](#evidence-checklist)

---

## Objective map

| Lab objective (from `day-07-nsg-asg-network-watcher.md`) | Where it is done | Evidence |
|---|---|---|
| Create `asg-web` and `asg-api` for the app VNet | 1 | ASG list |
| Verify `nsg-app` is attached to `snet-app` | 0.3 | Subnet `nsg` field |
| Allow HTTPS-style test port from `asg-web` to `asg-api` | 2.1, 2.2 | Rule 100 |
| Allow Azure Load Balancer probes only where required | 2.1, 2.3 | Rule 3900, scoped to the API port |
| Deny other lateral traffic before the default VNet allow | 2.1 | Rule 4000 |
| Space between priorities | 2.1 | 100 / 3900 / 4000 |
| Two tiny test VMs with NICs in the ASGs, within the cost forecast | 3 | VM list, NIC ASG membership, cost |
| Intentional overly broad rule: create, identify, remove | 5 | IP flow verify before / during / after, Resource Graph query |
| Network Watcher: IP flow verify, effective security rules, connection troubleshoot, next hop | 4 | Screenshots or CLI output for each |
| Compare subnet-level and NIC-level NSGs, record the combined effect | 6 | Effective rules with two NSGs, denied test |
| Web to API test port succeeds; unapproved port fails; internet to API fails; Network Watcher names the rule and next hop | 4, 7 | Failure test matrix |
| Do not claim tests you did not run | 7 | "Actual" column filled in from real output only |
| Delete test VMs, disks, public IPs, NICs; keep NSGs and ASGs | 8 | Empty leftover query |

---

## Budget and cost estimate

Prices from the Azure retail price API for Canada Central, Linux, pay-as-you-go, on 2026-12-05.

| Item | Price | Lab usage | Estimate |
|---|---|---|---:|
| VM **Standard_B2ats_v2** (2 vCPU, 1 GiB) | US$0.0105/hr | 2 VMs x 3 h | US$0.06 |
| OS disk Standard SSD E4 (32 GiB) | about US$2.40/month each (about US$0.003/hr) | 2 disks x 3 h | US$0.02 |
| NSGs, ASGs, NIC | free | | US$0 |
| Network Watcher diagnostics (IP flow verify, next hop, connection troubleshoot, effective rules) | first 1,000 checks per month free | about 20 checks | US$0 |
| Network Watcher agent extension, Run Command | free | | US$0 |
| *Optional:* Bicep replay with `deployTestVms = true` | same VM prices | 1 h | *US$0.03* |
| **Total** | | | **about US$0.10 (cap US$0.25)** |

**Rules for this lab**

1. Run the [cost checkpoint](../../docs/cost-control.md) at the start and end.
2. Test VMs get **no public IP** and **no NIC NSG** (except the temporary one in Part 6).
3. Delete both test VMs at the end, unless you go straight on to Day 8 (keep `vm-sc500-web` only).

---

## Architecture you will build

```mermaid
flowchart LR
    I["Internet<br/>(203.0.113.10 in tests)"] -.->|"denied: DenyAllInBound<br/>and no public IP"| API
    subgraph vnet["vnet-app 10.21.0.0/16"]
      subgraph snet["snet-app 10.21.1.0/24, subnet NSG = nsg-app"]
        WEB["vm-sc500-web<br/>NIC in asg-web"]
        API["vm-sc500-api<br/>NIC in asg-api<br/>listeners :8443 and :8080"]
      end
    end
    WEB -->|"TCP 8443: Allow (rule 100, ASG to ASG)"| API
    WEB -.->|"TCP 8080: Deny (rule 4000)"| API
    LB["AzureLoadBalancer<br/>168.63.129.16"] -->|"TCP 8443: Allow (rule 3900)"| API
    NW["Network Watcher<br/>IP flow verify, next hop,<br/>effective rules, connection troubleshoot"] -.-> WEB
    NW -.-> API
```

`nsg-app` rules after this lab (inbound):

| Priority | Name | Source | Destination | Port | Action |
|---:|---|---|---|---|---|
| 100 | `Allow-Web-to-Api-8443` | ASG `asg-web` | ASG `asg-api` | TCP 8443 | Allow |
| 3900 | `Allow-AzureLB-Probe-Api-8443` | `AzureLoadBalancer` | ASG `asg-api` | TCP 8443 | Allow |
| 4000 | `Deny-Lateral-VNet-Inbound` | `VirtualNetwork` | `VirtualNetwork` | Any | Deny |
| 65000 | `AllowVnetInBound` (default) | `VirtualNetwork` | `VirtualNetwork` | Any | Allow (never reached now) |
| 65001 | `AllowAzureLoadBalancerInBound` (default) | `AzureLoadBalancer` | Any | Any | Allow |
| 65500 | `DenyAllInBound` (default) | Any | Any | Any | Deny |

---

## Part 0: Prep (10 min)

### 0.1 Cost checkpoint
Open **Cost Management > Cost analysis > Daily costs** and fill in the checkpoint block in your evidence log.

### 0.2 Cloud Shell variables
```bash
cat > ~/d07.env <<'EOF2'
export LOC=canadacentral
export RG_CORE=rg-sc500-core-cc      # nsg-app, ASGs, vnet-app (keep)
export RG_VM=rg-sc500-vm-cc          # test VMs (delete today)
export VNET=vnet-app
export SUBNET=snet-app
export NSG=nsg-app
export WEB=vm-sc500-web
export API=vm-sc500-api
export SIZE=Standard_B2ats_v2
export PORT_OK=8443
export PORT_BAD=8080
EOF2
source ~/d07.env      # run this again every time Cloud Shell restarts
az group show -n $RG_VM -o table 2>/dev/null || az group create -n $RG_VM -l $LOC --tags project=sc500-30d -o table
```

### 0.3 Verify the starting state (objective 2)
```bash
source ~/d07.env
az network vnet subnet show -g $RG_CORE --vnet-name $VNET -n $SUBNET \
  --query "{prefix:addressPrefix, nsg:networkSecurityGroup.id, defaultOutbound:defaultOutboundAccess, inUseBy:length(ipConfigurations || \`[]\`)}" -o jsonc
az network nsg rule list -g $RG_CORE --nsg-name $NSG \
  --query "sort_by([], &priority)[].{p:priority, name:name, dir:direction, access:access, src:sourceAddressPrefix, srcAsg:sourceApplicationSecurityGroups[0].id, port:destinationPortRange}" -o table
az network asg list -g $RG_CORE -o table
```

**What you want to see:** `nsg` ends in `/nsg-app`; `inUseBy` is the number of NICs already in `snet-app` (note them, because rule 4000 affects them too); and either no custom rules (first run) or your rules from the first run.

> **Something already lives in `snet-app`?** Rule 4000 denies inbound from every VNet and peered source. That is the point of the lab, but if a later lab placed a VM there and you reach it through Bastion in the hub, add an allow from `10.20.1.0/26` on port 22 at priority 3000 first.

---

## Part 1: Create the application security groups (5 min)

An ASG is a named group of NICs. Rules then say "from web to API" instead of listing IP addresses that change every time a VM is rebuilt.

**Application security groups > + Create**, twice:

| Setting | Value |
|---|---|
| Resource group | `rg-sc500-core-cc` (lives with the NSG that references it) |
| Name | `asg-web`, then `asg-api` |
| Region | **Canada Central** (must match the NICs and the NSG) |

**Review + create > Create.**

Rules of ASGs that bite people:
- An ASG has no VNet setting. It becomes bound to the VNet of the **first NIC** you add. After that, every NIC in it must be in that same VNet.
- When a rule names a source ASG **and** a destination ASG, both must be in the same VNet.
- A NIC can be in several ASGs (up to the subscription limit), so "tier" and "environment" groups can coexist.

```bash
source ~/d07.env
az network asg list -g $RG_CORE --query "[].{name:name, location:location}" -o table
```

---

## Part 2: ASGs and the NSG rule set (25 min)

### 2.1 Design (read first)
Azure evaluates NSG rules from the lowest priority number up and stops at the first match. Leave gaps (100, 3900, 4000) so later rules can slot in without renumbering.

| Need | Rule | Why this priority |
|---|---|---|
| Web calls API on one port | 100 Allow `asg-web` > `asg-api` TCP 8443 | First, most specific |
| Load balancer probes the API | 3900 Allow `AzureLoadBalancer` > `asg-api` TCP 8443 | Must sit **above** rule 4000. The `VirtualNetwork` tag includes the host IP `168.63.129.16`, which is also the probe source, so rule 4000 would block probes and the default rule 65001 is never reached. Scoped to the API port only. |
| Nothing else moves sideways | 4000 Deny `VirtualNetwork` > `VirtualNetwork` Any | Beats the default `AllowVnetInBound` (65000), which would otherwise allow every VNet and **peered** source to every port |

Port 8443 stands in for HTTPS. The test listener is plain HTTP on 8443, which is enough to prove the network path. TLS is a Day 13 topic.

### 2.2 Add the web-to-API rule (portal)
**Network security groups > `nsg-app` > Settings > Inbound security rules > + Add**

| Field | Value |
|---|---|
| Source | **Application security group** |
| Source application security groups | `asg-web` |
| Source port ranges | `*` |
| Destination | **Application security group** |
| Destination application security groups | `asg-api` |
| Service | Custom |
| Destination port ranges | `8443` |
| Protocol | **TCP** |
| Action | **Allow** |
| Priority | `100` |
| Name | `Allow-Web-to-Api-8443` |
| Description | `Only web tier to API tier, one port` |

**Add.**

### 2.3 Add the probe rule and the lateral deny
Same blade, **+ Add** twice:

| Field | Probe rule | Lateral deny |
|---|---|---|
| Source | **Service Tag** > `AzureLoadBalancer` | **Service Tag** > `VirtualNetwork` |
| Destination | **Application security group** > `asg-api` | **Service Tag** > `VirtualNetwork` |
| Destination port ranges | `8443` | `*` |
| Protocol | TCP | Any |
| Action | Allow | **Deny** |
| Priority | `3900` | `4000` |
| Name | `Allow-AzureLB-Probe-Api-8443` | `Deny-Lateral-VNet-Inbound` |

CLI equivalent (same result, use one or the other):
```bash
source ~/d07.env
az network nsg rule create -g $RG_CORE --nsg-name $NSG -n Allow-Web-to-Api-$PORT_OK --priority 100 \
  --direction Inbound --access Allow --protocol Tcp --source-asgs asg-web --destination-asgs asg-api \
  --destination-port-ranges $PORT_OK --description "Only web tier to API tier, one port" -o none
az network nsg rule create -g $RG_CORE --nsg-name $NSG -n Allow-AzureLB-Probe-Api-$PORT_OK --priority 3900 \
  --direction Inbound --access Allow --protocol Tcp --source-address-prefixes AzureLoadBalancer \
  --destination-asgs asg-api --destination-port-ranges $PORT_OK -o none
az network nsg rule create -g $RG_CORE --nsg-name $NSG -n Deny-Lateral-VNet-Inbound --priority 4000 \
  --direction Inbound --access Deny --protocol '*' --source-address-prefixes VirtualNetwork \
  --destination-address-prefixes VirtualNetwork --destination-port-ranges '*' -o none
```

**Check:**
```bash
az network nsg rule list -g $RG_CORE --nsg-name $NSG \
  --query "sort_by([], &priority)[].{p:priority, name:name, access:access, src:sourceAddressPrefix || 'ASG', port:destinationPortRange}" -o table
# Expect: 100 Allow ASG 8443 | 3900 Allow AzureLoadBalancer 8443 | 4000 Deny VirtualNetwork *
```

> **Day 6 template warning.** `IaC/networking-foundations/app-vnet.bicep` declares `nsg-app` with `securityRules: []`. Re-deploying it would erase these rules. The Day 7 Bicep replay ([Part 9](#part-9-bicep-replay)) builds them in a separate group instead.

---

## Part 3: Two tiny test VMs in the ASGs (20 min)

Skip this part in the reference lane. Cost forecast: about 3 cents an hour for both VMs together.

### 3.1 Create `vm-sc500-web` (portal)
**Virtual machines > + Create > Azure virtual machine**

| Tab | Setting | Value |
|---|---|---|
| Basics | Resource group / Name / Region | `rg-sc500-vm-cc` / `vm-sc500-web` / **Canada Central** |
| | Availability options | No infrastructure redundancy required |
| | Security type | **Trusted launch virtual machines** |
| | Image | **Ubuntu Server 24.04 LTS - x64 Gen2** |
| | Size | **Standard_B2ats_v2** (**See all sizes** if hidden) |
| | Authentication | **SSH public key**, generate new key pair `vm-sc500-d07_key` (you will not need it; Run Command needs no SSH) |
| | Public inbound ports | **None** |
| Disks | OS disk type | **Standard SSD**, **Delete with VM** ticked |
| Networking | Virtual network / Subnet | `vnet-app` / `snet-app (10.21.1.0/24)` |
| | Public IP | **None** |
| | NIC network security group | **None** (the subnet NSG `nsg-app` applies) |
| | Delete NIC when VM is deleted | **Ticked** |
| Management | System assigned managed identity | **On** (Day 8 uses it) |
| Monitoring | Boot diagnostics | Enable with managed storage account |

**Review + create.** Note the price shown, then **Create** (download the key when asked). Repeat for **`vm-sc500-api`**, choosing **Use existing key pair** `vm-sc500-d07_key`.

CLI equivalent for both:
```bash
source ~/d07.env
SUBNET_ID=$(az network vnet subnet show -g $RG_CORE --vnet-name $VNET -n $SUBNET --query id -o tsv)
for pair in "$WEB:asg-web" "$API:asg-api"; do
  NAME=${pair%%:*}; ASG_ID=$(az network asg show -g $RG_CORE -n ${pair##*:} --query id -o tsv)
  az vm create -g $RG_VM -n $NAME --image Ubuntu2404 --size $SIZE \
    --security-type TrustedLaunch --enable-secure-boot true --enable-vtpm true \
    --subnet $SUBNET_ID --public-ip-address "" --nsg "" --asgs $ASG_ID \
    --admin-username azureuser --generate-ssh-keys --assign-identity \
    --storage-sku StandardSSD_LRS --os-disk-delete-option Delete --nic-delete-option Delete \
    --tags project=sc500-30d day=07 lifetime=delete-same-session -o table
done
```

### 3.2 Put each NIC in its ASG (portal lane)
The CLI did this with `--asgs`. In the portal:

**`vm-sc500-web` > Networking > Network settings > Application security groups > + Add application security groups** > tick **`asg-web`** > **Add**. Do the same for `vm-sc500-api` with **`asg-api`**.

```bash
source ~/d07.env
for v in $WEB $API; do
  NIC=$(az vm show -g $RG_VM -n $v --query "networkProfile.networkInterfaces[0].id" -o tsv)
  az network nic show --ids $NIC --query "{vm:'$v', ip:ipConfigurations[0].privateIPAddress, asg:ipConfigurations[0].applicationSecurityGroups[0].id, nicNsg:networkSecurityGroup}" -o jsonc
done
# Expect: web in asg-web, api in asg-api, nicNsg null, IPs in 10.21.1.0/24
```

Save the IPs:
```bash
source ~/d07.env
echo "export WEB_IP=$(az vm list-ip-addresses -g $RG_VM -n $WEB --query '[0].virtualMachine.network.privateIpAddresses[0]' -o tsv)" >> ~/d07.env
echo "export API_IP=$(az vm list-ip-addresses -g $RG_VM -n $API --query '[0].virtualMachine.network.privateIpAddresses[0]' -o tsv)" >> ~/d07.env
source ~/d07.env; echo "web=$WEB_IP api=$API_IP"
```

### 3.3 Start two listeners on the API VM
One on the approved port, one on an unapproved port. When 8080 fails later, you know the NSG blocked it, not a missing service.

```bash
source ~/d07.env
az vm run-command invoke -g $RG_VM -n $API --command-id RunShellScript --scripts "
systemd-run --unit=listen-$PORT_OK python3 -m http.server $PORT_OK --directory /tmp
systemd-run --unit=listen-$PORT_BAD python3 -m http.server $PORT_BAD --directory /tmp
sleep 2; curl -s -o /dev/null -w 'local $PORT_OK=%{http_code}\n' http://127.0.0.1:$PORT_OK/
curl -s -o /dev/null -w 'local $PORT_BAD=%{http_code}\n' http://127.0.0.1:$PORT_BAD/" --query "value[0].message" -o tsv
# Expect: local 8443=200 and local 8080=200
```

### 3.4 The two real connection tests
```bash
source ~/d07.env
az vm run-command invoke -g $RG_VM -n $WEB --command-id RunShellScript --scripts "
curl -s -o /dev/null -w 'web->api:$PORT_OK  %{http_code}\n' --max-time 5 http://$API_IP:$PORT_OK/
curl -s -o /dev/null -w 'web->api:$PORT_BAD  %{http_code}\n' --max-time 5 http://$API_IP:$PORT_BAD/ || true" \
  --query "value[0].message" -o tsv
# Expect: web->api:8443  200   and   web->api:8080  000 (timed out: dropped by rule 4000)
```

Both VMs are in the **same subnet**, and the 8080 call still fails. NSG rules apply to traffic inside a subnet too. Being neighbours grants nothing.

---

## Part 4: Network Watcher: prove allowed, denied, and why (30 min)

The VMs must be **running** for these tools. Each check counts towards the 1,000 free checks per month.

### 4.1 IP flow verify: one packet, one verdict, one rule name
**Network Watcher > Network diagnostic tools > IP flow verify**

| Run | Virtual machine | Direction | Protocol | Local IP:port | Remote IP:port | Expected result |
|---|---|---|---|---|---|---|
| A | `vm-sc500-api` | Inbound | TCP | API IP : `8443` | web IP : `50000` | **Access allowed**, rule `Allow-Web-to-Api-8443` |
| B | `vm-sc500-api` | Inbound | TCP | API IP : `8080` | web IP : `50000` | **Access denied**, rule `Deny-Lateral-VNet-Inbound` |
| C | `vm-sc500-api` | Inbound | TCP | API IP : `8443` | `203.0.113.10` : `50000` | **Access denied**, rule `DenyAllInBound` (internet) |
| D | `vm-sc500-api` | Inbound | TCP | API IP : `8443` | `168.63.129.16` : `50000` | **Access allowed**, rule `Allow-AzureLB-Probe-Api-8443` |

Select the VM, its NIC fills in, enter the values, **Run IP flow verify**. Screenshot each result.

CLI equivalent:
```bash
source ~/d07.env
for remote in "$WEB_IP:50000 $PORT_OK" "$WEB_IP:50000 $PORT_BAD" "203.0.113.10:50000 $PORT_OK" "168.63.129.16:50000 $PORT_OK"; do
  set -- $remote
  az network watcher test-ip-flow -g $RG_VM --vm $API --direction Inbound --protocol TCP \
    --local $API_IP:$2 --remote $1 --query "{remote:'$1', port:'$2', access:access, rule:ruleName}" -o tsv
done
```
The rule name comes back with a prefix such as `securityRules/` or `defaultSecurityRules/`, which tells you whether one of your rules or a default rule decided.

> Test C is "internet to API fails". Note that it is denied **twice over**: the NSG rule, and the fact that the VM has no public IP, so no internet packet can even be addressed to it. Part 5 shows why you never rely on only one of these.

### 4.2 Effective security rules: the merged rule list the NIC really gets
**`vm-sc500-api` > Networking > Network settings > Effective security rules** (or **Network Watcher > Effective security rules**, pick the VM).

Look for:
- One NSG listed (`nsg-app`, **associated to: subnet**).
- Expand `asg-web` in rule 100: the portal shows the ASG resolved to the web VM's IP. ASGs become IP lists at evaluation time.
- Expand `VirtualNetwork` in rule 4000: you see `10.21.0.0/16`, **`10.20.0.0/16`** (the peered hub), and `168.63.129.16/32`. That last entry is why rule 3900 exists.

```bash
source ~/d07.env
NIC=$(az vm show -g $RG_VM -n $API --query "networkProfile.networkInterfaces[0].id" -o tsv)
az network nic list-effective-nsg --ids $NIC \
  --query "value[].{nsg:networkSecurityGroup.id, assoc:association, rules:length(effectiveSecurityRules)}" -o jsonc
az network nic list-effective-nsg --ids $NIC \
  --query "value[0].effectiveSecurityRules[?name=='securityRules/Deny-Lateral-VNet-Inbound'].expandedSourceAddressPrefix" -o tsv
```

### 4.3 Next hop: where does a packet go, and the Day 6 nontransitive proof
**Network Watcher > Network diagnostic tools > Next hop**, source VM `vm-sc500-web`, source IP the web IP:

| Destination IP | Expected next hop type | What it proves |
|---|---|---|
| API IP | **VirtualNetwork** (`VnetLocal`) | Same VNet, system route |
| `10.20.2.4` (hub `snet-shared`) | **VNetPeering** | The hub peering is live |
| `10.22.2.4` (AKS spoke) | **None** | **Peering is nontransitive.** No route to the other spoke, so the packet is dropped. This is the Day 6 claim, proven. |
| `8.8.8.8` | **Internet** | Default system route. Egress works only because the subnet still has default outbound access. |

```bash
source ~/d07.env
for dst in $API_IP 10.20.2.4 10.22.2.4 8.8.8.8; do
  az network watcher show-next-hop -g $RG_VM --vm $WEB --source-ip $WEB_IP --dest-ip $dst \
    --query "{dest:'$dst', type:nextHopType, ip:nextHopIpAddress, route:routeTableId}" -o tsv
done
```
`route` shows `System Route`. Once Day 12 attaches a route table, it shows that table's ID instead, which is how you prove a firewall path.

### 4.4 Connection troubleshoot: a real end-to-end probe from the source VM
Unlike IP flow verify (a simulation against the rules), this sends real TCP probes from the web VM and reports each hop. It needs the **Network Watcher agent** extension on the source VM. The portal offers to install it; the CLI way is:

```bash
source ~/d07.env
az vm extension set -g $RG_VM --vm-name $WEB --publisher Microsoft.Azure.NetworkWatcher --name NetworkWatcherAgentLinux -o none
```

**Network Watcher > Network diagnostic tools > Connection troubleshoot**

| Field | Run 1 | Run 2 |
|---|---|---|
| Source type / VM | Virtual machine / `vm-sc500-web` | same |
| Destination type | Select a virtual machine > `vm-sc500-api` | same |
| Preferred IP version | IPv4 | IPv4 |
| Protocol / Destination port | TCP / **8443** | TCP / **8080** |
| Diagnostic tests | leave all ticked | same |

**Run diagnostic tests.** Expect **Reachable** with latency for 8443, and **Unreachable** for 8080, with the hop detail naming **NetworkSecurityRule** `Deny-Lateral-VNet-Inbound`.

```bash
source ~/d07.env
for p in $PORT_OK $PORT_BAD; do
  az network watcher test-connectivity -g $RG_VM --source-resource $WEB --dest-address $API_IP --dest-port $p \
    --query "{port:'$p', status:connectionStatus, avgLatencyMs:avgLatencyInMs, issues:hops[].issues[].type}" -o jsonc
done
```

---

## Part 5: The overly broad rule: create, detect, remove (15 min)

This is the most common real-world NSG finding: an engineer opens "everything" to debug and never closes it.

### 5.1 Create it (on purpose, briefly)
Write down the time. **`nsg-app` > Inbound security rules > + Add**

| Field | Value |
|---|---|
| Source | **Any** |
| Source port ranges | `*` |
| Destination | **Any** |
| Service / Destination port ranges | Custom / `*` |
| Protocol | Any |
| Action | Allow |
| Priority | `200` |
| Name | `TEMP-Allow-Any-Inbound` |

### 5.2 See the blast radius
Repeat IP flow verify **run C** (internet to API 8443) and **run B** (web to API 8080). Both now say **Access allowed** by `TEMP-Allow-Any-Inbound`. Rule 200 beats rule 4000 and the default deny. The only thing still protecting the API from the internet is that it has no public IP. One `az network public-ip create` later, it is exposed.

```bash
source ~/d07.env
az network watcher test-ip-flow -g $RG_VM --vm $API --direction Inbound --protocol TCP \
  --local $API_IP:$PORT_OK --remote 203.0.113.10:50000 --query "{access:access, rule:ruleName}" -o tsv
# Expect: Allow  securityRules/TEMP-Allow-Any-Inbound
```

### 5.3 Detect it the way a reviewer would
**Resource Graph Explorer** (portal search) > paste and **Run query**. This finds every inbound allow from anywhere, in every NSG you can read:

```kusto
resources
| where type =~ 'microsoft.network/networksecuritygroups'
| mv-expand rule = properties.securityRules
| where rule.properties.direction =~ 'Inbound' and rule.properties.access =~ 'Allow'
| extend src = tostring(rule.properties.sourceAddressPrefix)
| where src in~ ('*', 'Any', 'Internet', '0.0.0.0/0')
| project nsg = name, resourceGroup, rule = tostring(rule.name),
          priority = toint(rule.properties.priority), ports = tostring(rule.properties.destinationPortRange), src
```

```bash
az graph query -q "resources | where type =~ 'microsoft.network/networksecuritygroups' | mv-expand rule = properties.securityRules | where rule.properties.direction =~ 'Inbound' and rule.properties.access =~ 'Allow' | extend src = tostring(rule.properties.sourceAddressPrefix) | where src in~ ('*','Any','Internet','0.0.0.0/0') | project nsg=name, resourceGroup, rule=tostring(rule.name), priority=toint(rule.properties.priority), ports=tostring(rule.properties.destinationPortRange)" -o table
# (first run installs the resource-graph extension) Expect: nsg-app  TEMP-Allow-Any-Inbound  200  *
```

**Defender for Cloud** flags the same pattern with recommendations such as *Management ports should be closed on your virtual machines* and *All network ports should be restricted on network security groups associated with your virtual machine*, but its assessment can take up to 24 hours. Do not wait for it today. Note in your evidence log that Resource Graph found it in seconds and Defender is the continuous control.

### 5.4 Remove it and prove it is gone
**`nsg-app` > Inbound security rules > `TEMP-Allow-Any-Inbound` > Delete > Yes.**

```bash
source ~/d07.env
az network nsg rule delete -g $RG_CORE --nsg-name $NSG -n TEMP-Allow-Any-Inbound 2>/dev/null
az network watcher test-ip-flow -g $RG_VM --vm $API --direction Inbound --protocol TCP \
  --local $API_IP:$PORT_OK --remote 203.0.113.10:50000 --query "{access:access, rule:ruleName}" -o tsv
# Expect: Deny  defaultSecurityRules/DenyAllInBound
```

**Activity log:** `nsg-app` > **Activity log**, filter the last hour. You see *Create or Update Security Rule* and *Delete Security Rule* with your identity and times. That is the audit trail Sentinel alerts on in Day 29.

---

## Part 6: Subnet NSG plus NIC NSG: the combined effect (15 min)

Both levels are evaluated, and traffic must be allowed by **both**. Neither overrides the other.

| Direction | Order | Result |
|---|---|---|
| Inbound | subnet NSG first, then NIC NSG | denied if either denies |
| Outbound | NIC NSG first, then subnet NSG | denied if either denies |

### 6.1 Add a temporary NIC NSG that denies the approved port
**Network security groups > + Create**: RG `rg-sc500-vm-cc`, name `nsg-nic-api-test`, Canada Central. Then **Inbound security rules > + Add**:

| Field | Value |
|---|---|
| Source | Service Tag `VirtualNetwork` |
| Destination | Any |
| Destination port ranges | `8443` |
| Protocol | TCP |
| Action | **Deny** |
| Priority | `100` |
| Name | `Deny-8443-at-NIC` |

Attach it: **`vm-sc500-api` > Networking > Network settings > Network interface > (NIC name) > Settings > Network security group > `nsg-nic-api-test` > Save.**

```bash
source ~/d07.env
az network nsg create -g $RG_VM -n nsg-nic-api-test -l $LOC -o none
az network nsg rule create -g $RG_VM --nsg-name nsg-nic-api-test -n Deny-8443-at-NIC --priority 100 \
  --direction Inbound --access Deny --protocol Tcp --source-address-prefixes VirtualNetwork --destination-port-ranges $PORT_OK -o none
NIC=$(az vm show -g $RG_VM -n $API --query "networkProfile.networkInterfaces[0].id" -o tsv)
az network nic update --ids $NIC --network-security-group nsg-nic-api-test -o none
```

### 6.2 Observe the combined effect
```bash
source ~/d07.env
az vm run-command invoke -g $RG_VM -n $WEB --command-id RunShellScript \
  --scripts "curl -s -o /dev/null -w 'web->api:$PORT_OK  %{http_code}\n' --max-time 5 http://$API_IP:$PORT_OK/ || true" --query "value[0].message" -o tsv
# Expect: 000  (subnet NSG allowed it at rule 100, NIC NSG denied it)
az network watcher test-ip-flow -g $RG_VM --vm $API --direction Inbound --protocol TCP \
  --local $API_IP:$PORT_OK --remote $WEB_IP:50000 --query "{access:access, rule:ruleName}" -o tsv
# Expect: Deny  securityRules/Deny-8443-at-NIC
az network nic list-effective-nsg --ids $NIC --query "value[].{nsg:networkSecurityGroup.id, assoc:association}" -o jsonc
# Expect: TWO entries, one associated to the subnet, one to the network interface
```

In the portal, **Effective security rules** now shows two tabs, one per NSG. Write the combined effect in your evidence log in one line: *"8443 from web is allowed by the subnet NSG and denied by the NIC NSG, so it is denied."*

### 6.3 Remove the NIC NSG
```bash
source ~/d07.env
NIC=$(az vm show -g $RG_VM -n $API --query "networkProfile.networkInterfaces[0].id" -o tsv)
az network nic update --ids $NIC --remove networkSecurityGroup -o none
az network nsg delete -g $RG_VM -n nsg-nic-api-test
az vm run-command invoke -g $RG_VM -n $WEB --command-id RunShellScript \
  --scripts "curl -s -o /dev/null -w 'web->api:$PORT_OK  %{http_code}\n' --max-time 5 http://$API_IP:$PORT_OK/" --query "value[0].message" -o tsv
# Expect: 200 again
```

**Design choice for NCES:** one NSG per subnet, none on NICs. Two levels double the places a rule can hide and make reviews slower. Use NIC NSGs only for a single exceptional host, and document why.

---

## Part 7: Failure test matrix

Fill in **Actual** only from output you saw. If you skipped the VMs, write "not run" rather than the expected value.

| # | Test | Command / place | Expected | Actual |
|---|---|---|---|---|
| 1 | Web to API test port succeeds | 3.4, 4.4 run 1 | `200`, Reachable | |
| 2 | Web to unapproved API port fails | 3.4, 4.4 run 2 | `000`, Unreachable, rule 4000 | |
| 3 | Internet to API fails | 4.1 run C | Denied by `DenyAllInBound`, no public IP | |
| 4 | Load balancer probe to API port is allowed | 4.1 run D | Allowed by rule 3900 | |
| 5 | Network Watcher names the rule | 4.1 | `securityRules/...` or `defaultSecurityRules/...` | |
| 6 | Network Watcher names the next hop | 4.3 | VnetLocal, VNetPeering, None, Internet | |
| 7 | App spoke cannot reach AKS spoke (nontransitive) | 4.3 | `None` for `10.22.2.4` | |
| 8 | Overly broad rule exposes everything while present | 5.2 | Allowed by `TEMP-Allow-Any-Inbound` | |
| 9 | Overly broad rule detected and removed | 5.3, 5.4 | Found by Resource Graph, then Deny again | |
| 10 | Subnet allow + NIC deny = deny | 6.2 | `000`, two NSGs in effective rules | |

---

## Part 8: End of session: delete test VMs, keep NSG and ASGs

**Keep through Day 30:** `nsg-app` and its three rules, `asg-web`, `asg-api`.
**Going on to Day 8 now?** Delete only `vm-sc500-api` and keep `vm-sc500-web` running. Day 8 deletes it.

```bash
source ~/d07.env
az vm delete -g $RG_VM -n $API --yes
az vm delete -g $RG_VM -n $WEB --yes            # skip this line if Day 8 follows now
az sshkey delete -g $RG_VM -n vm-sc500-d07_key --yes 2>/dev/null

# Leftovers that bill or clutter: expect nothing (or only vm-sc500-web's NIC/disk if you kept it)
az resource list -g $RG_VM --query "[].{type:type, name:name}" -o table
az network public-ip list --query "[].{name:name, rg:resourceGroup}" -o table
az network nsg list -g $RG_VM -o table                       # nsg-nic-api-test gone

# Kept objects are intact
az network nsg rule list -g $RG_CORE --nsg-name $NSG --query "sort_by([], &priority)[].{p:priority, name:name, access:access}" -o table
az network asg list -g $RG_CORE --query "[].name" -o tsv
az network nsg rule list -g $RG_CORE --nsg-name $NSG --query "[?name=='TEMP-Allow-Any-Inbound']" -o tsv   # empty
```

Deleting a VM leaves its ASGs empty but intact. The ASG binding to `vnet-app` stays, which is what you want.

**End-of-day cost check:** **Cost Management > Cost analysis**, grouped by **Resource**. Expect a few cents for the two VMs and disks.

---

## Part 9: Bicep replay

Folder: [`IaC/day-07-nsg-asg`](../../IaC/day-07-nsg-asg)

```
main.bicep               subscription scope: creates rg-sc500-d07-bicep-cc and calls the modules
main.bicepparam          cost switch deployTestVms (default false) and the SSH public key
modules/network.bicep    asg-web, asg-api, nsg-app-bicep with rules 100 / 3900 / 4000,
                         vnet-d07-bicep 10.121.0.0/16 with snet-app 10.121.1.0/24
modules/test-vm.bicep    Trusted Launch Ubuntu 24.04 B2ats_v2, no public IP, NIC in one ASG,
                         cloud-init starts HTTP listeners (API VM: 8443 and 8080)
```

Its own group and a non-overlapping VNet, so it never touches the live `nsg-app`. With `deployTestVms = false` the replay is free.

### 9.1 Validate (free)
```bash
source ~/d07.env
cd ~ && (git clone https://github.com/jomojay/SC-500.git 2>/dev/null || (cd SC-500 && git pull))
cd ~/SC-500/IaC/day-07-nsg-asg
az bicep build --file main.bicep --stdout > /dev/null && echo "build OK"
az deployment sub what-if -l $LOC -n d07-bicep -f main.bicep -p main.bicepparam
```

### 9.2 Deploy
Network only (free):
```bash
az deployment sub create -l $LOC -n d07-bicep -f main.bicep -p main.bicepparam
```
With the two test VMs (about 3 cents an hour; create a key first if you have none):
```bash
[ -f ~/.ssh/id_rsa.pub ] || ssh-keygen -t rsa -b 4096 -N "" -f ~/.ssh/id_rsa
az deployment sub create -l $LOC -n d07-bicep -f main.bicep -p main.bicepparam \
  -p deployTestVms=true -p adminPublicKey="$(cat ~/.ssh/id_rsa.pub)"
az deployment sub show -n d07-bicep --query properties.outputs -o jsonc
```

### 9.3 Verify the replay
```bash
RGB=rg-sc500-d07-bicep-cc
az network nsg rule list -g $RGB --nsg-name nsg-app-bicep --query "sort_by([], &priority)[].{p:priority, name:name, access:access}" -o table
# With VMs: the same two tests as Part 3.4, against the replay
API_B=$(az deployment sub show -n d07-bicep --query properties.outputs.apiPrivateIp.value -o tsv)
az vm run-command invoke -g $RGB -n vm-sc500-web-bicep --command-id RunShellScript --scripts "
curl -s -o /dev/null -w '8443 %{http_code}\n' --max-time 5 http://$API_B:8443/
curl -s -o /dev/null -w '8080 %{http_code}\n' --max-time 5 http://$API_B:8080/ || true" --query "value[0].message" -o tsv
# Expect: 8443 200 and 8080 000 (give cloud-init 2 minutes after deployment)
```

### 9.4 Teardown (same session)
```bash
az group delete -n rg-sc500-d07-bicep-cc --yes --no-wait
az group wait -n rg-sc500-d07-bicep-cc --deleted; echo "bicep RG deleted"
```

---

## Part 10: Production notes for network segmentation

**Rules as code, owned by the app team.** Keep each subnet's NSG rules in the same repo as the app, deployed by pipeline, reviewed in pull requests, and checked with `what-if`. ASGs make rules readable ("web to API on 8443") and stable across VM rebuilds and scale sets.

**Explicit lateral deny is the baseline.** Every workload NSG ends with `Deny VirtualNetwork > VirtualNetwork` just above the defaults, plus explicit allows for exactly what the app needs. Remember the host IP `168.63.129.16` is in `VirtualNetwork`: re-allow `AzureLoadBalancer` where an internal load balancer probes, and never block outbound to `168.63.129.16` (DHCP, DNS, health and the VM agent depend on it).

**Organization-wide guardrails** that a subscription owner cannot override belong in **Azure Virtual Network Manager security admin rules** (Day 12): for example, *always deny inbound 22/3389 from Internet* and *always deny SMB 445 outbound*. NSGs then handle app-specific rules underneath.

**Policy and review.**
- Azure Policy: *Subnets should be associated with a Network Security Group*, *Management ports should be closed on your virtual machines*, *Network interfaces should not have public IPs*, and a custom deny on rules whose source is `*`/`Internet` with destination ports other than 80/443.
- Schedule the Part 5 Resource Graph query in a workbook or Logic App and send the findings to the owning team.
- Sentinel analytics on `Microsoft.Network/networkSecurityGroups/securityRules/write` where the new rule allows `*` inbound.

**Visibility.** Enable **VNet flow logs** (NSG flow logs can no longer be created and retire on 30 September 2027) with **Traffic analytics** into the Sentinel workspace. Flow logs show what *actually* flowed, which complements Network Watcher's *what would* answers. Keep **Connection monitor** for synthetic checks of critical paths, such as app to SQL private endpoint on 1433.

**Know the limits.** NSGs are layer 3/4 only: no FQDNs, no TLS inspection, no IDPS. Use Azure Firewall (Premium for TLS inspection and IDPS) for egress filtering and east-west inspection between spokes, and the Application Gateway WAF (Day 13) for layer 7 on ingress.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| Cannot pick an ASG in a rule, or "ASGs must be in the same VNet" | The ASG is already bound to another VNet by an earlier NIC | Use ASGs only for NICs in `vnet-app`; create a new pair for other VNets |
| Adding a NIC to an ASG fails | ASG in another region | Recreate it in Canada Central |
| `web->api:8443` returns `000` | Listener not started, wrong IP, NIC not in the ASG, or a leftover NIC NSG | Re-run 3.3 (expect local 200), check 3.2 output, check `nicNsg null` |
| IP flow verify or next hop errors "VM not running" | VM stopped or deallocated | Start the VM |
| Connection troubleshoot "agent not installed" | Network Watcher agent missing | Run the `az vm extension set` line in 4.4 |
| Run Command hangs or returns nothing | VM agent not ready yet, or the extension is busy | Wait 2 minutes after creation; run one command at a time per VM |
| `az vm create` rejects `Ubuntu2404` | Older CLI | Use `--image Canonical:ubuntu-24_04-lts:server:latest` |
| Size `Standard_B2ats_v2` unavailable | Regional capacity | Use `Standard_B2als_v2` (about US$0.04/hr) and update `SIZE` |
| A later lab's VM in `snet-app` became unreachable from Bastion | Rule 4000 blocks the hub too | Add an allow from `10.20.1.0/26` (Bastion subnet) on 22 at priority 3000 |

---

## Evidence checklist

Copy [`templates/evidence-log.md`](../../templates/evidence-log.md) to `labs/completed/day-7.md` (or add a "redo" section) and attach:

- [ ] Cost checkpoint at start and end, plus the VM price from Review + create
- [ ] `nsg-app` attached to `snet-app` (0.3)
- [ ] ASG list and NIC-to-ASG membership
- [ ] `nsg-app` rule table: 100 / 3900 / 4000, with your reason for each priority
- [ ] IP flow verify results A to D, with rule names
- [ ] Effective security rules, including the expanded `VirtualNetwork` prefix list
- [ ] Next hop table, including **None** for the AKS spoke
- [ ] Connection troubleshoot: Reachable on 8443, Unreachable on 8080 with the blocking rule
- [ ] Overly broad rule: before / during / after IP flow verify, Resource Graph result, activity log entries
- [ ] Subnet + NIC NSG combined-effect line and the two-NSG effective rules screenshot
- [ ] Failure test matrix filled in from real output only
- [ ] Test VMs deleted (or `vm-sc500-web` kept for Day 8), Bicep RG deleted, no public IPs

Redact subscription and tenant IDs. Never include the private key.

---

## Sources

- [Network security groups: how rules are evaluated](https://learn.microsoft.com/azure/virtual-network/network-security-group-how-it-works) · [NSG overview and default rules](https://learn.microsoft.com/azure/virtual-network/network-security-groups-overview)
- [Application security groups](https://learn.microsoft.com/azure/virtual-network/application-security-groups) · [Service tags (VirtualNetwork, AzureLoadBalancer)](https://learn.microsoft.com/azure/virtual-network/service-tags-overview) · [What is IP address 168.63.129.16](https://learn.microsoft.com/azure/virtual-network/what-is-ip-address-168-63-129-16)
- [IP flow verify](https://learn.microsoft.com/azure/network-watcher/ip-flow-verify-overview) · [Effective security rules](https://learn.microsoft.com/azure/network-watcher/effective-security-rules-overview) · [Next hop](https://learn.microsoft.com/azure/network-watcher/next-hop-overview) · [Connection troubleshoot](https://learn.microsoft.com/azure/network-watcher/connection-troubleshoot-overview) · [Network Watcher agent](https://learn.microsoft.com/azure/network-watcher/network-watcher-agent-linux)
- [Network Watcher pricing (1,000 free diagnostic checks per month)](https://azure.microsoft.com/pricing/details/network-watcher/) · [VNet flow logs](https://learn.microsoft.com/azure/network-watcher/vnet-flow-logs-overview)
- [Azure Resource Graph queries for networking](https://learn.microsoft.com/azure/governance/resource-graph/samples/samples-by-category) · [Virtual Network Manager security admin rules](https://learn.microsoft.com/azure/virtual-network-manager/concept-security-admins)
- [Default outbound access](https://learn.microsoft.com/azure/virtual-network/ip-services/default-outbound-access)
