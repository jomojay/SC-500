# Day 6 Guided Lab: Hub-spoke network foundation

> Companion to [`labs/day-06-network-foundation.md`](../day-06-network-foundation.md). Every objective in that lab is covered here as click-by-click portal steps, verification commands, a Bicep replay and production notes.
> Checked against Microsoft Learn on **2026-12-05**. Portal labels drift over time. If a label differs, search the blade for the setting name used here.

| | |
|---|---|
| **Time** | About 75 minutes (reference lane 30 minutes) |
| **Region** | Canada Central (`canadacentral`) |
| **Estimated cost** | **US$0.** VNets, subnets, NSGs, route tables and same-region peering have no hourly charge. Peering data is billed per GB, and this lab moves almost none. |
| **Biggest risk** | Re-running `IaC/networking-foundations` with `az deployment sub create` against the **live** `rg-sc500-core-cc`. The template declares subnets inline and NSGs with empty rule lists, so it tries to remove subnets added later (`snet-appgw` from Day 13, `snet-vm` from Day 14) and wipes the custom rules Day 7 added to `nsg-app`. Use `what-if` only against the live group ([Part 7](#part-7-bicep-replay)). Second risk: ticking **Azure Firewall** or **Azure Bastion** on the VNet wizard's Security tab (about US$30/day and US$7/day). |

> **You already completed Day 6.** The live network in `rg-sc500-core-cc` stays through Day 30, and this guide never asks you to delete or change it. Pick a lane:
>
> - **Reference lane:** walk the portal steps as *checks* against the live objects, then do Parts 3, 4 and 7.1. Nothing is created.
> - **Redo lane:** build the same design by hand in a throwaway group, `rg-sc500-d06-redo-cc`, using the same names, then delete that group. Same names in a different resource group are allowed. Overlapping address spaces are fine as long as you never peer the copy with the live network.

---

## Contents

0. [Prep (10 min)](#part-0-prep-10-min)
1. [The address plan and why it looks like this (10 min)](#part-1-the-address-plan-and-why-it-looks-like-this-10-min)
2. [Portal build: NSGs, three VNets, peering, route tables (35 min)](#part-2-portal-build-nsgs-three-vnets-peering-route-tables-35-min)
3. [Network flow table (10 min)](#part-3-network-flow-table-10-min)
4. [Prove the topology and that peering is nontransitive (10 min)](#part-4-prove-the-topology-and-that-peering-is-nontransitive-10-min)
5. [Failure test matrix](#part-5-failure-test-matrix)
6. [End of session: delete the redo group, keep the live network](#part-6-end-of-session-delete-the-redo-group-keep-the-live-network)
7. [Bicep replay](#part-7-bicep-replay)
8. [Production notes for hub-spoke networks](#part-8-production-notes-for-hub-spoke-networks)
9. [Troubleshooting](#troubleshooting) and [evidence checklist](#evidence-checklist)

---

## Objective map

| Lab objective (from `day-06-network-foundation.md`) | Where it is done | Evidence |
|---|---|---|
| Hub `10.20.0.0/16`, app spoke `10.21.0.0/16`, AKS spoke `10.22.0.0/16` | 1, 2.2 to 2.4 | `az network vnet list` table |
| Named subnets, exact `AzureFirewallSubnet` and `AzureBastionSubnet` names | 2.2, 2.3, 2.4 | Subnet list per VNet |
| No NSG on the private-endpoint subnet, PE network policies left disabled | 2.3 | `privateEndpointNetworkPolicies: Disabled`, `nsg: null` |
| `nsg-app`, `nsg-shared`, `nsg-aks` with no custom rules, attached to their subnets | 2.1 to 2.4 | NSG list with subnet IDs |
| Hub peered to both spokes, no gateway transit | 2.5 | Peering list: `Connected`, `allowGatewayTransit false` |
| Route tables that document the inspection path, propagation disabled, not associated | 2.6 | `disableBgpRoutePropagation true`, `subnets: null` |
| Deploy into existing `rg-sc500-core-cc` from IaC | 7 | `what-if` output against live, replay deployment in its own group |
| Network flow table | 3 | Completed table in your evidence log |
| Verification commands from the lab | 2.7 | Command output |
| Network Watcher topology, explain nontransitive peering | 4 | Topology screenshot and a written explanation |
| No Firewall, Bastion, NAT Gateway, VPN Gateway or Virtual WAN today | 2.2, 6 | Empty paid-resource query |

---

## Budget and cost estimate

| Item | Price | Lab usage | Estimate |
|---|---|---|---:|
| Virtual networks, subnets, NSGs, route tables, ASGs | free | 3 VNets (6 in the redo lane) | US$0 |
| VNet peering, same region | per GB in and out (about US$0.01/GB each way) | no workload traffic today | US$0 |
| Network Watcher topology, `what-if`, `bicep build` | free | | US$0 |
| Bicep replay group (Part 7.2) | free (same objects) | deleted the same session | US$0 |
| **Total** | | | **US$0** |

**Rules for this lab**

1. Run the [cost checkpoint](../../docs/cost-control.md) at the start and end.
2. On every VNet wizard, leave **Azure Bastion**, **Azure Firewall** and **Azure DDoS Network Protection** **off**. DDoS Network Protection alone is about US$2,944/month.
3. Never run `az deployment sub create` for `networking-foundations` against `rg-sc500-core-cc` again. `what-if` is safe.

---

## Architecture you will build

```mermaid
flowchart LR
    subgraph hub["vnet-hub 10.20.0.0/16"]
      FW["AzureFirewallSubnet 10.20.0.0/26<br/>(empty: Day 12 burst only)"]
      BAS["AzureBastionSubnet 10.20.1.0/26<br/>(empty)"]
      SH["snet-shared 10.20.2.0/24<br/>nsg-shared"]
    end
    subgraph app["vnet-app 10.21.0.0/16"]
      A1["snet-app 10.21.1.0/24<br/>nsg-app"]
      A2["snet-integration 10.21.2.0/24<br/>(App Service VNet integration)"]
      A3["snet-private-endpoints 10.21.3.0/24<br/>no NSG, PE policies Disabled"]
    end
    subgraph aks["vnet-aks 10.22.0.0/16"]
      K1["snet-aks 10.22.2.0/23<br/>nsg-aks"]
    end
    hub <-->|"hub-to-app / app-to-hub<br/>no gateway transit"| app
    hub <-->|"hub-to-aks / aks-to-hub<br/>no gateway transit"| aks
    app -. "no peering: app cannot reach aks (nontransitive)" .- aks
    RT1["rt-future-inspection-app<br/>(not associated)"] -.-> app
    RT2["rt-future-inspection-aks<br/>(not associated)"] -.-> aks
```

Later days add to this: Day 13 adds `snet-appgw 10.21.4.0/24`, Day 14 adds `snet-vm 10.21.5.0/24` (removed on Day 15), Day 16 uses `snet-aks`, and Day 17 adds `snet-aks-pe 10.22.4.0/27`.

---

## Part 0: Prep (10 min)

### 0.1 Cost checkpoint
Open **Cost Management > Cost analysis > Daily costs** and fill in the checkpoint block in your evidence log.

### 0.2 Cloud Shell variables
Open **Cloud Shell (Bash)** from the portal top bar. Save the variables to a file, because Cloud Shell forgets them when it times out:

```bash
cat > ~/d06.env <<'EOF2'
export LOC=canadacentral
export RG_CORE=rg-sc500-core-cc          # live network, keep
export RG_REDO=rg-sc500-d06-redo-cc      # redo lane only, delete today
export RG_BICEP=rg-sc500-d06-bicep-cc    # Bicep replay, delete today
EOF2
source ~/d06.env      # run this again every time Cloud Shell restarts
```

### 0.3 Inventory the live network (read-only)
```bash
source ~/d06.env
az network vnet list -g $RG_CORE --query "[].{vnet:name, space:join(',',addressSpace.addressPrefixes)}" -o table
for v in vnet-hub vnet-app vnet-aks; do
  echo "== $v"
  az network vnet subnet list -g $RG_CORE --vnet-name $v \
    --query "[].{subnet:name, prefix:addressPrefix, nsg:networkSecurityGroup.id, rt:routeTable.id, pePolicies:privateEndpointNetworkPolicies, defaultOutbound:defaultOutboundAccess}" -o table
done
az network nsg list -g $RG_CORE --query "[].{nsg:name, customRules:length(securityRules)}" -o table
```

**What you want to see:** the three VNets with the address spaces above, the subnets from the diagram plus anything a later day added (`snet-appgw`, `snet-aks-pe`), and custom rule counts that match what Day 7 added to `nsg-app`. Write the subnet list in your evidence log. **Part 7.1 relies on it.**

> The lab text calls the hub `vnet-sc500-hub`. The IaC, and therefore your live network, uses **`vnet-hub`**. This guide uses the real name.

### 0.4 Redo lane only: create the throwaway group
```bash
source ~/d06.env
az group create -n $RG_REDO -l $LOC --tags project=sc500-30d day=06 lifetime=delete-same-session -o table
```

---

## Part 1: The address plan and why it looks like this (10 min)

Read this before clicking. Every choice here shows up again in later labs.

| Network | CIDR | Subnet | Range | Why |
|---|---|---|---|---|
| `vnet-hub` | `10.20.0.0/16` | `AzureFirewallSubnet` | `10.20.0.0/26` | Exact name required by Azure Firewall. /26 is the minimum, so the firewall can scale out. |
| | | `AzureBastionSubnet` | `10.20.1.0/26` | Exact name required by Azure Bastion (Basic and above). /26 minimum. |
| | | `snet-shared` | `10.20.2.0/24` | Shared services later: DNS Private Resolver, jump hosts, build agents. |
| `vnet-app` | `10.21.0.0/16` | `snet-app` | `10.21.1.0/24` | VM/container workloads of the application. Gets `nsg-app`. |
| | | `snet-integration` | `10.21.2.0/24` | App Service / Functions **outbound** VNet integration. It gets delegated to `Microsoft.Web/serverFarms` when first used, so nothing else may live here. |
| | | `snet-private-endpoints` | `10.21.3.0/24` | Private endpoints for Storage (Day 8), Key Vault (Day 10), SQL (Day 11). |
| `vnet-aks` | `10.22.0.0/16` | `snet-aks` | `10.22.2.0/23` | AKS nodes (Day 16). /23 gives room for node scale-out. |

Three rules drive the plan:

1. **No overlap anywhere.** Peering refuses overlapping ranges, and a future VPN to an office cannot route overlapping ranges either. Each spoke gets its own /16 from one 10.20-10.29 block, which leaves room for more spokes.
2. **Reserved names are exact and case-sensitive.** `AzureFirewallSubnet` and `AzureBastionSubnet` cannot carry an NSG of your design on day one (Firewall rejects an NSG, and Bastion requires a specific rule set). Leave both without an NSG.
3. **Subnets of equal size where possible.** /24s are simple to reason about in NSG rules and in flow logs.

> `docs/architecture.md` lists `snet-aks 10.22.1.0/23`. That is not a valid /23 boundary (a /23 must start on an even third octet), so the IaC uses `10.22.2.0/23`. Trust the IaC.

---

## Part 2: Portal build: NSGs, three VNets, peering, route tables (35 min)

**Redo lane:** create everything in `rg-sc500-d06-redo-cc`.
**Reference lane:** open each object in `rg-sc500-core-cc` and check the values in the tables. Do not click **Save** on anything.

### 2.1 Create the three NSGs first
You attach NSGs while creating subnets, so they must exist first.

**Network security groups > + Create**, three times:

| Setting | Value |
|---|---|
| Resource group | `rg-sc500-d06-redo-cc` (redo) |
| Name | `nsg-app`, then `nsg-shared`, then `nsg-aks` |
| Region | **Canada Central** (an NSG can only attach to a subnet in its own region) |

**Review + create > Create.** Add **no** rules. Open one NSG and look at **Inbound security rules** with **Default rules** shown. Note the three you get for free:

| Priority | Name | Effect |
|---|---|---|
| 65000 | `AllowVnetInBound` | Anything in the `VirtualNetwork` tag (the VNet, **peered VNets**, on-premises, and the host IP 168.63.129.16) can reach anything on any port. |
| 65001 | `AllowAzureLoadBalancerInBound` | Azure load balancer health probes. |
| 65500 | `DenyAllInBound` | Everything else, including the internet. |

Rule 65000 is why an empty NSG does **not** segment spokes from each other once you add a hub firewall later. Day 7 adds the rules that fix that.

```bash
source ~/d06.env
az network nsg list -g $RG_REDO --query "[].{nsg:name, location:location, customRules:length(securityRules)}" -o table
# Expect: three NSGs, canadacentral, customRules 0
```

### 2.2 Create the hub VNet
**Virtual networks > + Create**

| Tab | Setting | Value |
|---|---|---|
| Basics | Resource group / Name / Region | `rg-sc500-d06-redo-cc` / `vnet-hub` / **Canada Central** |
| Security | Virtual network encryption | Off |
| | **Enable Azure Bastion** | **Off** |
| | **Enable Azure Firewall** | **Off** |
| | **Enable Azure DDoS Network Protection** | **Off** |
| IP addresses | IPv4 address space | Replace the default with **`10.20.0.0/16`** |
| | Subnets | **Delete** the proposed `default` subnet, then add the three below |

**+ Add a subnet**, three times:

| Subnet purpose | Name | Starting address / size | Private subnet | NSG |
|---|---|---|---|---|
| **Azure Firewall** | `AzureFirewallSubnet` (filled in for you) | `10.20.0.0` / **/26** | leave the default | none (field greyed out) |
| **Azure Bastion** | `AzureBastionSubnet` (filled in for you) | `10.20.1.0` / **/26** | leave the default | none |
| Default | `snet-shared` | `10.20.2.0` / **/24** | **Enabled** (no default outbound access) | **`nsg-shared`** |

Choosing the **Subnet purpose** is the safe way to get the reserved names exactly right. Leave **Route table**, **Service endpoints** and **Delegation** empty.

> **Private subnet.** Since 31 March 2026, new VNets default to *private* subnets (`defaultOutboundAccess: false`): VMs get no implicit internet egress. Your live network was deployed from IaC with an older API version, so its subnets show `defaultOutboundAccess: null`, which means implicit outbound is **allowed**. Day 14 relies on that. Production keeps subnets private and egresses through NAT Gateway or Azure Firewall.

**Review + create.** Confirm the summary shows **no** Bastion, Firewall or DDoS, then **Create**.

### 2.3 Create the app spoke
**Virtual networks > + Create**: name `vnet-app`, same group and region, Security tab all **off**, address space **`10.21.0.0/16`**, delete `default`, then add:

| Name | Range | NSG | Other settings |
|---|---|---|---|
| `snet-app` | `10.21.1.0/24` | **`nsg-app`** | Private subnet Enabled |
| `snet-integration` | `10.21.2.0/24` | none | Leave delegation **empty**. Day 13 delegates it when an App Service plan integrates. |
| `snet-private-endpoints` | `10.21.3.0/24` | **none** | **Private endpoint network policy: Disabled** |

**Why no NSG on the private-endpoint subnet?** With PE network policies **Disabled** (the default), NSGs and route tables are **not enforced** on private endpoint traffic. An attached NSG would look like a control while doing nothing. When you want NSG enforcement on endpoints, you set the policy to **Network security groups** (or **Enabled** for NSG plus UDR) and then attach a deliberate NSG. The lab asks you not to do that until you mean it.

### 2.4 Create the AKS spoke
Name `vnet-aks`, address space **`10.22.0.0/16`**, delete `default`, add one subnet:

| Name | Range | NSG |
|---|---|---|
| `snet-aks` | `10.22.2.0/23` | **`nsg-aks`** |

Do not create `snet-aks-pe` here. Day 17 adds it when it is needed.

**Check 2.2 to 2.4:**
```bash
source ~/d06.env
RG=$RG_REDO     # reference lane: RG=$RG_CORE
az network vnet list -g $RG --query "[].{vnet:name, space:join(',',addressSpace.addressPrefixes)}" -o table
az network vnet subnet show -g $RG --vnet-name vnet-app -n snet-private-endpoints \
  --query "{prefix:addressPrefix, nsg:networkSecurityGroup, pePolicies:privateEndpointNetworkPolicies}" -o jsonc
# Expect: nsg null, pePolicies "Disabled"
az network nsg list -g $RG --query "[].{nsg:name, attachedTo:join(',', subnets[].id)}" -o table
# Expect: each NSG attached to exactly one subnet: nsg-app>snet-app, nsg-shared>snet-shared, nsg-aks>snet-aks
```

### 2.5 Peer the hub to each spoke
Peering is always two links, one in each VNet. The portal creates both in one form.

**Virtual networks > `vnet-hub` > Settings > Peerings > + Add**

| Section | Setting | Value |
|---|---|---|
| **Remote virtual network summary** | Peering link name | `app-to-hub` |
| | Virtual network deployment model | Resource Manager |
| | Subscription / Virtual network | yours / **`vnet-app`** |
| **Remote virtual network peering settings** | Allow 'vnet-app' to access 'vnet-hub' | **Ticked** |
| | Allow 'vnet-app' to receive forwarded traffic from 'vnet-hub' | **Ticked** |
| | Allow gateway or route server in 'vnet-app' to forward traffic to 'vnet-hub' | Unticked |
| | Enable 'vnet-app' to use 'vnet-hub's remote gateway or route server | **Unticked** |
| **Local virtual network summary** | Peering link name | `hub-to-app` |
| **Local virtual network peering settings** | Allow 'vnet-hub' to access 'vnet-app' | **Ticked** |
| | Allow 'vnet-hub' to receive forwarded traffic from 'vnet-app' | **Ticked** |
| | Allow gateway or route server in 'vnet-hub' to forward traffic to 'vnet-app' | **Unticked** (this is *gateway transit*) |
| | Enable 'vnet-hub' to use 'vnet-app's remote gateway or route server | Unticked |

**Add.** Repeat with remote network **`vnet-aks`**, link names `aks-to-hub` and `hub-to-aks`, same ticks.

What each setting means:
- **Access** is the peering itself. Untick it and the link exists but carries nothing.
- **Forwarded traffic** lets a spoke accept packets that did not originate in the hub, such as packets a hub firewall forwards from the other spoke. It does nothing until Day 12 puts a firewall in the hub with route tables, and it is what makes that design possible.
- **Gateway transit / remote gateways** share a VPN or ExpressRoute gateway in the hub with the spokes. No gateway exists, and enabling *use remote gateways* without one fails anyway.

```bash
source ~/d06.env
RG=$RG_REDO     # reference lane: RG=$RG_CORE
az network vnet peering list -g $RG --vnet-name vnet-hub \
  --query "[].{name:name, state:peeringState, sync:peeringSyncLevel, fwd:allowForwardedTraffic, gwTransit:allowGatewayTransit, remoteGw:useRemoteGateways}" -o table
# Expect: hub-to-app and hub-to-aks | Connected | FullyInSync | True | False | False
```

### 2.6 Route tables for the future inspection path
**Route tables > + Create**, twice:

| Setting | Value |
|---|---|
| Resource group / Region | `rg-sc500-d06-redo-cc` / Canada Central |
| Name | `rt-future-inspection-app`, then `rt-future-inspection-aks` |
| **Propagate gateway routes** | **No** |

**Create.** Add **no routes** and **no subnet associations**.

Why empty and unattached? A route such as `0.0.0.0/0 > Virtual appliance 10.20.0.4` sends traffic to a firewall IP that does not exist today, and every workload in the subnet loses connectivity (a black hole). The tables exist so the inspection path is documented and ready. Day 12 adds a test route during its short Firewall burst and removes it again. Propagation is off so that, once a VPN gateway exists, on-premises routes learned by BGP cannot bypass the firewall.

```bash
source ~/d06.env
RG=$RG_REDO     # reference lane: RG=$RG_CORE
az network route-table list -g $RG --query "[].{rt:name, disableBgp:disableBgpRoutePropagation, routes:length(routes), subnets:subnets}" -o table
# Expect: both tables | True | 0 | None (not associated)
```

### 2.7 Run the lab's own verification commands
```bash
az network vnet list --query "[].{name:name,address:addressSpace.addressPrefixes,rg:resourceGroup}" --output table
az network vnet peering list --resource-group rg-sc500-core-cc --vnet-name vnet-hub --output table
```
In the redo lane you now see each VNet twice, once per group. That is expected and harmless.

---

## Part 3: Network flow table (10 min)

The lab gives the decisions. Complete it with **which control enforces each row and on which day**, so the table becomes a test plan instead of a wish list.

| Source | Destination | Port | Decision | Reason | Enforced by (day) |
|---|---|---:|---|---|---|
| Partner internet | WAF ingress | 443 | Allow | public service | Application Gateway WAF listener (13) |
| App subnet | SQL private endpoint | 1433 | Allow | application data | Private endpoint + SQL deny public (8, 11); PE NSG only if PE policies enabled |
| App subnet | Key Vault private endpoint | 443 | Allow | secret retrieval | Private endpoint + Key Vault RBAC (8, 10) |
| AKS subnet | Foundry / API gateway | 443 | Allow | AI inference | Egress via Firewall FQDN rule in production (12), APIM auth (25) |
| Any workload | Management subnet | Any | Deny | prevent reverse administration | NSG deny rule on the management subnet; Bastion only from `AzureBastionSubnet` (7, 14) |
| Internet | Data subnet / endpoints | Any | Deny | no public data plane | No public IPs, `publicNetworkAccess: Disabled` on Storage, KV, SQL (8 to 11) |
| App spoke | AKS spoke | Any | Deny by default | separate trust zones | No spoke-to-spoke peering (6); Firewall rules if ever needed (12) |
| Web tier | API tier | 8443 | Allow only this | least privilege inside a subnet | ASG rule in `nsg-app` (7) |

Add the last two rows yourself. They are the flows people forget.

---

## Part 4: Prove the topology and that peering is nontransitive (10 min)

### 4.1 Network Watcher topology
Network Watcher is enabled automatically per region (its resource lives in `NetworkWatcherRG`). Confirm, then open the view:

```bash
az network watcher list --query "[?location=='canadacentral'].{name:name, rg:resourceGroup, state:provisioningState}" -o table
```

1. Portal search **Network Watcher > Monitoring > Topology**.
2. **Scope:** your subscription, resource group **`rg-sc500-core-cc`**, region Canada Central. **Apply**.
3. Expand the three VNets. You see the hub with two peering lines and **no line between `vnet-app` and `vnet-aks`**. Select a VNet to see its subnets, NSGs and route tables.
4. **Download topology** (SVG) for your evidence log.

### 4.2 Nontransitive peering in one sentence and one command
Peering connects exactly two VNets. `vnet-app` learns the routes for `10.20.0.0/16` (the hub) and nothing else, so a packet from `vnet-app` to `10.22.x.x` has no route and is dropped, even though both spokes peer with the same hub.

```bash
source ~/d06.env
for v in vnet-app vnet-aks; do
  echo "== peerings of $v"
  az network vnet peering list -g $RG_CORE --vnet-name $v --query "[].{name:name, remote:remoteVirtualNetwork.id, remotePrefixes:join(',',remoteAddressSpace.addressPrefixes)}" -o table
done
# Expect: each spoke lists ONE peering, to vnet-hub (10.20.0.0/16). No 10.22 prefix appears under vnet-app.
```

To make spoke-to-spoke traffic work you would choose one of: a firewall or NVA in the hub with route tables in both spokes (forwarded traffic is already allowed, which is what Day 12 does), Azure Virtual Network Manager connectivity configuration, or a direct spoke peering. The NCES design chooses the first, because it inspects the traffic.

> **Packet-level proof** needs a running NIC, so it is in Day 7: **Network Watcher > Next hop** from `vm-sc500-web` to `10.22.2.4` returns **None**. Do not claim it here.

---

## Part 5: Failure test matrix

All free. Run them in the redo lane (or with read-only commands in the reference lane).

| # | Test | How | Expected | Actual |
|---|---|---|---|---|
| 1 | An empty NSG does not segment | Open `nsg-app` > **Inbound security rules**, show default rules | `65000 AllowVnetInBound`, source `VirtualNetwork` (includes peered VNets): Day 7 must add an explicit deny | |
| 2 | Overlapping peering is refused | Redo lane: **redo `vnet-app` > Peerings > + Add**, remote network = the **live** `vnet-app` in `rg-sc500-core-cc` (both `10.21.0.0/16`). Read the validation error, then **Cancel**. | Refused: address spaces overlap. Never force it. | |
| 3 | Gateway transit cannot be used without a gateway | Edit a redo spoke peering and tick **Enable ... to use ... remote gateway**, **Save** | Error: the remote VNet has no gateway. Untick. | |
| 4 | Route tables carry no live routes | 2.6 query | `routes 0`, `subnets None` | |
| 5 | No NSG on the PE subnet | 2.4 check | `nsg null`, `pePolicies Disabled` | |
| 6 | Spokes are not peered to each other | 4.2 | one peering per spoke | |
| 7 | No paid network resources exist | Part 6 query | empty | |

---

## Part 6: End of session: delete the redo group, keep the live network

**Keep through Day 30:** everything in `rg-sc500-core-cc`. **Delete:** only `rg-sc500-d06-redo-cc` (redo lane) and `rg-sc500-d06-bicep-cc` (Part 7).

```bash
source ~/d06.env
az group delete -n $RG_REDO --yes --no-wait 2>/dev/null
az group delete -n $RG_BICEP --yes --no-wait 2>/dev/null
az group wait -n $RG_REDO --deleted 2>/dev/null; az group wait -n $RG_BICEP --deleted 2>/dev/null
az group list --query "[?starts_with(name,'rg-sc500-d06')].name" -o tsv        # expect nothing

# Nothing paid in the network today
az network firewall list -o table 2>/dev/null
az network bastion list --query "[].{name:name, sku:sku.name}" -o table
az network nat gateway list -o table
az network vnet-gateway list -g $RG_CORE -o table
az network vwan list -o table 2>/dev/null
# Expect: all empty (a Bastion Developer from Day 14 is fine; it is free)

# Live network untouched
az network vnet list -g $RG_CORE --query "[].name" -o tsv     # vnet-hub, vnet-app, vnet-aks
```

---

## Part 7: Bicep replay

Folder: [`IaC/networking-foundations`](../../IaC/networking-foundations) (shared by Days 6 to 8, unchanged by this guide)

```
main.bicep               subscription scope; deploys the modules into the group named in resourceGroupName
main.parameters.json     resourceGroupName = rg-sc500-core-cc, location = canadacentral
hub-vnet.bicep           nsg-shared + vnet-hub (AzureFirewallSubnet, AzureBastionSubnet, snet-shared)
app-vnet.bicep           nsg-app + vnet-app (snet-app, snet-integration, snet-private-endpoints)
aks-vnet.bicep           nsg-aks + vnet-aks (snet-aks)
routetables.bicep        rt-future-inspection-app / -aks, propagation off, no routes
peerings.bicep           hub-to-app, app-to-hub, hub-to-aks, aks-to-hub (forwarded traffic on, no gateway transit)
main.json                compiled ARM version of main.bicep
```

### 7.1 What-if against the live group (read-only, the important lesson)
```bash
source ~/d06.env
cd ~ && (git clone https://github.com/jomojay/SC-500.git 2>/dev/null || (cd SC-500 && git pull))
cd ~/SC-500/IaC/networking-foundations
az bicep build --file main.bicep --stdout > /dev/null && echo "build OK"
az deployment sub what-if -l $LOC -n d06-whatif -f main.bicep -p @main.parameters.json
```

Read the output carefully. You will typically see:

| What-if line | Meaning |
|---|---|
| `~ vnet-app ... subnets: - snet-appgw` (Day 13) or other subnets you added by hand | The template declares the VNet's **whole** subnet list. Applying it would try to **delete** subnets it does not know about, and fail if they are in use. |
| `~ nsg-app ... securityRules: - Allow-Web-to-Api-8443 ...` (Day 7) | The NSG declares `securityRules: []`. Applying it would **wipe** the Day 7 rules. |
| `= / ~ peerings, route tables` with only noise (`etag`, read-only fields) | No real change. |

This is **configuration drift**: the portal and later labs changed the network, and the template was not updated. **Do not run `create` here.** The production fix is in [Part 8](#part-8-production-notes-for-hub-spoke-networks). Copy the what-if output into your evidence log.

### 7.2 Deploy the same template into its own group (free)
The template takes the target group as a parameter, so it can build an identical copy elsewhere:

```bash
source ~/d06.env
cd ~/SC-500/IaC/networking-foundations
az group create -n $RG_BICEP -l $LOC --tags project=sc500-30d day=06 lifetime=delete-same-session -o none
az deployment sub create -l $LOC -n d06-bicep -f main.bicep \
  -p @main.parameters.json -p resourceGroupName=$RG_BICEP
```

The second `-p` overrides only `resourceGroupName`. The group must exist first, because this template does not create it.

### 7.3 Verify the replay
```bash
source ~/d06.env
az network vnet list -g $RG_BICEP --query "[].{vnet:name, space:join(',',addressSpace.addressPrefixes), subnets:length(subnets)}" -o table
# Expect: vnet-hub 3 subnets, vnet-app 3, vnet-aks 1
az network vnet peering list -g $RG_BICEP --vnet-name vnet-hub --query "[].{name:name, state:peeringState, gwTransit:allowGatewayTransit}" -o table
az network route-table list -g $RG_BICEP --query "[].{rt:name, disableBgp:disableBgpRoutePropagation, subnets:subnets}" -o table
# Run what-if against the replay group: expect no real changes (only noise), because nothing drifted there
az deployment sub what-if -l $LOC -n d06-whatif2 -f main.bicep -p @main.parameters.json -p resourceGroupName=$RG_BICEP
```

### 7.4 Teardown (same session)
```bash
az group delete -n rg-sc500-d06-bicep-cc --yes --no-wait
az group wait -n rg-sc500-d06-bicep-cc --deleted; echo "bicep RG deleted"
```

---

## Part 8: Production notes for hub-spoke networks

**One source of truth for each VNet.** Declare every subnet in the VNet template, including ones added by later projects (Day 13's `snet-appgw` belongs in `app-vnet.bicep`). Deploy through a pipeline with `what-if` as a required, reviewed step and a policy that blocks portal changes to the connectivity subscription. Subnets declared as separate child resources look tempting, but redeploying the parent VNet still reconciles the list, so keep them inline and complete.

**Hub services.** In production the hub carries Azure Firewall (Premium for TLS inspection and IDPS), Bastion (Standard or Premium), VPN or ExpressRoute gateways, and **Azure DNS Private Resolver** for private endpoint resolution from on-premises. Spokes get a route table `0.0.0.0/0 > firewall` plus routes for the other spokes, with **Propagate gateway routes = No**.

**Scale.** Beyond a handful of spokes, use **Azure Virtual Network Manager**: connectivity configurations create hub-spoke peerings automatically from network groups, **security admin rules** enforce org-wide denies that a spoke owner cannot override (Day 12), and its **IPAM** pools allocate non-overlapping CIDRs. Compare **Virtual WAN** when you have many branches.

**Guardrails as Azure Policy.**
- *Subnets should be associated with a Network Security Group* (audit or deny, with exemptions for the reserved subnets and PE subnets by design).
- *Network interfaces should not have public IPs* and *Deny creation of public IPs* outside the hub.
- *Subnets should be private* (no default outbound access).
- Deny VNet peering that is not to the approved hub, using a custom policy on `Microsoft.Network/virtualNetworks/virtualNetworkPeerings`.

**Monitoring.** NSG flow logs can no longer be created (blocked since 30 June 2025, retired 30 September 2027). Use **VNet flow logs** to a storage account with **Traffic analytics** into the Sentinel workspace. Network Watcher is per region and free; its diagnostics give 1,000 free checks per month.

**DDoS.** Public endpoints (Application Gateway, Firewall) get **DDoS IP Protection** per public IP, or **DDoS Network Protection** per VNet when you have many public IPs. Both are too expensive for the lab, so the lab documents the choice only.

**Landing zone.** In an enterprise, this network lives in a dedicated **connectivity subscription** under the Azure landing zone management groups, owned by the platform team. Application teams receive a spoke and never touch the hub.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| `what-if` shows subnets or NSG rules being deleted | Drift from later labs (expected) | Do not apply. Record it as the lesson of 7.1. |
| `create` against `rg-sc500-core-cc` fails with `InUseSubnetCannotBeDeleted` | You ran the template against the live group, and it tried to remove a subnet in use | Stop. Nothing was deleted if the deployment failed. Check `nsg-app` rules (they may have been reset): re-add the Day 7 rules from the [Day 7 guide](day-07-guided.md#part-2-asgs-and-the-nsg-rule-set-25-min). |
| `ResourceGroupNotFound` on 7.2 | The template does not create the group | Run the `az group create` line first |
| Peering stuck in **Initiated** | Only one side created (CLI or template partly failed) | Create the reverse link, or delete and re-add from the portal, which makes both |
| Peering **Disconnected** | One side was deleted and recreated | Delete the remaining link and re-add both |
| Cannot attach NSG to a subnet | NSG in another region | Recreate the NSG in Canada Central |
| Subnet range rejected | Not inside the VNet space, overlaps another subnet, or not on a boundary (for example `10.22.1.0/23`) | Use the ranges in Part 1 |
| Topology view is empty | Wrong region or group in the scope picker, or Network Watcher not enabled in Canada Central | Fix the scope; `az network watcher configure -g NetworkWatcherRG -l canadacentral --enabled true` |

---

## Evidence checklist

Copy [`templates/evidence-log.md`](../../templates/evidence-log.md) to `labs/completed/day-6.md` (or append a "redo" section if it exists) and attach:

- [ ] Cost checkpoint at start and end (US$0 for today)
- [ ] Live inventory from 0.3: VNets, subnets, NSG attachments, PE policies, default outbound
- [ ] Peering list: `Connected`, `FullyInSync`, no gateway transit
- [ ] Route tables: propagation disabled, no routes, not associated
- [ ] Completed network flow table with the "Enforced by" column
- [ ] Network Watcher topology export and your explanation of nontransitive peering
- [ ] `what-if` output against the live group, with one sentence on the drift it shows
- [ ] Replay group deployed, verified, deleted; redo group deleted; paid-resource query empty
- [ ] Failure test matrix filled in

Redact subscription and tenant IDs.

---

## Sources

- [Hub-spoke network topology in Azure](https://learn.microsoft.com/azure/architecture/networking/architecture/hub-spoke) · [Virtual network peering](https://learn.microsoft.com/azure/virtual-network/virtual-network-peering-overview) · [Create, change or delete a peering](https://learn.microsoft.com/azure/virtual-network/virtual-network-manage-peering)
- [Default outbound access and private subnets (new VNets private by default after 31 March 2026)](https://learn.microsoft.com/azure/virtual-network/ip-services/default-outbound-access)
- [Network security groups: default rules and service tags](https://learn.microsoft.com/azure/virtual-network/network-security-groups-overview) · [Virtual network service tags](https://learn.microsoft.com/azure/virtual-network/service-tags-overview)
- [Manage network policies for private endpoints](https://learn.microsoft.com/azure/private-link/disable-private-endpoint-network-policy)
- [Azure Firewall subnet requirements](https://learn.microsoft.com/azure/firewall/firewall-faq) · [Azure Bastion subnet](https://learn.microsoft.com/azure/bastion/configuration-settings#subnet)
- [Network Watcher topology](https://learn.microsoft.com/azure/network-watcher/network-insights-topology) · [Network Watcher pricing](https://azure.microsoft.com/pricing/details/network-watcher/)
- [NSG flow logs retirement and VNet flow logs](https://learn.microsoft.com/azure/network-watcher/nsg-flow-logs-overview)
- [Bicep what-if](https://learn.microsoft.com/azure/azure-resource-manager/bicep/deploy-what-if) · [Azure Virtual Network Manager](https://learn.microsoft.com/azure/virtual-network-manager/overview)
