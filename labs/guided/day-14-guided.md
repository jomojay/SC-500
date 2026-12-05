# Day 14 Guided Lab: Trusted Launch VM, encryption, Bastion and just-in-time access

> Companion to [`labs/day-14-secure-vm.md`](../day-14-secure-vm.md). Every objective in that lab is covered here as click-by-click portal steps, verification commands, a Bicep replay and a teardown.
> Checked against Microsoft Learn and the Azure retail price API on **2026-12-05**. Portal labels drift over time. If a label differs, search the blade for the setting name used here.

| | |
|---|---|
| **Time** | About 2 to 2.5 hours |
| **Region** | Canada Central (`canadacentral`) |
| **Estimated cost** | **About US$0.30 to US$0.60** today. The VM stays (deallocated) for Day 15. Cap for Days 14 to 15 together: US$11. Details in [Budget](#budget-and-cost-estimate). |
| **Biggest risk** | Clicking the default **Deploy Bastion** button. It creates a **Standard** Bastion (US$0.29/hr, about **US$7/day**) plus a public IP. Today you use the **free Developer** SKU. |

---

## Contents

0. [Prep (20 min)](#part-0-prep-20-min)
1. [Network: VM subnet and NSG (10 min)](#part-1-network-vm-subnet-and-nsg-10-min)
2. [Create the Trusted Launch VM (20 min)](#part-2-create-the-trusted-launch-vm-20-min)
3. [Encryption options and decision record (15 min)](#part-3-encryption-options-and-decision-record-15-min)
4. [Bastion Developer (15 min)](#part-4-bastion-developer-15-min)
5. [**Just-in-time access: closed, open, closed again (30 min)**](#part-5-just-in-time-access-closed-open-closed-again-30-min)
6. [Optional: paid Bastion Basic, only if Developer is unsuitable](#part-6-optional-paid-bastion-basic-only-if-developer-is-unsuitable)
7. [Boot diagnostics and integrity monitoring (10 min)](#part-7-boot-diagnostics-and-integrity-monitoring-10-min)
8. [Failure test matrix](#part-8-failure-test-matrix)
9. [End of session: deallocate and cost check](#part-9-end-of-session-deallocate-and-cost-check)
10. [Bicep replay](#part-10-bicep-replay)
11. [Production notes for VM administrative access](#part-11-production-notes-for-vm-administrative-access)
12. [Troubleshooting](#troubleshooting) and [evidence checklist](#evidence-checklist)

---

## Objective map

| Lab objective (from `day-14-secure-vm.md`) | Where it is done | Evidence |
|---|---|---|
| Small Gen2 VM in `rg-sc500-vm-cc` with Trusted Launch, Secure Boot, vTPM, boot integrity monitoring | 2.1 to 2.3, 7 | `securityProfile` JSON, `mokutil --sb-state`, `/dev/tpm0`, attestation extension |
| No public IP, managed OS disk with platform-managed encryption | 2.1, 2.3 | Empty public IP query, `EncryptionAtRestWithPlatformKey` |
| Review SSE (PMK/CMK), encryption at host, Azure Disk Encryption | 3 | Option table + `encryptionAtHost: true` |
| Decision record for the NCES default, no blind stacking | 3.3 | `templates/decision-record.md` copy |
| Defender for Servers P2 if the trial is available | 0.4 | Plan = P2, trial days remaining |
| JIT for SSH with narrow source and short duration; request, observe NSG rule, verify expiry | 5 | NSG rule listing before / during / after, activity log |
| Bastion Developer if suitable, otherwise paid SKU estimate, connect once, delete | 4, 6 | Bastion session screenshot, SKU = Developer |
| Boot diagnostics and integrity recommendations | 7 | Serial log screenshot, attestation assessment |
| Management unreachable before JIT, reachable during, closed afterwards | 5.3 to 5.6, 8 | Failure test matrix |
| Stop/deallocate, delete paid Bastion and unused public IPs, keep VM for Day 15 | 9 | `PowerState/deallocated`, empty public IP list |

---

## Budget and cost estimate

Prices from the Azure retail price API for Canada Central, Linux, pay-as-you-go, on 2026-12-05.

| Item | Price | Lab usage | Estimate |
|---|---|---|---:|
| VM **Standard_B2als_v2** (2 vCPU, 4 GiB, AMD) | US$0.0418/hr | about 4 h today (portal + Bicep VM) | US$0.17 |
| OS disk Standard SSD E4 (32 GiB) | about US$2.50/month, billed even when deallocated | 2 disks for 1 to 2 days | US$0.10 to US$0.20 |
| Bastion **Developer** | free | today and Day 15 | US$0 |
| Defender for Servers **P2** | US$0.02/server/hr, **US$0 during the 30-day trial** | 2 servers, a few hours | US$0 (trial) or < US$0.20 |
| Encryption at host, Trusted Launch, Guest Attestation, managed boot diagnostics, Update Manager assessment on Azure VMs | no extra charge | | US$0 |
| JIT | included in Defender for Servers P2 | | US$0 |
| *Optional:* Bastion **Basic** + Standard public IP (Part 6) | US$0.19/hr + about US$0.005/hr | 30 min | *US$0.10* |
| **Total** | | | **about US$0.30 (US$0.60 worst case)** |

**Why B2als_v2 and not the free-account B2ats_v2?** B2ats_v2 has only 1 GiB of RAM. Day 15 installs Defender for Endpoint, which Microsoft sizes at 1 GiB minimum, and Ubuntu needs memory of its own. The 4 GiB B2als_v2 costs about 4 cents an hour and avoids an out-of-memory Day 15. If your free-services allowance still applies and you accept the risk, B2ats_v2 works for Day 14 alone.

**Rules for this lab**

1. Run the [cost checkpoint](../../docs/cost-control.md) at the start and end.
2. Never click **Deploy Bastion** with default settings. Use **Deploy Bastion Developer**.
3. **Stop (deallocate)** the VM when you finish the session. A stopped-but-not-deallocated VM still bills compute.
4. Delete the Bicep replay resource group in the same session.

---

## Architecture you will build

```mermaid
flowchart LR
    U["You (browser, Azure portal)"] -->|"HTTPS 443"| BD["Bastion Developer<br/>(shared pool, free, no public IP)"]
    BD -->|"SSH 22 over private IP<br/>only while JIT window is open"| VM
    subgraph vnet["vnet-app 10.21.0.0/16 (rg-sc500-core-cc)"]
      subgraph snet["snet-vm 10.21.5.0/24 + nsg-vm-sc500"]
        VM["vm-sc500-conv01<br/>Ubuntu 24.04 Gen2, B2als_v2<br/>Trusted Launch: Secure Boot + vTPM<br/>Encryption at host, no public IP"]
      end
    end
    MDC["Defender for Cloud<br/>Servers P2 + JIT policy"] -->|"writes Deny / temporary Allow rules"| NSG["nsg-vm-sc500"]
    VM -.->|"measured boot log"| ATT["Guest Attestation<br/>(integrity monitoring)"]
    VM -.->|"serial log, screenshot"| BDG["Managed boot diagnostics"]
```

---

## Part 0: Prep (20 min)

### 0.1 Cost checkpoint
Open **Cost Management > Cost analysis > Daily costs** and fill in the checkpoint block in your evidence log. Confirm nothing from Day 13 (Application Gateway, public IPs, ACR) is still billing.

### 0.2 Cloud Shell variables
Open **Cloud Shell (Bash)** from the portal top bar and save the variables to a file, because Cloud Shell forgets them when it times out:

```bash
cat > ~/d14.env <<'EOF2'
export LOC=canadacentral
export RG_VM=rg-sc500-vm-cc
export RG_CORE=rg-sc500-core-cc
export VNET=vnet-app
export SUBNET=snet-vm
export NSG=nsg-vm-sc500
export VM=vm-sc500-conv01
export SIZE=Standard_B2als_v2
export SUB_ID=$(az account show --query id -o tsv)
EOF2
source ~/d14.env      # run this again every time Cloud Shell restarts
az group show -n $RG_VM -o table 2>/dev/null || az group create -n $RG_VM -l $LOC --tags project=sc500 day=14 lifetime=delete-after-day-15 -o table
```

### 0.3 Check the VM size and register encryption at host (free)
Encryption at host is off for a subscription until you register the feature once.

```bash
source ~/d14.env
# 1) Does this size support what we need in Canada Central?
az vm list-skus -l $LOC --size $SIZE --resource-type virtualMachines \
  --query "[0].capabilities[?name=='HyperVGenerations' || name=='TrustedLaunchDisabled' || name=='EncryptionAtHostSupported' || name=='PremiumIO'].{cap:name,value:value}" -o table
# Expect: HyperVGenerations V1,V2 | EncryptionAtHostSupported True | TrustedLaunchDisabled absent or False

# 2) Register encryption at host (takes up to 10-15 minutes; carry on meanwhile)
az feature register --namespace Microsoft.Compute --name EncryptionAtHost
az feature show --namespace Microsoft.Compute --name EncryptionAtHost --query properties.state -o tsv   # repeat until "Registered"
az provider register -n Microsoft.Compute    # propagates the feature once it shows Registered
```

If `list-skus` shows `EncryptionAtHostSupported False` or the size is restricted, use `Standard_B2as_v2` or `Standard_D2as_v5` instead and update `SIZE` in `~/d14.env`.

### 0.4 Enable Defender for Servers Plan 2 now (JIT needs it; Day 15 needs the data)
Do this first, not last. JIT is a Plan 2 feature, and Defender for Endpoint onboarding plus the first vulnerability scan can take several hours. Enabling it now means Day 15 opens with data.

1. Portal search **Microsoft Defender for Cloud > Management > Environment settings**, then select your subscription.
2. **Defender plans** page. On the **Servers** row, set **Status** to **On**. Select **Change plans** (in the Plan/Pricing column) and choose **Plan 2**, then **Confirm**.
3. On the Servers row select **Settings** (the "Monitoring coverage" column) and check:

   | Component | Value today | Why |
   |---|---|---|
   | Endpoint protection (Defender for Endpoint) | **On** | EDR, Day 15 |
   | Vulnerability assessment for machines | **On**, Microsoft Defender Vulnerability Management | Day 15 |
   | Agentless scanning for machines | **On** | Day 15 |
   | Log Analytics agent / Azure Monitor agent | **Off** (leave default off) | not needed; avoids ingestion |
   | File Integrity Monitoring | leave as is; you configure it on Day 15 | |

   Select **Continue**, then **Save** at the top of the Defender plans page.
4. Verify and record the trial:

```bash
az security pricing show -n VirtualMachines --query "{tier:pricingTier, plan:subPlan, trialLeft:freeTrialRemainingTime}" -o table
```
Expect `Standard | P2 | P29D...`. If `trialLeft` is `PT0S`, the trial was already used on this subscription; the plan bills about US$0.02 per server per hour, which is under US$0.50 for both days.

---

## Part 1: Network: VM subnet and NSG (10 min)

JIT needs a network security group (NSG) to write rules into. You attach one NSG at the **subnet** and none on the NIC, so there is exactly one place where rules live.

### 1.1 Create the NSG
**Network security groups > + Create**
- RG `rg-sc500-vm-cc`, Name `nsg-vm-sc500`, Region Canada Central. **Review + create > Create.**
- Add **no** inbound rules. Azure's default rules already allow `VirtualNetwork` and `AzureLoadBalancer` inbound and deny everything from `Internet`.

### 1.2 Add the VM subnet to the Day 6 spoke
**Virtual networks > `vnet-app` (rg-sc500-core-cc) > Settings > Subnets > + Subnet**

| Setting | Value |
|---|---|
| Name | `snet-vm` |
| Starting address / size | `10.21.5.0` / **/24** |
| Network security group | `nsg-vm-sc500` |
| Private subnet (or "Default outbound access") | **Off / Enabled outbound** for this lab |
| Route table, service endpoints, delegation | none |

**Save.**

> **Why outbound access is on.** Microsoft now defaults new subnets to *private*, with no implicit internet egress. The VM has no public IP, but Day 15 needs it to download Defender for Endpoint and Ubuntu packages. A NAT Gateway would cost about US$1/day. For production, keep the subnet private and egress through a NAT Gateway or Azure Firewall (see [Part 11](#part-11-production-notes-for-vm-administrative-access)). Default outbound access is egress only. It never accepts inbound connections.

```bash
source ~/d14.env
az network vnet subnet show -g $RG_CORE --vnet-name $VNET -n $SUBNET \
  --query "{prefix:addressPrefix, nsg:networkSecurityGroup.id, defaultOutbound:defaultOutboundAccess}" -o jsonc
```

---

## Part 2: Create the Trusted Launch VM (20 min)

### 2.1 Create the VM
**Virtual machines > + Create > Azure virtual machine**

| Tab | Setting | Value |
|---|---|---|
| Basics | Resource group / Name / Region | `rg-sc500-vm-cc` / `vm-sc500-conv01` / **(Canada) Canada Central** |
| | Availability options | No infrastructure redundancy required |
| | **Security type** | **Trusted launch virtual machines** |
| | Configure security features | **Enable secure boot** ✓, **Enable vTPM** ✓, **Integrity monitoring** ✓ |
| | Image | **Ubuntu Server 24.04 LTS - x64 Gen2** |
| | Size | **Standard_B2als_v2** (See all sizes, search "B2als") |
| | Authentication type | **SSH public key** |
| | Username | `azureuser` |
| | SSH public key source | **Generate new key pair**, Key pair name `vm-sc500-conv01_key`, type **RSA SSH Format** |
| | Public inbound ports | **None** |
| Disks | OS disk type | **Standard SSD (locally-redundant storage)** |
| | Delete with VM | ✓ |
| | Key management | **Platform-managed key** |
| | **Encryption at host** | ✓ (greyed out = feature not registered yet, see 0.3) |
| Networking | Virtual network / Subnet | `vnet-app` / `snet-vm (10.21.5.0/24)` |
| | **Public IP** | **None** |
| | NIC network security group | **None** (the subnet NSG governs) |
| | Delete NIC when VM is deleted | ✓ |
| | Load balancing | None |
| Management | Microsoft Defender for Cloud | shows "Plan 2 enabled" from 0.4 |
| | **Identity:** Enable system assigned managed identity | ✓ (used by attestation and Day 15 Machine Configuration) |
| | Login with Microsoft Entra ID | leave off today (see Part 11) |
| | Auto-shutdown | ✓ at 19:00 your time zone, as a safety net |
| | Guest OS updates: **Enable periodic assessment** | ✓ (free; feeds the Day 15 missing-updates finding) |
| | Patch orchestration | Image default |
| Monitoring | Boot diagnostics | **Enable with managed storage account (recommended)** |
| | Enable OS guest diagnostics | Off |
| Tags | `project=sc500`, `day=14`, `lifetime=delete-after-day-15` | |

On **Review + create**, record the **price per hour** for your evidence. Select **Create**, then **Download private key and create resource**. Keep the `.pem` file safe. You need it for Bastion, and Azure cannot show it again.

### 2.2 Why each setting matters (read while it deploys)
- **Secure Boot** makes the UEFI firmware refuse boot loaders and kernels that are not signed by a trusted key. It blocks bootkits.
- **vTPM** is a virtual TPM 2.0. It records a hash of every boot component (measured boot). It can also seal keys to a known-good boot state.
- **Integrity monitoring** installs the **Guest Attestation** extension. The extension sends the vTPM's boot measurements to Microsoft Azure Attestation, and Defender for Cloud raises a *VM attestation failure* alert if the boot chain changes.
- **Encryption at host** encrypts the temp disk, the OS and data disk caches, and the data flowing between the host and storage. Storage service encryption (SSE) covers only the data at rest in storage.

### 2.3 Verify
```bash
source ~/d14.env
az vm show -g $RG_VM -n $VM --query "{security:securityProfile, size:hardwareProfile.vmSize, identity:identity.type}" -o jsonc
# Expect: securityType TrustedLaunch, secureBootEnabled true, vTpmEnabled true, encryptionAtHost true

az vm list-ip-addresses -g $RG_VM -n $VM --query "[].virtualMachine.network.publicIpAddresses" -o tsv   # expect: empty
az network public-ip list -g $RG_VM -o table                                                        # expect: empty

DISK=$(az vm show -g $RG_VM -n $VM --query storageProfile.osDisk.name -o tsv)
az disk show -g $RG_VM -n $DISK --query "{sku:sku.name, encryption:encryption.type, sizeGb:diskSizeGB}" -o table
# Expect: StandardSSD_LRS | EncryptionAtRestWithPlatformKey | 30

az vm extension list -g $RG_VM --vm-name $VM --query "[].{name:name, publisher:publisher, state:provisioningState}" -o table
# Expect: GuestAttestation | Microsoft.Azure.Security.LinuxAttestation | Succeeded
# (MDE.Linux appears later, when Defender for Servers onboards Defender for Endpoint.)
```

**Screenshot:** VM **Overview > Properties**, showing Security type **Trusted launch**, Secure boot **Enabled**, vTPM **Enabled**, Integrity monitoring **Enabled**, Encryption at host **Enabled**, and Public IP **-**.

---

## Part 3: Encryption options and decision record (15 min)

### 3.1 The options

| Option | What it protects | Key owner | Cost / effort | Status in 2026 |
|---|---|---|---|---|
| **SSE with platform-managed key (PMK)** | Managed disk data at rest in Azure Storage (AES-256) | Microsoft | Free, always on, cannot be turned off | Default |
| **SSE with customer-managed key (CMK)** | Same as above, but you control and rotate the key | You (Key Vault or Managed HSM, through a **Disk Encryption Set**) | Key Vault operations; the vault needs purge protection; losing the key makes disks unreadable | Use when a regulation requires customer key control |
| **Double encryption at rest** | SSE PMK + CMK layers | Both | Disk Encryption Set type `EncryptionAtRestWithPlatformAndCustomerKeys` | Niche (high-assurance) |
| **Encryption at host** | Temp disk, OS and data disk **caches**, and the host-to-storage flow. Uses the disk's PMK or CMK. | Same as the disk | Free; needs feature registration and a supported size | **Recommended** by Microsoft for new VMs |
| **Azure Disk Encryption (ADE)** | BitLocker (Windows) / DM-Crypt (Linux) **inside the guest**, keys in Key Vault | You | Uses VM CPU; extension; incompatible with some images and features | **Retiring 15 September 2028.** After that date ADE disks fail to unlock on reboot. Do not use for new builds. |
| **Confidential VM + OS disk encryption** | Memory encryption (hardware TEE) + disk keys bound to the VM's TPM | You or the platform | DC/EC sizes, higher price | Only for confidential-computing requirements |

### 3.2 Inspect what you built
```bash
source ~/d14.env
az vm show -g $RG_VM -n $VM --query securityProfile.encryptionAtHost -o tsv           # true
az disk show -g $RG_VM -n $DISK --query "{type:encryption.type, des:encryption.diskEncryptionSetId}" -o table   # PMK, no DES
```
Portal: **VM > Settings > Disks** lists **Encryption: SSE with PMK** and **Encryption at host: Enabled**.

### 3.3 Decision record
Copy [`templates/decision-record.md`](../../templates/decision-record.md) to `labs/completed/day-14-encryption-decision.md` and fill it in. A model answer you can adapt:

> **Decision:** NCES VMs use **SSE with platform-managed keys + encryption at host** by default.
> **Why:** Encryption at host closes the gaps SSE leaves (temp disk and caches) at no cost and with no guest agent. ADE is retiring in 2028 and must not be introduced.
> **CMK trigger:** Switch to a Disk Encryption Set with a Key Vault key (purge protection on, key rotation policy, access through the DES managed identity) only when a contract or regulator requires customer key control or crypto-shredding. That reuses the Day 10 vault pattern.
> **Not stacked:** No ADE on top of encryption at host. The two are mutually exclusive on the same VM, and stacking adds failure modes without a requirement.
> **Guardrail:** Azure Policy *"Virtual machines and virtual machine scale sets should have encryption at host enabled"* in Audit, moving to Deny after the pilot.

---

## Part 4: Bastion Developer (15 min)

**Bastion Developer** is free. It uses a shared Microsoft-managed pool, so it needs no `AzureBastionSubnet` and no public IP. Limits: one session at a time, portal (browser) only, no native client, no VNet peering (the VM must be in the VNet you attach it to), and not for production. Canada Central is a supported region.

### 4.1 Deploy and connect once (before JIT exists)
1. **VM `vm-sc500-conv01` > Connect > Connect via Bastion** (on some portal versions, **Connect > Bastion**).
2. Select **Deploy Bastion Developer**. Do **not** select **Deploy Bastion**, which creates a paid Standard SKU. It deploys in seconds.
3. Connection settings: Authentication type **SSH Private Key from Local File**, Username `azureuser`, Local file = the `.pem` you downloaded. Tick **Open in new browser tab**. Select **Connect**.

```bash
source ~/d14.env
az network bastion list --query "[].{name:name, rg:resourceGroup, sku:sku.name}" -o table   # expect sku Developer
```

### 4.2 Prove the security controls from inside the VM
Run these in the Bastion SSH tab:

```bash
mokutil --sb-state                          # SecureBoot enabled
ls -l /dev/tpm0 /dev/tpmrm0                 # vTPM devices present
sudo journalctl -k | grep -i -m3 tpm        # kernel saw the TPM
# No public IP is assigned to the NIC (IMDS view):
curl -s -H Metadata:true "http://169.254.169.254/metadata/instance/network/interface/0/ipv4/ipAddress?api-version=2021-02-01" | python3 -m json.tool
# Egress exists (default outbound access), but this IP accepts no inbound traffic:
curl -s https://ifconfig.me; echo
sudo grep -E '^\s*PasswordAuthentication' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/* 2>/dev/null   # "no"
```

**Screenshot:** the Bastion tab with the `mokutil` and `ls /dev/tpm*` output. Close the tab when done.

---

## Part 5: Just-in-time access: closed, open, closed again (30 min)

### 5.0 How JIT works (2-minute read)
- When you **enable** JIT on a port, Defender for Cloud writes a **Deny** rule for that port and the VM's private IP into the NSG, ahead of your allow rules. The default rules (`AllowVnetInBound`, `AllowAzureLoadBalancerInBound`) can no longer open SSH.
- When someone with the `.../jitNetworkAccessPolicies/initiate/action` permission **requests** access, Defender adds a temporary **Allow** rule with higher priority. The rule allows only the requested source and only until the requested end time.
- When the window ends, Defender **deletes** the Allow rule, and the Deny rule takes over again. Every request lands in the **Activity log**.
- JIT controls the **network path**. It does not control `az vm run-command` or serial console, which go through the Azure control plane. Those need RBAC (see 8 and Part 11).

### 5.1 Enable JIT on the VM
1. **VM > Settings > Configuration > Just-in-time VM access > Enable just-in-time** (or **Defender for Cloud > Workload protections > Just-in-time VM access > Not configured** tab, select the VM, **Enable JIT on 1 VM**).
2. Then go to **Defender for Cloud > Workload protections > Just-in-time VM access > Configured** tab, select the **…** next to `vm-sc500-conv01`, and choose **Edit**.
3. Keep only port **22**. Delete 3389, 5985 and 5986 if they are listed. Edit port 22:

   | Setting | Value |
   |---|---|
   | Protocol | TCP |
   | Allowed source IPs | **Per request** |
   | IP addresses | (empty) |
   | Max request time | **1** hour |

   **OK > Save.**

### 5.2 Observe the Deny rule
```bash
source ~/d14.env
jitrules() { az network nsg rule list -g $RG_VM --nsg-name $NSG \
  --query "[?contains(name,'JIT')].{name:name, access:access, priority:priority, source:sourceAddressPrefix, dest:destinationAddressPrefix, port:destinationPortRange}" -o table; }
jitrules
az security jit-policy list --query "[].{name:name, rg:resourceGroup, vms:length(virtualMachines)}" -o table
```
Expect one **Deny** rule for port 22 whose destination is the VM's private IP (10.21.5.x), named like `SecurityCenter-JITRule-...`, with source `*`. The policy name is usually `default`.

### 5.3 Test 1: closed before the request
Connect again with **VM > Connect > Bastion** (same `.pem`).
**Expected:** the session fails or times out. The Deny rule blocks port 22 even for Bastion, because Bastion reaches the VM over SSH like any other client.

### 5.4 Test 2: request a narrow, short window (portal)
**Defender for Cloud > Just-in-time VM access > Configured** tab > tick `vm-sc500-conv01` > **Request access**.

| Setting | Value |
|---|---|
| Port 22 | **On** |
| Allowed source IP | **IP range**: `168.63.129.16` |
| Time range (hours) | **1** |
| Justification | `Day 14 lab: converter maintenance` |

**Open ports.** Then run `jitrules` again. Expect a new **Allow** rule for port 22, source `168.63.129.16`, at a lower priority number (higher precedence) than the Deny rule.

Connect with Bastion again. **Expected: success.**

> **Why 168.63.129.16?** Bastion Developer runs in Microsoft's shared pool, so it has no subnet of yours to name as the source. Its traffic arrives from the Azure platform address `168.63.129.16` (the `AzureLoadBalancer` service tag), which is why the default `AllowAzureLoadBalancerInBound` rule let you in during Part 4 with no custom NSG rule. Microsoft does not document this source for the Developer SKU, so treat it as observed behavior and verify it here. If your session still times out during an approved window, request again with source **All configured IPs / Any**. That is acceptable here only because the VM has **no public IP**: "Any" can only mean a private or Azure-platform path, and the window still closes on time. Write the source you used into your evidence. With a **dedicated** Bastion (Part 6), the source is the `AzureBastionSubnet` range, which is much narrower.

### 5.5 Test 3: a 10-minute window from the CLI, then watch it expire
The portal's shortest window is 1 hour. The API accepts any end time up to the policy maximum, so use it to prove expiry within the lab:

```bash
source ~/d14.env
VM_ID=$(az vm show -g $RG_VM -n $VM --query id -o tsv)
az security jit-policy list --query "[].{name:name, rg:resourceGroup}" -o table   # portal-created policy is normally "default"
POLICY=default
END=$(date -u -d '+10 minutes' +%Y-%m-%dT%H:%M:%SZ); echo "window ends $END UTC"

az rest --method post \
  --url "https://management.azure.com/subscriptions/$SUB_ID/resourceGroups/$RG_VM/providers/Microsoft.Security/locations/$LOC/jitNetworkAccessPolicies/$POLICY/initiate?api-version=2020-01-01" \
  --body "{\"virtualMachines\":[{\"id\":\"$VM_ID\",\"ports\":[{\"number\":22,\"allowedSourceAddressPrefix\":\"168.63.129.16\",\"endTimeUtc\":\"$END\"}]}],\"justification\":\"Day 14 expiry test\"}"

jitrules     # Allow rule present
```
Wait about 12 minutes, then check every minute or so:
```bash
while true; do date -u +%T; jitrules; sleep 60; done     # Ctrl+C once only the Deny rule is left
```
**Expected:** the Allow rule disappears shortly after the end time (allow a few minutes of lag). Only the Deny rule remains. A new Bastion session fails again.

> The 1-hour portal request from 5.4 is a separate Allow rule. Close it early by waiting it out, or remove it from **Defender for Cloud > Just-in-time VM access > Configured**. Recheck `jitrules` before you leave. Never delete the JIT rules by hand in the NSG; Defender manages them.

### 5.6 Audit trail
```bash
az monitor activity-log list -g $RG_VM --offset 3h \
  --query "[?contains(operationName.value,'jitNetworkAccessPolicies')].{time:eventTimestamp, op:operationName.localizedValue, caller:caller, status:status.value}" -o table
```
Portal: **Defender for Cloud > Just-in-time VM access > Configured**, select the VM's **…** > **Properties** or **Activity log**, which shows who requested which port, from which source and for how long.

**Screenshot:** `jitrules` output at the three moments (Deny only / Deny + Allow / Deny only), plus the activity log rows.

---

## Part 6: Optional: paid Bastion Basic, only if Developer is unsuitable

Skip this part if Part 4 worked. Do it only if Developer is unavailable or you want to see the production pattern. **Budget: 30 minutes, about US$0.10.** The hub `AzureBastionSubnet 10.20.1.0/26` from Day 6 already exists, and Basic supports peered VNets, so it can reach `vnet-app`.

1. Write down the start time. **Bastions > + Create**: RG `rg-sc500-core-cc`, Name `bas-sc500-hub-basic`, Region Canada Central, Tier **Basic**, Instance count 2 (fixed), Virtual network `vnet-hub` (the Day 6 hub; the subnet is picked automatically), Public IP **Create new** `pip-bas-sc500-hub`. Read the price on Review + create, then **Create** (about 10 minutes).
2. Request JIT for source **`10.20.1.0/26`** (the AzureBastionSubnet range), 1 hour.
3. **VM > Connect > Bastion**: the portal now offers the dedicated host. Connect once, take a screenshot.
4. Delete immediately:
   ```bash
   az network bastion delete -g rg-sc500-core-cc -n bas-sc500-hub-basic
   az network public-ip delete -g rg-sc500-core-cc -n pip-bas-sc500-hub
   az network bastion list -o table; az network public-ip list -g rg-sc500-core-cc -o table   # expect neither listed
   ```

---

## Part 7: Boot diagnostics and integrity monitoring (10 min)

### 7.1 Boot diagnostics
**VM > Help > Boot diagnostics**
- **Screenshot** tab: the Ubuntu login prompt.
- **Serial log** tab: search for `Secure boot enabled` or `EFI: Secure boot` and `tpm`. These lines show the firmware state at boot.

```bash
source ~/d14.env
az vm boot-diagnostics get-boot-log -g $RG_VM -n $VM | grep -i -m5 -E "secure ?boot|tpm"
```
Boot diagnostics uses a Microsoft-managed storage account, so there is no storage account of yours to secure or pay for.

### 7.2 Integrity recommendations
Attestation results and recommendations take up to a few hours to appear the first time. Check now, and again at the start of Day 15.

**Defender for Cloud > Recommendations**, search `guest attestation` or `secure boot`. Relevant items:
- *Guest Attestation extension should be installed on supported Linux virtual machines*: should be **Healthy** for this VM.
- *Secure Boot should be enabled on supported Windows/Linux virtual machines* and *vTPM should be enabled on supported virtual machines*: **Healthy**.
- *Virtual machines guest attestation status should be healthy*: **Healthy** once attestation has run.

```bash
az graph query -q "securityresources
| where type == 'microsoft.security/assessments'
| where tolower(tostring(properties.resourceDetails.Id)) contains 'vm-sc500-conv01'
| project recommendation=tostring(properties.displayName), status=tostring(properties.status.code)
| order by status asc" -o table
```
(The first run installs the `resource-graph` extension. Answer **Y** if prompted.)

---

## Part 8: Failure test matrix

| # | Test | Command / place | Expected | Actual |
|---|---|---|---|---|
| 1 | VM is Trusted Launch with Secure Boot and vTPM | 2.3, 4.2 | `TrustedLaunch`, `SecureBoot enabled`, `/dev/tpm0` | |
| 2 | No public IP on the VM | 2.3 | empty | |
| 3 | Internet cannot reach SSH even without JIT | **VM > Networking > Network settings > Effective security rules** (VM must be running) | JIT Deny on 22, `DenyAllInBound` for Internet, no public IP | |
| 4 | SSH before a JIT request | 5.3 | Bastion session fails | |
| 5 | SSH during an approved window | 5.4 | Bastion session works | |
| 6 | SSH after the window expires | 5.5 | Allow rule gone, session fails | |
| 7 | Password login refused | Bastion with **Password** auth and any password | Authentication failure | |
| 8 | User without JIT permission cannot request | Sign in as a Day 2 test user with only **Reader** on `rg-sc500-vm-cc`, try **Request access** | Authorization error | |
| 9 | Control-plane path still works (know your bypasses) | `az vm run-command invoke -g $RG_VM -n $VM --command-id RunShellScript --scripts "hostname; id"` | Works even while JIT is closed. Only RBAC (Virtual Machine Contributor or `runCommand/action`) controls it. | |
| 10 | Encryption at host active | 3.2 | `true` | |

---

## Part 9: End of session: deallocate and cost check

**Keep for Day 15:** the VM (deallocated), its disk, the NSG and its JIT policy, and Bastion Developer (free).

```bash
source ~/d14.env
# Any JIT allow rule still open? Expect only the Deny rule.
az network nsg rule list -g $RG_VM --nsg-name $NSG --query "[?contains(name,'JIT')].{name:name,access:access}" -o table

# Stop billing compute (deallocate, not just stop)
az vm deallocate -g $RG_VM -n $VM
az vm get-instance-view -g $RG_VM -n $VM --query "instanceView.statuses[?starts_with(code,'PowerState')].code" -o tsv   # PowerState/deallocated

# Nothing paid left behind
az network public-ip list --query "[].{name:name, rg:resourceGroup}" -o table          # no Bastion/VM public IPs
az network bastion list --query "[].{name:name, sku:sku.name}" -o table                # Developer only
az group show -n rg-sc500-vm-bicep-cc 2>/dev/null && echo "DELETE THE BICEP RG (Part 10.4)" || echo "bicep RG gone"
```

**End-of-day cost check:** **Cost Management > Cost analysis**, grouped by **Resource**, last 7 days. Expect only cents for the VM and disk. Record the checkpoint block.

---

## Part 10: Bicep replay

Folder: [`IaC/day-14-secure-vm`](../../IaC/day-14-secure-vm)

```
main.bicep             subscription-scope orchestrator (creates rg-sc500-vm-bicep-cc)
main.bicepparam        your values (SSH public key only, no secrets)
modules/network.bicep  NSG (no custom rules) + VNet 10.31.0.0/16 + snet-vm + Bastion Developer
modules/vm.bicep       Trusted Launch Ubuntu 24.04 Gen2: Secure Boot, vTPM, encryption at host, no public IP,
                       SSH key only, system MI, managed boot diagnostics, periodic patch assessment,
                       GuestAttestation + Machine Configuration extensions
modules/jit.bicep      Defender for Cloud JIT policy: port 22, per-request source, 1-hour maximum
```

It uses its **own resource group and VNet**, so it never touches the portal build, and teardown is one command. Prerequisites: steps **0.3** (encryption at host registered) and **0.4** (Defender for Servers P2, needed by the JIT policy).

### 10.1 Validate (free)
```bash
source ~/d14.env
cd ~ && (git clone https://github.com/jomojay/SC-500.git 2>/dev/null || (cd SC-500 && git pull))
cd ~/SC-500/IaC/day-14-secure-vm
# Reuse the public key of the portal VM's key pair (a public key is not a secret)
PUB=$(az sshkey show -g $RG_VM -n vm-sc500-conv01_key --query publicKey -o tsv)
sed -i "s|<paste the contents of ~/.ssh/id_ed25519.pub>|$PUB|" main.bicepparam
az bicep build --file main.bicep
az deployment sub what-if -l $LOC -n d14-bicep -f main.bicep -p main.bicepparam
```

### 10.2 Deploy (about 5 minutes)
```bash
az deployment sub create -l $LOC -n d14-bicep -f main.bicep -p main.bicepparam
az deployment sub show -n d14-bicep --query properties.outputs -o jsonc
```

### 10.3 Verify the replay
```bash
RGB=rg-sc500-vm-bicep-cc; VMB=vm-sc500-conv01
az vm show -g $RGB -n $VMB --query securityProfile -o jsonc
az vm list-ip-addresses -g $RGB -n $VMB --query "[].virtualMachine.network.publicIpAddresses" -o tsv     # empty
az network nsg rule list -g $RGB --nsg-name nsg-vm-sc500-bicep --query "[?contains(name,'JIT')].{access:access,priority:priority,port:destinationPortRange}" -o table   # Deny 22
az vm extension list -g $RGB --vm-name $VMB --query "[].{name:name,state:provisioningState}" -o table
```
Optional: repeat 5.5 against `$RGB` (policy name `default`), and connect through `bas-dev-sc500-bicep` with the same `.pem`. Bastion Developer supports one connection at a time, so close the portal-VM session first.

### 10.4 Teardown (same session)
```bash
az group delete -n rg-sc500-vm-bicep-cc --yes --no-wait
az group wait -n rg-sc500-vm-bicep-cc --deleted; echo "bicep RG deleted"
```
The JIT policy, NSG, disk and Bastion Developer are all inside the group, so they go with it.

---

## Part 11: Production notes for VM administrative access

**Access path**
- **Bastion Standard or Premium**, not Developer, for production. You get native client (`az network bastion ssh`), shareable links, IP-based connect, more concurrent sessions, and on Premium, **session recording** and **private-only** deployment (no public IP on Bastion itself).
- **Entra ID login for Linux:** add the `AADSSHLoginForLinux` extension and grant **Virtual Machine Administrator/User Login** roles through PIM. You then remove standing SSH keys, and every login is an Entra sign-in with Conditional Access and MFA.
- **NSG on the VM subnet:** allow 22/3389 only from the `AzureBastionSubnet` range, and keep JIT on top for break-glass and vendor access.

**JIT governance**
- JIT has no built-in approval workflow. Put the `jitNetworkAccessPolicies/initiate/action` permission in a **custom role** and make it **PIM-eligible** with approval. That gives you request, approval and an audit trail.
- Keep **Max request time** short (1 to 3 hours). Require the narrowest source: the Bastion subnet or a corporate egress range, never `*` on a VM with a public IP.
- Alert in Sentinel on JIT requests outside business hours and on any NSG rule allowing 22/3389 from `Internet`.

**Control-plane bypasses are real.** `run-command`, serial console, VM extensions and password reset ignore NSGs. Restrict `Microsoft.Compute/virtualMachines/runCommand/action`, `.../extensions/write` and serial console access with RBAC and PIM, and monitor them in the Activity log.

**Platform hardening as policy**
- Assign built-ins: *Virtual machines and virtual machine scale sets should have encryption at host enabled*, *Secure Boot should be enabled on supported Windows virtual machines*, *vTPM should be enabled on supported virtual machines*, *Configure prerequisites to enable Guest Attestation on Trusted Launch enabled VMs* (initiative), *Management ports should be closed on your virtual machines*, and *Network interfaces should not have public IPs*.
- Build from a hardened, signed image in **Azure Compute Gallery** with Trusted Launch as the security type.
- **CMK** when required: Disk Encryption Set + Key Vault with purge protection, automatic key rotation on the DES, and an alert on key disable or expiry.

**Network egress:** private subnets (default outbound access off) and egress through **NAT Gateway** or **Azure Firewall** with FQDN rules for Defender, Ubuntu and Microsoft package endpoints.

**Operations:** Azure Update Manager maintenance configurations for patching, Azure Backup with the **Enhanced** policy (required for Trusted Launch VMs), and **VNet flow logs** into the Sentinel workspace.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| **Encryption at host** greyed out at VM create | Feature not registered, or size unsupported | 0.3: wait for `Registered`, then `az provider register -n Microsoft.Compute`; or pick a supported size |
| Trusted launch not offered for the image | Gen1 image selected | Choose the **x64 Gen2** image |
| **Just-in-time** option missing or "requires Defender for Servers Plan 2" | P2 not on, or the portal has not refreshed yet | 0.4, then wait 5 minutes and reload |
| JIT enable fails "no NSG" | NSG not attached to the subnet or NIC | 1.2: attach `nsg-vm-sc500` to `snet-vm` |
| Bastion session fails **during** an approved window | Source in the request does not match Bastion's source | 5.4 note: request with Any (private VM only), or use Part 6 with the Bastion subnet range |
| Bastion Developer "only one connection" error | Another Developer session is open | Close the other browser tab, wait 1 minute |
| Bastion asks for a key you no longer have | `.pem` lost | **VM > Help > Reset password > Reset SSH public key**, or `az vm user update -u azureuser --ssh-key-value "<new pub key>"` |
| Allow rule still present after the end time | JIT cleanup lags by a few minutes | Wait 5 more minutes. Never delete JIT rules by hand. |
| `az rest` initiate returns 400 | End time later than the policy's max request time, or wrong policy name | Use `+10 minutes`; check `az security jit-policy list` |
| `freeTrialRemainingTime` = `PT0S` | Trial already used on this subscription | Plan 2 bills about US$0.02/server/hour; acceptable for 2 days, disabled on Day 15 |

---

## Evidence checklist

Copy [`templates/evidence-log.md`](../../templates/evidence-log.md) to `labs/completed/day-14.md` and attach:

- [ ] Cost checkpoint at start and end, plus the VM price from Review + create
- [ ] Defender for Servers: Plan 2 and trial days remaining
- [ ] VM properties: Trusted launch, Secure boot, vTPM, Integrity monitoring, Encryption at host, no public IP
- [ ] `securityProfile` JSON, `mokutil --sb-state`, `/dev/tpm0`, disk `EncryptionAtRestWithPlatformKey`
- [ ] Encryption decision record
- [ ] Bastion Developer SKU and a working session screenshot
- [ ] JIT: NSG rules before / during / after, failed-then-working-then-failed sessions, activity log
- [ ] Boot diagnostics serial log lines and the attestation recommendations
- [ ] Failure test matrix filled in
- [ ] VM `PowerState/deallocated`, Bicep RG deleted, no public IPs left

Redact subscription and tenant IDs and never include the private key.

---

## Sources

- [Trusted Launch for Azure VMs](https://learn.microsoft.com/azure/virtual-machines/trusted-launch) · [Deploy a Trusted Launch VM](https://learn.microsoft.com/azure/virtual-machines/trusted-launch-portal)
- [Disk encryption overview](https://learn.microsoft.com/azure/virtual-machines/disk-encryption-overview) · [Encryption at host](https://learn.microsoft.com/azure/virtual-machines/disks-enable-host-based-encryption-portal) · [Migrate from ADE to encryption at host (ADE retires 15 Sep 2028)](https://learn.microsoft.com/azure/virtual-machines/disk-encryption-migrate)
- [Azure Bastion SKU comparison (Developer regions and limits)](https://learn.microsoft.com/azure/bastion/bastion-sku-comparison) · [Bastion Developer quickstart](https://learn.microsoft.com/azure/bastion/quickstart-developer-sku) · [Bastion and NSGs](https://learn.microsoft.com/azure/bastion/bastion-nsg) · [Bastion pricing](https://azure.microsoft.com/pricing/details/azure-bastion/)
- [JIT VM access overview](https://learn.microsoft.com/azure/defender-for-cloud/just-in-time-access-overview) · [Enable and request JIT](https://learn.microsoft.com/azure/defender-for-cloud/just-in-time-access-usage) · [JIT REST API: initiate](https://learn.microsoft.com/rest/api/defenderforcloud/jit-network-access-policies/initiate)
- [Default outbound access and private subnets](https://learn.microsoft.com/azure/virtual-network/ip-services/default-outbound-access)
- [Defender for Servers plans](https://learn.microsoft.com/azure/defender-for-cloud/plan-defender-for-servers-select-plan) · [Defender for Cloud pricing](https://azure.microsoft.com/pricing/details/defender-for-cloud/)
- [Boot diagnostics](https://learn.microsoft.com/azure/virtual-machines/boot-diagnostics) · [Entra ID login for Linux VMs](https://learn.microsoft.com/entra/identity/devices/howto-vm-sign-in-azure-ad-linux)
