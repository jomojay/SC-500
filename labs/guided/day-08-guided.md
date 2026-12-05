# Day 8 Guided Lab: Private endpoints and Private DNS

> Companion to [`labs/day-08-private-endpoints-dns.md`](../day-08-private-endpoints-dns.md). Every objective in that lab is covered here as click-by-click portal steps, verification commands, a Bicep replay and production notes.
> Checked against Microsoft Learn and the Azure retail price API on **2026-12-05**. Portal labels drift over time. If a label differs, search the blade for the setting name used here.

| | |
|---|---|
| **Time** | About 2 hours |
| **Region** | Canada Central (`canadacentral`) |
| **Estimated cost** | **About US$0.10** for the session (test VM 2 h, private endpoint hours). **Cap: US$0.30.** A Blob private endpoint left running costs about **US$7.30/month**, so [Part 9](#part-9-end-of-session-keep-or-remove-the-blob-endpoint) asks you to decide. |
| **Biggest risk** | Disabling public network access **before** private resolution is proven, which locks out your own portal and Cloud Shell with no working path in. Second: thinking the private endpoint closed the public endpoint. It does not, until you set **Public network access: Disabled**. |

> **You already completed Day 8 (and Days 9 to 11 built on it).** The storage account, the Private DNS zones in `rg-sc500-core-cc`, and any Key Vault or SQL endpoints stay. This guide never asks you to delete them.
>
> - **Reference lane (US$0):** run the Part 0 inventory and check each part against what exists. Skip the VM.
> - **Redo lane (about US$0.10):** use one small VM inside `vnet-app` to repeat the resolution, access and failure tests. If the endpoint or zone already exists, each part tells you what to verify instead of creating it.
>
> **Names.** This guide calls the account `stsc500data<suffix>`. If your Day 8 account has another name, set `ST` to it in 0.2 and everything else follows.

---

## Contents

0. [Prep and inventory (15 min)](#part-0-prep-and-inventory-15-min)
1. [The storage account (10 min)](#part-1-the-storage-account-10-min)
2. [Blob private endpoint and the Private DNS zone (20 min)](#part-2-blob-private-endpoint-and-the-private-dns-zone-20-min)
3. [A workload inside the VNet: prove private resolution (15 min)](#part-3-a-workload-inside-the-vnet-prove-private-resolution-15-min)
4. [Entra-authorized blob access over the endpoint (15 min)](#part-4-entra-authorized-blob-access-over-the-endpoint-15-min)
5. [Disable public network access and prove the public path is closed (10 min)](#part-5-disable-public-network-access-and-prove-the-public-path-is-closed-10-min)
6. [Inspect the endpoint connection and its NIC (5 min)](#part-6-inspect-the-endpoint-connection-and-its-nic-5-min)
7. [Common failure exercise: break DNS, watch it fail, fix it (15 min)](#part-7-common-failure-exercise-break-dns-watch-it-fail-fix-it-15-min)
8. [Repeat the design for Key Vault, SQL and Foundry, plus the decision record (15 min)](#part-8-repeat-the-design-for-key-vault-sql-and-foundry-plus-the-decision-record-15-min)
9. [End of session: keep or remove the Blob endpoint](#part-9-end-of-session-keep-or-remove-the-blob-endpoint)
10. [Bicep replay](#part-10-bicep-replay)
11. [Production notes for Private Link and DNS](#part-11-production-notes-for-private-link-and-dns)
12. [Troubleshooting](#troubleshooting) and [evidence checklist](#evidence-checklist)

---

## Objective map

| Lab objective (from `day-08-private-endpoints-dns.md`) | Where it is done | Evidence |
|---|---|---|
| Standard GPv2 LRS account in `rg-sc500-data-cc`, secure transfer, TLS 1.2+, public blob access disabled | 1 | Account properties JSON |
| Blob private endpoint in `snet-private-endpoints` | 2.1 | Endpoint with private IP in `10.21.3.0/24` |
| Create and link `privatelink.blob.core.windows.net` to the app VNet | 2.1, 2.2 | Zone, A record, VNet links |
| Resolve `<account>.blob.core.windows.net` from inside the VNet to the private IP | 3 | `resolvectl` / Python output from the VM |
| Entra-authorized blob access inside the VNet | 4 | PUT 201 and GET from the VM with a managed identity token |
| Disable public network access, prove a public client fails | 5 | Cloud Shell `AuthorizationFailure` after, success before |
| Inspect the endpoint connection state and NIC | 6 | `Approved`, NIC IP, DNS configuration |
| Repeat the design for `vaultcore`, `database` and Foundry zones | 8.1 | Design table, plus live check of the Day 10/11 zones |
| Decision record: service endpoint vs private endpoint vs Private Link Service | 8.2 | Decision record copy |
| Failure exercise: unlink the zone or use a wrong record, observe, restore | 7 | Public IP + 403 while broken, private IP + 200 after |
| Key lesson: a private endpoint does not disable the public endpoint; DNS is part of the boundary | 2.3, 5 | Cloud Shell success *with* the endpoint present, before 5 |
| Cost and cleanup decision for the endpoint | 9 | Keep/remove decision with cost |

---

## Budget and cost estimate

Prices from the Azure retail price API and Azure pricing pages on 2026-12-05.

| Item | Price | Lab usage | Estimate |
|---|---|---|---:|
| Private endpoint | US$0.01/hr (partial hours billed as full) + US$0.01/GB processed each way | 1 endpoint, a few KB | US$0.02 for the session |
| Private DNS zone | US$0.50/zone/month (first 25 zones) + US$0.40 per million queries | zone already exists from your first run | US$0 extra (new zone: about US$0.02/day) |
| Storage GPv2 LRS Hot | a few cents per GB-month | a few KB | US$0 |
| Test VM `Standard_B2ats_v2` + Standard SSD disk | US$0.0105/hr + about US$0.003/hr | 2 h (or reuse Day 7's `vm-sc500-web`) | US$0.03 |
| Bicep replay (Part 10), endpoint and zone only | as above | 1 h, deleted same session | US$0.02 |
| **Total** | | | **about US$0.10 (cap US$0.30)** |

**Rules for this lab**

1. Run the [cost checkpoint](../../docs/cost-control.md) at the start and end.
2. Prove private resolution and access **before** disabling public access (Part 5 comes after Parts 3 and 4).
3. Delete the test VM at the end. Decide about the endpoint in Part 9.

---

## Architecture you will build

```mermaid
flowchart LR
    subgraph vnetapp["vnet-app 10.21.0.0/16"]
      VM["vm-sc500-web (snet-app)<br/>system managed identity"]
      subgraph pesn["snet-private-endpoints 10.21.3.0/24 (PE policies Disabled)"]
        PE["pe-stsc500data-blob<br/>NIC 10.21.3.x"]
      end
    end
    VM -->|"1. DNS: stsc500data.blob.core.windows.net?"| ADNS["Azure DNS 168.63.129.16"]
    ADNS -->|"CNAME stsc500data.privatelink.blob...<br/>A 10.21.3.x (zone linked to vnet-app)"| VM
    VM -->|"2. HTTPS 443 + Entra token"| PE
    PE --> ST["stsc500data (rg-sc500-data-cc)<br/>Public network access: Disabled"]
    ZONE["privatelink.blob.core.windows.net<br/>(rg-sc500-core-cc)<br/>links: vnet-app, vnet-hub"] -.-> ADNS
    CS["Cloud Shell (public internet)"] -->|"resolves to public IP > 403 AuthorizationFailure"| ST
```

How the name keeps working everywhere: the public DNS record for `<account>.blob.core.windows.net` becomes a CNAME to `<account>.privatelink.blob.core.windows.net` as soon as an endpoint exists. Inside a VNet linked to the private zone, that second name answers with the endpoint's private IP. Everywhere else it falls through to the public IP. Same hostname, same TLS certificate, two answers.

---

## Part 0: Prep and inventory (15 min)

### 0.1 Cost checkpoint
Open **Cost Management > Cost analysis > Daily costs** and fill in the checkpoint block in your evidence log. Look for an existing **Private endpoint** meter: if your first-run endpoint is still there, it has been billing about US$0.24/day.

### 0.2 Cloud Shell variables
```bash
cat > ~/d08.env <<'EOF2'
export LOC=canadacentral
export RG_DATA=rg-sc500-data-cc
export RG_CORE=rg-sc500-core-cc
export RG_VM=rg-sc500-vm-cc
export ST=CHANGE_ME                       # your Day 8 account, e.g. stsc500data<suffix>
export C=d08-test                         # test container created in Part 1
export PE=pe-$ST-blob
export ZONE=privatelink.blob.core.windows.net
export TESTVM=vm-sc500-web                # Day 7 VM if still running; Part 3 creates it otherwise
EOF2
sed -i "s/^export ST=CHANGE_ME/export ST=$(az storage account list -g rg-sc500-data-cc --query "[?kind=='StorageV2'] | [0].name" -o tsv)/" ~/d08.env
source ~/d08.env; echo "ST=$ST"            # check it is the right account; edit ~/d08.env if not
```
If `ST` is empty, you have no account yet: set `ST=stsc500data$RANDOM` by hand (3 to 24 lowercase letters and digits) and create it in Part 1.

### 0.3 Inventory (read-only)
```bash
source ~/d08.env
az storage account show -g $RG_DATA -n $ST --query "{name:name, kind:kind, sku:sku.name, httpsOnly:enableHttpsTrafficOnly, tls:minimumTlsVersion, anonBlob:allowBlobPublicAccess, sharedKey:allowSharedKeyAccess, publicNetwork:publicNetworkAccess, defaultAction:networkRuleSet.defaultAction}" -o jsonc 2>/dev/null || echo "no account yet"
az network private-endpoint list --query "[].{pe:name, rg:resourceGroup, subnet:subnet.id, target:privateLinkServiceConnections[0].privateLinkServiceId, group:privateLinkServiceConnections[0].groupIds[0]}" -o table
az network private-dns zone list --query "[].{zone:name, rg:resourceGroup, records:numberOfRecordSets}" -o table
for z in $(az network private-dns zone list -g $RG_CORE --query "[].name" -o tsv); do
  echo "== links of $z"; az network private-dns link vnet list -g $RG_CORE -z $z --query "[].{link:name, vnet:virtualNetwork.id, autoReg:registrationEnabled}" -o table
done
```

**What you typically see after Days 8 to 11:** the account with `publicNetwork: Disabled` and `sharedKey: false` (Day 9), endpoints for `vault` (Day 10) and maybe `sqlServer` (Day 11), the Blob endpoint only if you kept it, and zones `privatelink.blob...`, `privatelink.vaultcore.azure.net`, `privatelink.database.windows.net` in `rg-sc500-core-cc`. Write it down. Each part below says what to do if a piece already exists.

> **Account already private-only?** Parts 1 to 4 still work, because everything in them happens either through ARM (management plane, unaffected) or from inside the VNet. In Part 5 you will *temporarily* re-enable public access to see the before/after difference, then disable it again.

---

## Part 1: The storage account (10 min)

**Exists already?** Open **Storage accounts > your account** and check each value in the table instead. Then just create the test container.

**Storage accounts > + Create**

| Tab | Setting | Value |
|---|---|---|
| Basics | Resource group / Name / Region | `rg-sc500-data-cc` / `stsc500data<suffix>` / **Canada Central** |
| | Primary service | Azure Blob Storage or Azure Data Lake Storage Gen2 |
| | Performance / Redundancy | **Standard** / **Locally-redundant storage (LRS)** |
| Advanced | Require secure transfer for REST API operations | **On** |
| | Allow enabling anonymous access on individual containers | **Off** (this is "public blob access disabled") |
| | Enable storage account key access | On for now. Day 9 turns it off after proving nothing needs it. |
| | Default to Microsoft Entra authorization in the Azure portal | **On** |
| | Minimum TLS version | **Version 1.2** |
| | Hierarchical namespace | Off |
| Networking | Network access | **Enable public access from all networks** for now. You close it in Part 5 after proving the private path. |
| Data protection | defaults | |
| Encryption | Microsoft-managed keys | |

**Review + create > Create.** Then **Data storage > Containers > + Container**: name `d08-test`, anonymous access level **Private**.

```bash
source ~/d08.env
az storage account show -g $RG_DATA -n $ST --query "{kind:kind, sku:sku.name, httpsOnly:enableHttpsTrafficOnly, tls:minimumTlsVersion, anonBlob:allowBlobPublicAccess}" -o jsonc
# Expect: StorageV2 | Standard_LRS | true | TLS1_2 | false
ST_ID=$(az storage account show -g $RG_DATA -n $ST --query id -o tsv)
az rest --method put --url "https://management.azure.com$ST_ID/blobServices/default/containers/$C?api-version=2023-05-01" --body '{"properties":{"publicAccess":"None"}}' -o none && echo "container $C ready"
```
The container is created through ARM (`az rest`), so it works even if the account already denies public data-plane access.

---

## Part 2: Blob private endpoint and the Private DNS zone (20 min)

### 2.1 Create the endpoint with DNS integration (portal)
**Exists already?** Skip to the checks at the end of 2.2.

**Storage account > Security + networking > Networking > Private endpoints** tab **> + Private endpoint**

| Tab | Setting | Value |
|---|---|---|
| Basics | Resource group | `rg-sc500-data-cc` (endpoint lives next to the resource it serves) |
| | Name / Network interface name | `pe-stsc500data-blob` / `pe-stsc500data-blob-nic` |
| | Region | **Canada Central** (same as the VNet) |
| Resource | Target sub-resource | **blob** (one endpoint per sub-resource: `blob`, `file`, `queue`, `table`, `web`, `dfs`) |
| Virtual Network | Virtual network / Subnet | `vnet-app` / **`snet-private-endpoints`** |
| | Network policy for private endpoints | shows **Disabled** (set on Day 6), leave it |
| | Private IP configuration | Dynamically allocate IP address |
| | Application security group | none |
| DNS | Integrate with private DNS zone | **Yes** |
| | Subscription / Resource group | yours / **`rg-sc500-core-cc`** (central DNS lives with the network) |
| | Private DNS zone | `(New) privatelink.blob.core.windows.net`, or the existing one if 0.3 listed it |

**Review + create > Create.** The portal now creates three things: the endpoint and its NIC, the zone (if new) with an **A record** for your account, and a **VNet link** from the zone to `vnet-app` with an auto-generated name.

CLI equivalent (names the link `link-vnet-app`):
```bash
source ~/d08.env
ST_ID=$(az storage account show -g $RG_DATA -n $ST --query id -o tsv)
PE_SUBNET=$(az network vnet subnet show -g $RG_CORE --vnet-name vnet-app -n snet-private-endpoints --query id -o tsv)
APP_VNET=$(az network vnet show -g $RG_CORE -n vnet-app --query id -o tsv)
az network private-endpoint create -g $RG_DATA -n $PE -l $LOC --subnet $PE_SUBNET \
  --private-connection-resource-id $ST_ID --group-id blob --connection-name blob --nic-name $PE-nic -o none
az network private-dns zone show -g $RG_CORE -n $ZONE -o none 2>/dev/null || az network private-dns zone create -g $RG_CORE -n $ZONE -o none
az network private-dns link vnet list -g $RG_CORE -z $ZONE --query "[?ends_with(virtualNetwork.id,'/vnet-app')]" -o tsv | grep -q . || \
  az network private-dns link vnet create -g $RG_CORE -z $ZONE -n link-vnet-app -v $APP_VNET -e false -o none
az network private-endpoint dns-zone-group create -g $RG_DATA --endpoint-name $PE -n default \
  --private-dns-zone $(az network private-dns zone show -g $RG_CORE -n $ZONE --query id -o tsv) --zone-name blob -o none
```

The **DNS zone group** is what writes the A record and keeps it in step with the endpoint. Delete the endpoint and the record goes with it. Without a zone group, you would manage the A record by hand.

### 2.2 Link the zone to the hub as well
**Private DNS zones > `privatelink.blob.core.windows.net` > DNS Management > Virtual Network Links > + Add**

| Setting | Value |
|---|---|
| Link name | `link-vnet-hub` |
| Virtual network | `vnet-hub` |
| Enable auto registration | **Off** (auto-registration is for VM host names, never for privatelink zones) |

**Create.** Why link the hub when it has no workloads? In production, the hub runs **Azure DNS Private Resolver**, and on-premises DNS forwards `blob.core.windows.net` to it. The resolver answers from zones linked to the **hub**. Today it costs nothing and documents the pattern. Note the reverse: linking the hub does **not** make `vnet-app` resolve privately. Each VNet that uses Azure DNS needs its own link (Part 7 proves it).

```bash
source ~/d08.env
az network private-dns link vnet show -g $RG_CORE -z $ZONE -n link-vnet-hub -o none 2>/dev/null || \
  az network private-dns link vnet create -g $RG_CORE -z $ZONE -n link-vnet-hub -e false \
  -v $(az network vnet show -g $RG_CORE -n vnet-hub --query id -o tsv) -o none

# Checks (also the "exists already?" path)
az network private-endpoint show -g $RG_DATA -n $PE --query "{state:privateLinkServiceConnections[0].privateLinkServiceConnectionState.status, ip:customDnsConfigs[0].ipAddresses[0], fqdn:customDnsConfigs[0].fqdn}" -o jsonc
az network private-dns record-set a list -g $RG_CORE -z $ZONE --query "[].{name:name, ip:aRecords[0].ipv4Address, ttl:ttl}" -o table
az network private-dns link vnet list -g $RG_CORE -z $ZONE --query "[].{link:name, vnet:virtualNetwork.id, state:virtualNetworkLinkState}" -o table
# Expect: Approved, an IP in 10.21.3.0/24, an A record named after your account with that IP, links to vnet-app and vnet-hub (Completed)
```
If your existing endpoint was created elsewhere, `$PE` may not match its name: use the name from the 0.3 list.

### 2.3 The key lesson, observed: the public endpoint is still open
From **Cloud Shell** (on the public internet), with public access still enabled:

```bash
source ~/d08.env
nslookup $ST.blob.core.windows.net 2>/dev/null || python3 -c "import socket;print(socket.gethostbyname_ex('$ST.blob.core.windows.net'))"
# Expect: an alias $ST.privatelink.blob.core.windows.net, then a PUBLIC address
az role assignment create --assignee $(az ad signed-in-user show --query id -o tsv) --role "Storage Blob Data Contributor" \
  --scope $(az storage account show -g $RG_DATA -n $ST --query id -o tsv)/blobServices/default/containers/$C -o none
sleep 60
echo "public test $(date -u +%H:%M)" > /tmp/public.txt
az storage blob upload --account-name $ST -c $C -n from-cloudshell.txt -f /tmp/public.txt --auth-mode login --overwrite -o none && echo "PUBLIC PATH WORKS"
```

**What you want to see:** `PUBLIC PATH WORKS`. The endpoint exists, the name already goes through `privatelink`, and the public data plane still accepts you. A private endpoint **adds** a private path; it does not remove the public one. (If your account is already private-only from your first run, you will get `AuthorizationFailure` here. That is fine: Part 5 shows the before/after.)

---

## Part 3: A workload inside the VNet: prove private resolution (15 min)

### 3.1 The test VM
Reuse `vm-sc500-web` from Day 7 if it still runs. Otherwise create it (about 1 cent an hour):

```bash
source ~/d08.env
az vm show -g $RG_VM -n $TESTVM -o none 2>/dev/null || az vm create -g $RG_VM -n $TESTVM --image Ubuntu2404 --size Standard_B2ats_v2 \
  --security-type TrustedLaunch --enable-secure-boot true --enable-vtpm true \
  --subnet $(az network vnet subnet show -g $RG_CORE --vnet-name vnet-app -n snet-app --query id -o tsv) \
  --public-ip-address "" --nsg "" --admin-username azureuser --generate-ssh-keys --assign-identity \
  --storage-sku StandardSSD_LRS --os-disk-delete-option Delete --nic-delete-option Delete \
  --tags project=sc500-30d day=08 lifetime=delete-same-session -o table
[ -n "$(az vm identity show -g $RG_VM -n $TESTVM --query principalId -o tsv 2>/dev/null)" ] || az vm identity assign -g $RG_VM -n $TESTVM -o none
```
Portal equivalent: the VM table in [Day 7, 3.1](day-07-guided.md#31-create-vm-sc500-web-portal), with **System assigned managed identity: On**.

### 3.2 Resolve the normal hostname from inside the VNet
```bash
source ~/d08.env
az vm run-command invoke -g $RG_VM -n $TESTVM --command-id RunShellScript --scripts "
resolvectl flush-caches 2>/dev/null
resolvectl query $ST.blob.core.windows.net 2>/dev/null || true
getent ahostsv4 $ST.blob.core.windows.net | head -1" --query "value[0].message" -o tsv
```

**What you want to see:** `10.21.3.x`, the same IP as the A record in 2.2, with the `privatelink` name shown as the CNAME target. Compare it with the public address Cloud Shell got in 2.3. Same name, different answer depending on where you ask. That difference **is** the security boundary.

---

## Part 4: Entra-authorized blob access over the endpoint (15 min)

### 4.1 Give the VM's identity the narrowest role
**Storage account > Data storage > Containers > `d08-test` > Access Control (IAM) > + Add > Add role assignment**: role **Storage Blob Data Contributor** > Members: **Managed identity** > Virtual machine > `vm-sc500-web` > **Review + assign**. Scope is the one container, not the account.

```bash
source ~/d08.env
az role assignment create --assignee-object-id $(az vm identity show -g $RG_VM -n $TESTVM --query principalId -o tsv) \
  --assignee-principal-type ServicePrincipal --role "Storage Blob Data Contributor" \
  --scope $(az storage account show -g $RG_DATA -n $ST --query id -o tsv)/blobServices/default/containers/$C -o none
```
Role assignments can take up to 10 minutes to apply. Prepare the test meanwhile.

### 4.2 Write and read a blob from the VM with a token, no keys
The script gets a token from the VM's managed identity endpoint (IMDS, `169.254.169.254`, never leaves the host) and calls the Blob REST API over the private endpoint. It only uses Python's standard library.

```bash
source ~/d08.env
cat > ~/d08-blob-test.sh <<EOF2
python3 - <<'PY'
import json, socket, urllib.request, urllib.error
acct, cont = "$ST", "$C"
host = acct + ".blob.core.windows.net"
print("resolved", host, "->", socket.gethostbyname(host))
tok = json.load(urllib.request.urlopen(urllib.request.Request(
    "http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https://storage.azure.com/",
    headers={"Metadata": "true"})))["access_token"]
h = {"Authorization": "Bearer " + tok, "x-ms-version": "2023-11-03"}
url = "https://%s/%s/from-vnet.txt" % (host, cont)
try:
    r = urllib.request.urlopen(urllib.request.Request(url, data=b"written over the private endpoint", method="PUT",
        headers=dict(h, **{"x-ms-blob-type": "BlockBlob", "Content-Type": "text/plain"})), timeout=10)
    print("PUT", r.status)
    print("GET", urllib.request.urlopen(urllib.request.Request(url, headers=h), timeout=10).read().decode())
except urllib.error.HTTPError as e:
    print("HTTP", e.code, e.headers.get("x-ms-error-code"))
except Exception as e:
    print("ERROR", type(e).__name__, e)
PY
EOF2
az vm run-command invoke -g $RG_VM -n $TESTVM --command-id RunShellScript --scripts @$HOME/d08-blob-test.sh --query "value[0].message" -o tsv
```

**What you want to see:**
```
resolved stsc500data....blob.core.windows.net -> 10.21.3.x
PUT 201
GET written over the private endpoint
```
`HTTP 403 AuthorizationPermissionMismatch` means the role has not applied yet: wait and re-run. `HTTP 403 AuthorizationFailure` means a network rule rejected you: check the resolved IP is private.

---

## Part 5: Disable public network access and prove the public path is closed (10 min)

Only now, with Parts 3 and 4 green, close the public endpoint.

**Storage account > Security + networking > Networking > Public access** tab **> Manage** (or **Public network access**) **> Disable > Save.**

```bash
source ~/d08.env
az storage account update -g $RG_DATA -n $ST --public-network-access Disabled -o none
az storage account show -g $RG_DATA -n $ST --query publicNetworkAccess -o tsv     # Disabled
sleep 30
# Public client (Cloud Shell): must fail
az storage blob list --account-name $ST -c $C --auth-mode login -o table 2>&1 | tail -3
# Expect: "This request is not authorized to perform this operation." (AuthorizationFailure, HTTP 403)
# Private client (VM): must still work
az vm run-command invoke -g $RG_VM -n $TESTVM --command-id RunShellScript --scripts @$HOME/d08-blob-test.sh --query "value[0].message" -o tsv
# Expect: PUT 201 / GET ...
```

Also open **Storage account > Storage browser > Blob containers > d08-test** in the portal. Your browser is a public client too, so it now shows an access error. That is the lockout the lab warns about, and why proving the private path first matters.

Note the difference between the two errors you have now seen: `AuthorizationPermissionMismatch` is **RBAC** (who you are), `AuthorizationFailure` is **network** (where you came from). Both are 403, so read the error code.

> **Already private-only from your first run?** To see the before/after, run `az storage account update ... --public-network-access Enabled`, repeat the 2.3 upload (works), then run this part (fails). Leave it **Disabled** at the end.

---

## Part 6: Inspect the endpoint connection and its NIC (5 min)

1. **Storage account > Networking > Private endpoints** tab: one connection, **Connection state: Approved**, description `Auto-Approved`. Auto-approval happens because you have rights on both sides. A partner in another tenant would request a connection, and you would **Approve** or **Reject** it here. That is the Private Link approval workflow.
2. **Private endpoints > `pe-stsc500data-blob` > Settings > DNS configuration**: the FQDN, the private IP, and the zone group with the zone it writes into.
3. **Overview > Network interface > (NIC)**: one IP configuration with a **static-looking but platform-managed** private IP from `10.21.3.0/24`. You cannot change it from the NIC, attach an NSG to it here (policies are Disabled on the subnet), or put a public IP on it.

```bash
source ~/d08.env
az network private-endpoint-connection list --id $(az storage account show -g $RG_DATA -n $ST --query id -o tsv) \
  --query "[].{name:name, status:properties.privateLinkServiceConnectionState.status, desc:properties.privateLinkServiceConnectionState.description, pe:properties.privateEndpoint.id}" -o table
NIC=$(az network private-endpoint show -g $RG_DATA -n $PE --query "networkInterfaces[0].id" -o tsv)
az network nic show --ids $NIC --query "{ip:ipConfigurations[0].privateIPAddress, alloc:ipConfigurations[0].privateIPAllocationMethod, fqdns:ipConfigurations[0].privateLinkConnectionProperties.fqdns, nsg:networkSecurityGroup}" -o jsonc
```

---

## Part 7: Common failure exercise: break DNS, watch it fail, fix it (15 min)

You break the `vnet-app` link only. The zone, the record and the `vnet-hub` link stay, which also proves that a link to the hub does not help a spoke.

### 7.1 Break it
**Private DNS zones > `privatelink.blob.core.windows.net` > Virtual Network Links >** the link whose VNet is `vnet-app` **> Delete > Yes.** Write down its name first (auto-generated if the portal made it).

```bash
source ~/d08.env
APP_LINK=$(az network private-dns link vnet list -g $RG_CORE -z $ZONE --query "[?ends_with(virtualNetwork.id,'/vnet-app')].name | [0]" -o tsv)
echo "export APP_LINK=$APP_LINK" >> ~/d08.env; echo "deleting $APP_LINK"
az network private-dns link vnet delete -g $RG_CORE -z $ZONE -n $APP_LINK --yes
sleep 60
az vm run-command invoke -g $RG_VM -n $TESTVM --command-id RunShellScript --scripts "resolvectl flush-caches 2>/dev/null; true" -o none
az vm run-command invoke -g $RG_VM -n $TESTVM --command-id RunShellScript --scripts @$HOME/d08-blob-test.sh --query "value[0].message" -o tsv
```

**What you want to see:** `resolved ... -> <public IP>` and `HTTP 403 AuthorizationFailure`. The VM inside the approved VNet now behaves like the internet: it goes to the public endpoint, which is disabled. Applications report this as "storage is down", and the cause is DNS.

**Optional variant, wrong record:** with the link restored (7.2), edit the A record to `10.21.3.250` (**zone > Recordsets > your account > IP address**), re-run the test (expect a timeout), then set it back to the endpoint IP from Part 6. The zone group corrects drift on its next update, but do not rely on that.

### 7.2 Restore and retest
**Virtual Network Links > + Add**: name `link-vnet-app`, VNet `vnet-app`, auto registration **off** > **Create**.

```bash
source ~/d08.env
az network private-dns link vnet create -g $RG_CORE -z $ZONE -n link-vnet-app -e false \
  -v $(az network vnet show -g $RG_CORE -n vnet-app --query id -o tsv) -o none
sleep 60
az vm run-command invoke -g $RG_VM -n $TESTVM --command-id RunShellScript --scripts "resolvectl flush-caches 2>/dev/null; true" -o none
az vm run-command invoke -g $RG_VM -n $TESTVM --command-id RunShellScript --scripts @$HOME/d08-blob-test.sh --query "value[0].message" -o tsv
# Expect: resolved -> 10.21.3.x, PUT 201, GET ...
```

> **Day 10 and Day 11 depend on the same pattern.** Do not touch the `vaultcore` or `database` zone links while doing this exercise. They are separate zones, so breaking the blob link leaves them alone.

---

## Part 8: Repeat the design for Key Vault, SQL and Foundry, plus the decision record (15 min)

### 8.1 Design table (no deployment needed)
Each Private Link resource type has its own sub-resource (group ID) and its own zone. Getting the zone name wrong is the most common private endpoint bug.

| Resource | Sub-resource (group ID) | Private DNS zone(s) | Public name that CNAMEs into it | Link to | Where in this course |
|---|---|---|---|---|---|
| Storage Blob | `blob` | `privatelink.blob.core.windows.net` | `<acct>.blob.core.windows.net` | `vnet-app`, `vnet-hub` | Day 8 (this lab) |
| Storage Data Lake | `dfs` | `privatelink.dfs.core.windows.net` | `<acct>.dfs.core.windows.net` | same | design only |
| Key Vault | `vault` | `privatelink.vaultcore.azure.net` | `<kv>.vault.azure.net` | `vnet-app`, `vnet-hub` (+ its own zone in the AKS RG for Day 17) | Day 10, Day 17 |
| Azure SQL Database | `sqlServer` | `privatelink.database.windows.net` | `<server>.database.windows.net` | `vnet-app`, `vnet-hub` | Day 11 |
| Foundry (AI Services account) | `account` | `privatelink.cognitiveservices.azure.com`, `privatelink.openai.azure.com`, `privatelink.services.ai.azure.com` (all three) | `<name>.cognitiveservices.azure.com`, `<name>.openai.azure.com`, `<name>.services.ai.azure.com` | the hub (Day 21 design) | Day 21 (design) |

Check what Days 10 and 11 actually built:
```bash
source ~/d08.env
for z in privatelink.vaultcore.azure.net privatelink.database.windows.net; do
  echo "== $z"; az network private-dns record-set a list -g $RG_CORE -z $z --query "[].{name:name, ip:aRecords[0].ipv4Address}" -o table 2>/dev/null || echo "   (not in $RG_CORE)"
done
```

Rules that apply to every row:
- **One zone name per VNet.** A VNet can link to only one zone called `privatelink.vaultcore.azure.net`. Two teams creating their own copy break each other. Centralize the zones (here in `rg-sc500-core-cc`), and link VNets to them. Day 17's separate zone works only because it is linked to a different VNet (`vnet-aks`).
- **Zone group on every endpoint**, so records follow the endpoint's lifecycle.
- **Disable public access after** private resolution and access are proven, then verify with a public client.

### 8.2 Decision record
Copy [`templates/decision-record.md`](../../templates/decision-record.md) to your evidence folder and fill it in with this comparison:

| | Service endpoint | Private endpoint | Private Link Service |
|---|---|---|---|
| What it is | Subnet setting that makes traffic to a service use the Azure backbone with the subnet's identity | A NIC with a private IP in your subnet that maps to **one** resource | Your own service behind a Standard internal load balancer, published so **others** can create private endpoints to it |
| Destination IP | Still the service's **public** IP | **Private** IP in your VNet | Consumer sees a private IP in **their** VNet |
| DNS changes | None | Private DNS zone required | Consumer's DNS (their zone, their choice) |
| Scope of access | The whole service in the region (any account, unless you add a service endpoint policy) | One resource and one sub-resource only (data exfiltration resistant) | One service you choose to publish |
| Reachable from on-premises / peered VNets | No (only from the enabled subnet) | Yes, through peering, VPN, ExpressRoute, with DNS forwarding | Yes for consumers |
| Resource firewall | Allow the subnet in the resource's network rules | Set public network access to Disabled | Approval workflow, visibility and auto-approval lists |
| Cost | Free | About US$0.01/hr + US$0.01/GB each way | Load balancer + the consumer's endpoint charges |
| NCES choice | No for data services | **Yes: Storage, Key Vault, SQL, Foundry** | Only when publishing an internal API to a partner VNet (Day 12 design) |

**Decision:** private endpoints for every NCES data and AI service, public network access disabled, zones centralized in the connectivity resource group and linked to each consuming VNet. Service endpoints are rejected because the traffic still targets a public IP and the scope is the whole service.

---

## Part 9: End of session: keep or remove the Blob endpoint

**Always delete today:** the test VM (unless another lab follows right away), the test blobs, and your temporary data role.

```bash
source ~/d08.env
az vm delete -g $RG_VM -n $TESTVM --yes
az sshkey list -g $RG_VM --query "[].name" -o tsv | xargs -r -I{} az sshkey delete -g $RG_VM -n {} --yes
az role assignment delete --assignee $(az ad signed-in-user show --query id -o tsv) --role "Storage Blob Data Contributor" \
  --scope $(az storage account show -g $RG_DATA -n $ST --query id -o tsv)/blobServices/default/containers/$C
az resource list -g $RG_VM --query "[].{type:type, name:name}" -o table      # expect empty
```
Deleting the VM also removes its managed identity, so its role assignment becomes orphaned. Clean it up under **container > Access control (IAM) > Role assignments** (shown as *Identity not found*).

**The endpoint itself: your call.**

| Option | Cost to Day 30 | Effect |
|---|---|---|
| **Remove the Blob endpoint (recommended)** | saves about US$0.24/day | No later lab uses this account's Blob data (Day 13 and Day 20 bring their own accounts). The account, its data, the zone and both links stay. With public access disabled, the data is unreachable until you recreate the endpoint (2.1, 5 minutes) or re-enable public access. |
| Keep it | about US$0.24/day | Nothing changes. Choose this if you plan to revisit Day 9 Blob tests. |

To remove it:
```bash
source ~/d08.env
az network private-endpoint delete -g $RG_DATA -n $PE
az network private-dns record-set a list -g $RG_CORE -z $ZONE --query "[].name" -o tsv     # the zone group removed the A record
```

**Keep through Day 30 in all cases:** the storage account, the three Private DNS zones and their links, and the Key Vault and SQL endpoints from Days 10 and 11. Their zones cost US$0.50 each per month.

**End-of-day cost check:** **Cost Management > Cost analysis**, grouped by **Meter**. Look for `Private Endpoint` hours and confirm the number of endpoints matches your decision.

---

## Part 10: Bicep replay

Folder: [`IaC/day-08-private-endpoints`](../../IaC/day-08-private-endpoints)

```
main.bicep                      subscription scope: creates rg-sc500-d08-bicep-cc and calls the modules
main.bicepparam                 publicNetworkAccess (default Disabled), linkDnsZone (default true),
                                cost switch deployTestVm (default false), SSH public key
modules/network.bicep           vnet-d08-bicep 10.123.0.0/16: snet-workload (NSG) + snet-private-endpoints (PE policies Disabled)
modules/storage-private.bicep   StorageV2 LRS, TLS 1.2, HTTPS only, anonymous blob off, Shared Key off, Entra default,
                                container 'records', privatelink.blob zone + VNet link, Blob endpoint + DNS zone group
modules/test-vm.bicep           Trusted Launch Ubuntu B2ats_v2, no public IP, system identity
modules/container-role.bicep    Storage Blob Data Contributor for the VM identity on the container only
```

Its own group, VNet and **its own copy of the privatelink zone**, linked only to the replay VNet. That is allowed because no VNet links to both copies. The live zone in `rg-sc500-core-cc` is never touched.

### 10.1 Validate (free)
```bash
source ~/d08.env
cd ~ && (git clone https://github.com/jomojay/SC-500.git 2>/dev/null || (cd SC-500 && git pull))
cd ~/SC-500/IaC/day-08-private-endpoints
az bicep build --file main.bicep --stdout > /dev/null && echo "build OK"
az deployment sub what-if -l $LOC -n d08-bicep -f main.bicep -p main.bicepparam
```

### 10.2 Deploy (about 3 minutes; add the VM to rerun Parts 3 to 7 against the replay)
```bash
[ -f ~/.ssh/id_rsa.pub ] || ssh-keygen -t rsa -b 4096 -N "" -f ~/.ssh/id_rsa
az deployment sub create -l $LOC -n d08-bicep -f main.bicep -p main.bicepparam \
  -p deployTestVm=true -p adminPublicKey="$(cat ~/.ssh/id_rsa.pub)"
az deployment sub show -n d08-bicep --query properties.outputs -o jsonc
```

### 10.3 Verify the replay
```bash
RGB=rg-sc500-d08-bicep-cc
STB=$(az deployment sub show -n d08-bicep --query properties.outputs.storageAccountName.value -o tsv)
az storage account show -g $RGB -n $STB --query "{public:publicNetworkAccess, sharedKey:allowSharedKeyAccess, tls:minimumTlsVersion, anon:allowBlobPublicAccess}" -o jsonc
az network private-dns record-set a list -g $RGB -z privatelink.blob.core.windows.net --query "[].{name:name, ip:aRecords[0].ipv4Address}" -o table
sed "s/acct, cont = \".*\", \".*\"/acct, cont = \"$STB\", \"records\"/" ~/d08-blob-test.sh > ~/d08-blob-test-bicep.sh
sleep 120   # role propagation
az vm run-command invoke -g $RGB -n vm-sc500-pe-bicep --command-id RunShellScript --scripts @$HOME/d08-blob-test-bicep.sh --query "value[0].message" -o tsv
# Expect: resolved -> 10.123.3.x, PUT 201, GET ...
az storage blob list --account-name $STB -c records --auth-mode login -o table 2>&1 | tail -1    # public client: AuthorizationFailure
```
To replay the DNS failure: redeploy with `-p linkDnsZone=false` (the link is removed), re-run the VM test (public IP, 403), then redeploy with `linkDnsZone=true`.

### 10.4 Teardown (same session)
```bash
az group delete -n rg-sc500-d08-bicep-cc --yes --no-wait
az group wait -n rg-sc500-d08-bicep-cc --deleted; echo "bicep RG deleted"
```

---

## Part 11: Production notes for Private Link and DNS

**Central DNS, enforced by policy.** In an Azure landing zone, all `privatelink.*` zones live in the **connectivity subscription**, linked to the hub (and to each spoke that uses Azure DNS directly). Application teams create endpoints but not zones. Built-in policy definitions **Configure private DNS zones for ... private endpoints** (*DeployIfNotExists*, one per service) automatically add the zone group pointing at the central zone, and a deny policy blocks creating `privatelink.*` zones anywhere else.

**Hybrid resolution.** Deploy **Azure DNS Private Resolver** in the hub: an inbound endpoint that on-premises DNS conditionally forwards `blob.core.windows.net`, `vault.azure.net`, `database.windows.net` and the AI domains to, and an outbound endpoint with forwarding rulesets for on-premises names. Forward the **public** zone names, never the `privatelink` names, so the CNAME chain stays intact. Spokes either link to the zones or use the resolver as their DNS server, never both inconsistently.

**Deny public access everywhere it is safe.** Policies: *Storage accounts should disable public network access*, *Azure Key Vault should disable public network access*, *Public network access on Azure SQL Database should be disabled*, *Azure AI Services resources should restrict network access*, plus *Storage accounts should use private link*. Exempt only with a documented reason (for example, Day 13's F1 Web App).

**Exfiltration thinking.** Private endpoints map to a single resource, which is why they beat service endpoints for exfiltration resistance. Add NSG enforcement on the endpoint subnet (`privateEndpointNetworkPolicies: NetworkSecurityGroupEnabled`) when you need to restrict *which* subnets may reach an endpoint, and Azure Firewall with UDRs (`RouteTableEnabled`) to inspect endpoint traffic. Watch for the trusted-services exception on Storage and Key Vault firewalls: keep it off unless a named Azure service needs it.

**Operations.**
- Diagnostic settings on each resource (`StorageBlobLogs`, `AuditEvent`, SQL audit) into the Sentinel workspace. A spike in `AuthorizationFailure` from private IPs usually means broken DNS, not an attack.
- Connection monitor test from an app subnet to each endpoint on 443/1433 with an alert.
- Endpoint approval: require manual approval for cross-tenant connections and alert on `Microsoft.Network/privateEndpoints/write` against your resources from unknown subscriptions.
- Capacity: plan IPs in the endpoint subnet (one per endpoint, more for some services such as Foundry or Cosmos DB with regional replicas). A /24 holds about 250 endpoints.

**Cost.** Each endpoint is about US$7.30/month plus data processing. At scale, consolidate: one endpoint per resource per hub or shared spoke, consumed through peering, rather than one per consuming VNet.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| VM resolves the **public** IP | `vnet-app` not linked to the zone, record missing, or cached answer | 2.2 checks; recreate the link; `resolvectl flush-caches` and wait 60 s |
| `HTTP 403 AuthorizationFailure` from the VM | Resolved the public IP while public access is disabled (DNS), or a firewall rule | Check `resolved ->` is `10.21.3.x` |
| `HTTP 403 AuthorizationPermissionMismatch` | Role missing or not yet applied | 4.1; wait up to 10 minutes; check the scope is the right container |
| `ERROR URLError ... timed out` | Wrong A record IP, or an NSG on the endpoint subnet with policies enabled | Compare the A record with the endpoint IP (Part 6); check `privateEndpointNetworkPolicies` |
| IMDS token call fails | No managed identity on the VM | `az vm identity assign -g $RG_VM -n $TESTVM` |
| Portal Storage browser shows "not authorized" after Part 5 | Expected: your browser is a public client | Use the VM, or re-enable public access briefly |
| Endpoint create fails "subnet has private endpoint network policies enabled" | Old API behaviour or someone changed the subnet | Day 6: set **Private endpoint network policy** to Disabled on `snet-private-endpoints` |
| Two zones named `privatelink.blob.core.windows.net`, linking fails | A VNet can link only one zone of a given name | Keep the central zone in `rg-sc500-core-cc`, remove the duplicate link |
| Endpoint shows **Pending** | Manual approval required (other tenant, or you lack rights on the resource) | **Storage account > Networking > Private endpoints > Approve** |
| `az storage blob upload` from Cloud Shell works after Part 5 | Cloud Shell is VNet-injected in your setup, or public access not saved | Check `publicNetworkAccess`; use your laptop as the public client |

---

## Evidence checklist

Copy [`templates/evidence-log.md`](../../templates/evidence-log.md) to `labs/completed/day-8.md` (or add a "redo" section) and attach:

- [ ] Cost checkpoint at start and end, with the private endpoint meter
- [ ] Part 0 inventory (accounts, endpoints, zones, links)
- [ ] Account properties: StorageV2, LRS, HTTPS only, TLS 1.2, anonymous blob off
- [ ] Endpoint: Approved, private IP, zone group, A record, links to `vnet-app` and `vnet-hub`
- [ ] Cloud Shell: privatelink CNAME to a public IP, and the upload that **worked** with the endpoint present (key lesson)
- [ ] VM: private resolution, PUT 201 / GET with a managed identity token
- [ ] After public access disabled: Cloud Shell `AuthorizationFailure`, VM still works, portal browser error
- [ ] Failure exercise: public IP + 403 with the link removed, private IP + 201 after restoring it
- [ ] Design table for vaultcore, database and Foundry zones, plus the Day 10/11 record check
- [ ] Decision record: service endpoint vs private endpoint vs Private Link Service
- [ ] Keep/remove decision for the Blob endpoint, VM deleted, Bicep RG deleted

Redact subscription and tenant IDs, and never paste tokens.

---

## Sources

- [Private endpoint DNS configuration and zone names](https://learn.microsoft.com/azure/private-link/private-endpoint-dns) · [Private endpoint DNS integration scenarios](https://learn.microsoft.com/azure/private-link/private-endpoint-dns-integration)
- [Use private endpoints for Azure Storage](https://learn.microsoft.com/azure/storage/common/storage-private-endpoints) · [Azure Storage network security](https://learn.microsoft.com/azure/storage/common/storage-network-security) · [Storage error codes](https://learn.microsoft.com/rest/api/storageservices/blob-service-error-codes)
- [Manage network policies for private endpoints](https://learn.microsoft.com/azure/private-link/disable-private-endpoint-network-policy) · [Manage private endpoint connections (approval)](https://learn.microsoft.com/azure/private-link/manage-private-endpoint)
- [Private DNS zone virtual network links](https://learn.microsoft.com/azure/dns/private-dns-virtual-network-links) · [Azure DNS Private Resolver](https://learn.microsoft.com/azure/dns/dns-private-resolver-overview)
- [Service endpoints](https://learn.microsoft.com/azure/virtual-network/virtual-network-service-endpoints-overview) · [Private Link Service](https://learn.microsoft.com/azure/private-link/private-link-service-overview)
- [Private Link and DNS integration at scale (landing zones)](https://learn.microsoft.com/azure/cloud-adoption-framework/ready/azure-best-practices/private-link-and-dns-integration-at-scale)
- [Managed identity token from IMDS](https://learn.microsoft.com/entra/identity/managed-identities-azure-resources/how-to-use-vm-token) · [Authorize Blob access with Entra ID](https://learn.microsoft.com/azure/storage/blobs/authorize-access-azure-active-directory)
- [Azure Private Link pricing](https://azure.microsoft.com/pricing/details/private-link/) · [Azure DNS pricing](https://azure.microsoft.com/pricing/details/dns/)
