# Day 10 Guided Lab: Key Vault lifecycle, network isolation, and workload identity

> Companion to [`labs/day-10-key-vault.md`](../day-10-key-vault.md). Every objective in that lab is covered here as click-by-click portal steps, verification commands, a Bicep replay and a teardown.
> Checked against Microsoft Learn and the Azure retail price API on **2026-12-05**. Portal labels drift over time. If a label differs, search the blade for the setting name used here.

> **You already finished Day 10.** Use this guide as a reference or to redo the lab. It works on your **existing** Day 10 vault in `rg-sc500-data-cc` (private-only, Azure RBAC, purge protection) and never asks you to delete it. Purge protection means a deleted vault name stays reserved for the retention period, so **do not delete and recreate the vault**. The only things created and removed today are a small probe VM and some temporary role assignments.

| | |
|---|---|
| **Time** | About 2 hours |
| **Region** | Canada Central (`canadacentral`) |
| **Estimated cost** | **About US$0.05.** Probe VM for under 2 hours plus a few hundred vault operations. Optional "Rotate now" adds US$1 (Part 4 explains). |
| **Biggest risk** | Leaving the vault firewall open after testing (Day 10 ended with public access **Disabled**, and Day 13/17 expect that). Part 9 closes it and proves it. Second risk: clicking **Rotate now** or **Certificate > New version** repeatedly. Key rotations cost US$1 each and certificate renewals US$3 each. |

---

## Contents

0. [Prep and state check (15 min)](#part-0-prep-and-state-check-15-min)
1. [Vault baseline: SKU, RBAC, soft delete, purge protection (10 min)](#part-1-vault-baseline-10-min)
2. [Separate data roles (15 min)](#part-2-separate-data-roles-15-min)
3. [Secret, key and certificate with lifecycle settings (20 min)](#part-3-secret-key-and-certificate-with-lifecycle-settings-20-min)
4. [Rotate, disable an old version, prove failure, recover (15 min)](#part-4-rotate-disable-an-old-version-prove-failure-recover-15-min)
5. [AuditEvent logs (10 min)](#part-5-auditevent-logs-10-min)
6. [Workload identity: a managed identity reads one secret (20 min)](#part-6-workload-identity-a-managed-identity-reads-one-secret-20-min)
7. [Private endpoint and private DNS (10 min)](#part-7-private-endpoint-and-private-dns-10-min)
8. [Failure test matrix](#part-8-failure-test-matrix)
9. [Teardown: back to private-only](#part-9-teardown-back-to-private-only)
10. [Bicep replay](#part-10-bicep-replay)
11. [Production notes](#part-11-production-notes), [troubleshooting](#troubleshooting), [evidence checklist](#evidence-checklist), [sources](#sources)

---

## Objective map

| Lab objective (from `day-10-key-vault.md`) | Where it is done | Evidence |
|---|---|---|
| Standard vault, Azure RBAC, soft delete, purge protection, unique name | Part 1 | `az keyvault show` output |
| Secrets Officer, Crypto Officer, Certificates Officer, Reader at vault scope | Part 2 | IAM screenshot |
| Versioned secret with expiry | 3.1 | Secret versions list with expiry dates |
| RSA key with permitted operations and a rotation policy | 3.2 | Rotation policy JSON |
| Self-signed certificate with a lifetime action | 3.3 | Issuance policy screenshot |
| Rotate key and secret manually, disable an old version, prove failure, recover | Part 4 | `SecretDisabled` / disabled-key errors, then success |
| AuditEvent logs to the security workspace | 0.4, Part 5 | KQL output |
| Managed identity on a low-cost workload, Secrets User at the narrowest scope, retrieve without showing the value | Part 6 | Probe output: 200 / 403 / 403, value length only |
| Firewall / private endpoint, `privatelink.vaultcore.azure.net`, private resolution, then disable public access | Parts 7, 9 | 10.x answer from the VM, `ForbiddenByConnection` from Cloud Shell |
| Defender for Key Vault deferred to Day 20 | 11 | Note in evidence |
| Failure tests: Contributor, Reader, workload scope, public access | Part 8 | Matrix |
| Standard vs Premium decision | 11 | Decision note |

---

## Budget and cost estimate

Prices for Canada Central from the Azure retail price API (Key Vault Standard):

| Item | Price | Lab usage | Estimate |
|---|---|---|---:|
| Secret, key (RSA 2048), certificate operations | US$0.03 per 10,000 | about 300 | < US$0.01 |
| Automated key rotation | **US$1 per rotation** | rotation policy set to rotate ~11 months out, so **none** before Day 30. "Rotate now" (optional) also counts as a rotation | US$0 (US$1 if you click Rotate now) |
| Certificate renewal request | **US$3 per renewal** | auto-renew at 80% of a 12-month lifetime, so **none** before Day 30. Avoid **New version** on certificates. | US$0 |
| Probe VM `Standard_B2ats_v2` Linux + Standard HDD | about US$0.01/hr | under 2 hours | US$0.02 |
| Vault private endpoint (from Day 10, already running) | about US$0.01/hr | already in your baseline | US$0 extra |
| Log Analytics | 5 GB/month free, cap 0.2 GB/day | a few MB | US$0 |
| **Total** | | | **about US$0.05** |

---

## Architecture you will verify

```mermaid
flowchart LR
    subgraph VNET["vnet-app 10.21.0.0/16"]
      VM["vm-sc500-probe (snet-app)<br/>system-assigned identity<br/>no public IP, no SSH"]
      PE["pe-&lt;vault&gt;-vault<br/>snet-private-endpoints 10.21.3.0/24"]
    end
    VM -->|"1. token from IMDS 169.254.169.254"| ENTRA["Microsoft Entra ID"]
    VM -->|"2. DNS: vault.azure.net -> privatelink -> 10.21.3.x"| DNS["privatelink.vaultcore.azure.net<br/>(rg-sc500-core-cc, linked to vnet-app + vnet-hub)"]
    VM -->|"3. HTTPS GET one secret"| PE --> KV["Day 10 Key Vault (Standard, RBAC)<br/>public access: Disabled<br/>soft delete + purge protection"]
    CS["Cloud Shell (public)"] -. "ForbiddenByConnection after Part 9" .-> KV
    KV -->|"AuditEvent"| LAW["law-sc500-sec-cc"]
```

---

## Part 0: Prep and state check (15 min)

### 0.1 Cost checkpoint
**Cost Management > Cost analysis > Daily costs.** Fill in the checkpoint block of your evidence log.

### 0.2 Cloud Shell variables
```bash
cat > ~/d10.env <<'EOF'
export LOC=canadacentral
export RG_DATA=rg-sc500-data-cc
export RG_CORE=rg-sc500-core-cc
export RG_SEC=rg-sc500-sec-cc
export SUFFIX=CHANGE_ME
export KV=CHANGE_ME                      # your Day 10 vault name
export LAW=law-sc500-sec-cc
export VM=vm-sc500-probe
export DOMAIN=$(az ad signed-in-user show --query userPrincipalName -o tsv | cut -d@ -f2)
export TENANT_ID=$(az account show --query tenantId -o tsv)
EOF
nano ~/d10.env; source ~/d10.env
az keyvault list -g $RG_DATA --query "[].name" -o tsv     # find the vault name if you forgot it
```

Then add the IDs:
```bash
cat >> ~/d10.env <<EOF
export KV_ID=$(az keyvault show -n $KV --query id -o tsv)
export OP_ID=$(az ad user show --id platform.operator@$DOMAIN --query id -o tsv)
export SEC_ID=$(az ad user show --id security.operator@$DOMAIN --query id -o tsv)
export DEV_ID=$(az ad user show --id dev.pathfinder@$DOMAIN --query id -o tsv)
asuser() { local u=\$1; shift; AZURE_CONFIG_DIR=\$HOME/.az-\$u az "\$@"; }
EOF
source ~/d10.env
```

`asuser op ...` runs the CLI as another user in its own profile, the same way as Day 9. Sign the three test users in once (use an InPrivate window for each device-code prompt):
```bash
asuser op  login --use-device-code --allow-no-subscriptions --tenant $TENANT_ID   # platform.operator
asuser sec login --use-device-code --allow-no-subscriptions --tenant $TENANT_ID   # security.operator
asuser dev login --use-device-code --allow-no-subscriptions --tenant $TENANT_ID   # dev.pathfinder
```

### 0.3 State check and a temporary firewall opening
```bash
az keyvault show -n $KV --query "{sku:properties.sku.name, rbac:properties.enableRbacAuthorization, softDelete:properties.enableSoftDelete, \
retentionDays:properties.softDeleteRetentionInDays, purgeProtection:properties.enablePurgeProtection, public:properties.publicNetworkAccess, \
defaultAction:properties.networkAcls.defaultAction, bypass:properties.networkAcls.bypass}" -o jsonc
az network private-endpoint-connection list --id $KV_ID --query "[].{pe:properties.privateEndpoint.id, state:properties.privateLinkServiceConnectionState.status}" -o table
```

Expected after Day 10: `standard`, `rbac: true`, `softDelete: true`, `purgeProtection: true`, `public: Disabled`, one **Approved** private endpoint.

Cloud Shell is a public client, so open a **narrow** exception for the lab:

```bash
CS_IP=$(curl -s https://api.ipify.org); echo "export CS_IP=$CS_IP" >> ~/d10.env; echo $CS_IP
```

**Key vault > Settings > Networking > Firewalls and virtual networks**

| Setting | Value |
|---|---|
| Allow access from | **Allow public access from specific virtual networks and IP addresses** |
| IP address or CIDR | the Cloud Shell IP, plus your browser IP (**Add your client IP address**) |
| Allow trusted Microsoft services to bypass this firewall | leave as it is (Day 10 design: off unless a service needs it) |

**Apply.** CLI equivalent:
```bash
az keyvault update -n $KV --public-network-access Enabled --default-action Deny
az keyvault network-rule add -n $KV --ip-address $CS_IP/32
```

### 0.4 AuditEvent logs before any test
1. Create `law-sc500-sec-cc` first if it doesn't exist yet (same as [Day 13 step 0.3](day-13-guided.md#03-security-log-analytics-workspace-reused-on-day-28), daily cap 0.2 GB). Day 28 onboards Sentinel onto it, so this is the "security workspace" the brief refers to.
2. **Key vault > Monitoring > Diagnostic settings > + Add diagnostic setting:** name `diag-kv-to-law`, category **audit** group (or **AuditEvent**), destination **law-sc500-sec-cc**, **Save**.

```bash
az monitor diagnostic-settings list --resource $KV_ID --query "[].{name:name, logs:logs[?enabled].category || logs[?enabled].categoryGroup}" -o jsonc
```

---

## Part 1: Vault baseline (10 min)

**Key vault > Settings > Properties** and **Settings > Access configuration**. Confirm each row:

| Setting | Required value | Why |
|---|---|---|
| Pricing tier | **Standard** | No HSM requirement (see the decision note in Part 11) |
| Permission model | **Azure role-based access control** | Data access is granted with roles, which Contributor cannot hand out. With vault access policies, anyone with Contributor can write an access policy and read every secret. |
| Soft delete | Enabled (always on for new vaults) | Deleted objects recoverable for the retention period |
| Days to retain deleted vaults | 7 to 90, **fixed at creation** | Can't be changed later |
| Purge protection | **Enabled** | Nobody, including Owners, can purge before retention ends. **Can never be turned off.** |

If your vault still uses access policies, switch it now: **Access configuration > Azure role-based access control > Apply**. Grant yourself **Key Vault Administrator** first, or you lock yourself out of the data plane. If purge protection is off: **Properties > Enable purge protection > Save** (this can't be undone, and that's the point).

---

## Part 2: Separate data roles (15 min)

**Key vault > Access control (IAM) > + Add > Add role assignment**, one at a time, scope = the vault:

| Role | Member | Can | Cannot |
|---|---|---|---|
| **Key Vault Secrets Officer** | `platform.operator` | create, rotate, delete secrets; read values | touch keys or certificates |
| **Key Vault Certificates Officer** | `platform.operator` | manage certificates and their policies | read the certificate's private key secret value |
| **Key Vault Crypto Officer** | `security.operator` | create, rotate, delete keys; use them | read secrets |
| **Key Vault Reader** | `dev.pathfinder` | list and read **metadata** of all objects | read any secret value or use any key |

CLI equivalent:
```bash
for a in "$OP_ID|Key Vault Secrets Officer" "$OP_ID|Key Vault Certificates Officer" "$SEC_ID|Key Vault Crypto Officer" "$DEV_ID|Key Vault Reader"; do
  az role assignment create --assignee-object-id ${a%%|*} --assignee-principal-type User --role "${a##*|}" --scope $KV_ID -o none
done
az role assignment list --scope $KV_ID --query "[].{who:principalName, role:roleDefinitionName}" -o table
```

Write down **who can grant these roles**: only principals with `Microsoft.Authorization/roleAssignments/write` (Owner, User Access Administrator, RBAC Administrator, or **Key Vault Data Access Administrator**, which can only hand out Key Vault data roles). Contributor can't. That's why the RBAC model holds.

---

## Part 3: Secret, key and certificate with lifecycle settings (20 min)

Do this part as **yourself** (vault admin). Part 8 tests what each role can do.

### 3.1 Versioned synthetic secret with an expiry
**Objects > Secrets > + Generate/Import**

| Field | Value |
|---|---|
| Upload options | Manual |
| Name | `pathfinder-day10-synthetic` |
| Secret value | `synthetic-not-real-` plus a few random characters |
| Content type | `text/plain; synthetic` |
| Set activation date | now |
| Set expiration date | **today + 30 days** |
| Enabled | Yes |

**Create.** Then create the decoy that the workload must **not** be able to read (Part 6):

```bash
az keyvault secret set --vault-name $KV -n pathfinder-other-secret --value "synthetic-decoy-$(openssl rand -hex 6)" \
  --expires $(date -u -d '+30 days' +%Y-%m-%dT%H:%MZ) -o none
az keyvault secret list --vault-name $KV --query "[].{name:name, enabled:attributes.enabled, expires:attributes.expires}" -o table
```

The expiry date doesn't stop reads. It drives **near-expiry Event Grid events** and the Defender/Azure Policy finding *"Key Vault secrets should have an expiration date"*. You will see it on Day 19.

### 3.2 RSA key with permitted operations and a rotation policy
**Objects > Keys > + Generate/Import:** Name `pathfinder-data-key`, Key type **RSA**, RSA key size **2048**, Enabled **Yes**, no expiry here (the rotation policy sets it). **Create.**

**Permitted operations:** open the key **> current version** and leave only **Wrap Key**, **Unwrap Key**, **Sign** and **Verify** ticked (untick Encrypt and Decrypt). **Save.** A wrapping key never needs to encrypt bulk data directly.

**Rotation policy:** key **> Rotation policy**

| Field | Value |
|---|---|
| Expiry time | **1 year** |
| Enable auto rotation | **Enabled** |
| Rotation option | **Automatically renew at a given time before expiry**: **30 days** |
| Notification option | 30 days before expiry |

**Save.** Don't select **Rotate now** yet (see 4.2).

CLI equivalent and check:
```bash
cat > /tmp/rot.json <<'EOF'
{"lifetimeActions":[{"trigger":{"timeBeforeExpiry":"P30D"},"action":{"type":"Rotate"}},
                    {"trigger":{"timeBeforeExpiry":"P30D"},"action":{"type":"Notify"}}],
 "attributes":{"expiryTime":"P1Y"}}
EOF
az keyvault key create --vault-name $KV -n pathfinder-data-key --kty RSA --size 2048 --ops wrapKey unwrapKey sign verify -o none 2>/dev/null
az keyvault key rotation-policy update --vault-name $KV -n pathfinder-data-key --value /tmp/rot.json -o none
az keyvault key rotation-policy show --vault-name $KV -n pathfinder-data-key -o jsonc
az keyvault key show --vault-name $KV -n pathfinder-data-key --query "{ops:key.keyOps, kty:key.kty, expires:attributes.expires}" -o jsonc
```

Expected: `keyOps` = wrapKey, unwrapKey, sign, verify, and an expiry about one year out. The first automatic rotation would happen in about 11 months, so it never bills during this project.

### 3.3 Self-signed test certificate with a lifetime action
**Objects > Certificates > + Generate/Import**

| Field | Value |
|---|---|
| Method | Generate |
| Name | `pathfinder-test-cert` |
| Type of CA | **Self-signed certificate** |
| Subject | `CN=pathfinder.nces.test` |
| DNS names | `pathfinder.nces.test` |
| Validity period (months) | **12** |
| Content type | PEM |
| Lifetime action type | **Automatically renew at a given percentage lifetime**, **80** |
| Advanced policy configuration | Key type RSA 2048, **Exportable private key: No**, Reuse key on renewal: No |

**Create.** Status shows *Completed* within a minute.

```bash
az keyvault certificate show --vault-name $KV -n pathfinder-test-cert \
  --query "{subject:policy.x509CertificateProperties.subject, months:policy.x509CertificateProperties.validityInMonths, \
  exportable:policy.keyProperties.exportable, action:policy.lifetimeActions[0]}" -o jsonc
az keyvault key list --vault-name $KV --query "[].name" -o tsv; az keyvault secret list --vault-name $KV --query "[].name" -o tsv
```

The certificate also created a **key** and a **secret** with the same name, both managed by the certificate. That is why **Certificates Officer** alone can't export the private key: reading the secret value needs **Secrets User/Officer**. With `exportable: false`, the private key can't leave the vault at all. Auto-renew at 80% of 12 months means the first renewal (US$3) would come in about 9.6 months, so never during this project.

---

## Part 4: Rotate, disable an old version, prove failure, recover (15 min)

### 4.1 Secret: manual rotation by new version
**Secrets > pathfinder-day10-synthetic > + New Version:** new value `synthetic-not-real-v2-...`, same 30-day expiry. **Create.** The list now shows two versions, and the newest is **current**.

```bash
az keyvault secret list-versions --vault-name $KV -n pathfinder-day10-synthetic \
  --query "sort_by([],&attributes.created)[].{version:id, enabled:attributes.enabled, created:attributes.created}" -o table
OLD_SECRET=$(az keyvault secret list-versions --vault-name $KV -n pathfinder-day10-synthetic --query "sort_by([],&attributes.created)[0].id" -o tsv)
echo "export OLD_SECRET=$OLD_SECRET" >> ~/d10.env
```

**Disable the old version:** open the **older** version **> Enabled: untick > Save**.

```bash
az keyvault secret show --id $OLD_SECRET --query value -o tsv 2>&1 | grep -oE "SecretDisabled|Operation get is not allowed on a disabled secret"
az keyvault secret show --vault-name $KV -n pathfinder-day10-synthetic --query "length(value)" -o tsv   # current version still readable (length only)
```

Expected: `Operation get is not allowed on a disabled secret` (code `Forbidden`, inner `SecretDisabled`) for the old version, and a number for the current one.

**Recover:** open the old version, tick **Enabled**, **Save**, and re-run the first command. It now returns a value: use `--query "length(value)"` instead of printing it. In production you disable rather than delete an old version during a rollout, so you can roll back.

### 4.2 Key: manual rotation, disabled version, failure, recovery
**Keys > pathfinder-data-key > + New Version** (Generate, RSA 2048), then set its permitted operations again (wrap, unwrap, sign, verify). This is a manual rotation and costs nothing extra.

> **Rotate now** on the Rotation policy blade does the same thing using the policy. It counts as a key rotation, billed at **US$1**. Click it **once at most** if you want to see policy-driven rotation, or skip it.

```bash
OLD_KEY=$(az keyvault key list-versions --vault-name $KV -n pathfinder-data-key --query "sort_by([],&attributes.created)[0].kid" -o tsv)
echo "export OLD_KEY=$OLD_KEY" >> ~/d10.env
az keyvault key set-attributes --id $OLD_KEY --enabled false -o none          # portal: old version > Enabled: off > Save
DIGEST=$(printf 'pathfinder' | openssl dgst -sha256 -binary | base64)
az keyvault key sign --id $OLD_KEY --algorithm RS256 --digest $DIGEST 2>&1 | grep -oE "disabled|Forbidden" | head -1   # fails
az keyvault key sign --vault-name $KV -n pathfinder-data-key --algorithm RS256 --digest $DIGEST --query kid -o tsv     # current works
az keyvault key set-attributes --id $OLD_KEY --enabled true -o none           # recover
az keyvault key sign --id $OLD_KEY --algorithm RS256 --digest $DIGEST --query kid -o tsv                              # works again
```

Why disable and not delete old key versions: data wrapped with the old version can only be unwrapped by that version. Disabling is a reversible way to find out who still depends on it.

### 4.3 Object recovery with soft delete and purge protection
```bash
az keyvault secret set --vault-name $KV -n pathfinder-temp-delete-test --value synthetic-temp -o none
az keyvault secret delete --vault-name $KV -n pathfinder-temp-delete-test -o none
az keyvault secret list-deleted --vault-name $KV --query "[].{name:name, scheduledPurge:scheduledPurgeDate}" -o table
az keyvault secret purge --vault-name $KV -n pathfinder-temp-delete-test 2>&1 | grep -oE "purge protection|Forbidden|not allowed" | head -1   # refused
az keyvault secret recover --vault-name $KV -n pathfinder-temp-delete-test -o none
az keyvault secret show --vault-name $KV -n pathfinder-temp-delete-test --query "attributes.enabled"                                     # true
```

Portal: **Secrets > Manage deleted secrets** shows the item, with **Recover** available and **Purge** refused. This is the ransomware and insider protection: even an Owner can't make the secret disappear before retention ends.

---

## Part 5: AuditEvent logs (10 min)

Wait about 5 to 10 minutes after Part 4, then **law-sc500-sec-cc > Logs**:

```kusto
// Every data-plane call in the last 2 hours: who, what, result, from where
AzureDiagnostics
| where TimeGenerated > ago(2h) and ResourceProvider == "MICROSOFT.KEYVAULT" and Category == "AuditEvent"
| project TimeGenerated, OperationName, ResultSignature, httpStatusCode_d,
          Caller = coalesce(identity_claim_upn_s, identity_claim_appid_g, identity_claim_oid_g),
          CallerIPAddress, Object = tostring(split(id_s, "/")[4]), isAddressAuthorized_b
| order by TimeGenerated desc
```

```kusto
// Denied calls only: the ones you'd alert on
AzureDiagnostics
| where ResourceProvider == "MICROSOFT.KEYVAULT" and Category == "AuditEvent" and httpStatusCode_d in (401, 403)
| summarize Denied = count(), Ops = make_set(OperationName) by Caller = coalesce(identity_claim_upn_s, identity_claim_oid_g), ResultSignature, CallerIPAddress
```

If your diagnostic setting writes to the **resource-specific** table, query `AZKVAuditLogs` instead (columns `OperationName`, `ResultSignature`, `CallerIpAddress`, `Identity`). You should see `SecretGet` 403 for the disabled version, `KeyPurge`/`SecretPurge` refused, `KeySign` and the role tests from Part 8.

---

## Part 6: Workload identity: a managed identity reads one secret (20 min)

The "low-cost workload" is a tiny Linux VM **inside `vnet-app`**, so it reaches the private-only vault through the private endpoint. It has no public IP and no SSH: you drive it with **Run Command**, and it authenticates with its **system-assigned managed identity**. No credential exists anywhere.

### 6.1 Create the probe VM
**Virtual machines > + Create > Azure virtual machine**

| Tab | Setting | Value |
|---|---|---|
| Basics | Resource group | `rg-sc500-data-cc` |
| | Name | `vm-sc500-probe` |
| | Region / Availability | Canada Central / No infrastructure redundancy required |
| | Security type | **Trusted launch virtual machines** |
| | Image | **Ubuntu Server 24.04 LTS - x64 Gen2** |
| | Size | **Standard_B2ats_v2** |
| | Authentication | Password (any strong value; you never use it) |
| | Public inbound ports | **None** |
| Disks | OS disk type | **Standard HDD**, **Delete with VM** ticked |
| Networking | Virtual network / Subnet | `vnet-app` / `snet-app` |
| | Public IP | **None** |
| | NIC network security group | **None** (the subnet's `nsg-app` applies) |
| | Delete NIC when VM is deleted | ticked |
| Management | **Enable system assigned managed identity** | **ticked** |
| | Auto-shutdown | On, tonight, as a safety net |
| Monitoring | Boot diagnostics | Enable with managed storage account |

**Review + create > Create.** CLI equivalent:
```bash
SNET_ID=$(az network vnet subnet show -g $RG_CORE --vnet-name vnet-app -n snet-app --query id -o tsv)
az vm create -g $RG_DATA -n $VM --image Ubuntu2404 --size Standard_B2ats_v2 --subnet $SNET_ID \
  --public-ip-address "" --nsg "" --assign-identity '[system]' --security-type TrustedLaunch \
  --enable-secure-boot true --enable-vtpm true --storage-sku Standard_LRS \
  --os-disk-delete-option Delete --nic-delete-option Delete \
  --admin-username probeadmin --admin-password "$(openssl rand -base64 18)Aa1!" -o table
az vm auto-shutdown -g $RG_DATA -n $VM --time 2300 -o none
export VM_MI=$(az vm show -g $RG_DATA -n $VM --query identity.principalId -o tsv); echo "export VM_MI=$VM_MI" >> ~/d10.env
```

### 6.2 Grant Key Vault Secrets User on ONE secret
**Secrets > pathfinder-day10-synthetic > Access control (IAM) > + Add > Add role assignment:** role **Key Vault Secrets User**, **Managed identity > Virtual machine > vm-sc500-probe**. The scope line must end in `/secrets/pathfinder-day10-synthetic`. **Review + assign.**

```bash
SECRET_SCOPE="$KV_ID/secrets/pathfinder-day10-synthetic"
az role assignment create --assignee-object-id $VM_MI --assignee-principal-type ServicePrincipal \
  --role "Key Vault Secrets User" --scope "$SECRET_SCOPE" -o none 2>/dev/null
az role assignment list --assignee $VM_MI --all --query "[].{role:roleDefinitionName, scope:scope}" -o table
```

Secret-level scope is the narrowest supported scope. Vault scope would let the identity read **every** secret, including the certificate's private key.

### 6.3 Retrieve the secret with the identity (value never shown)
Wait 2 to 5 minutes for the role to propagate. Then, from Cloud Shell:

```bash
cd ~ && (git clone -q https://github.com/jomojay/SC-500.git 2>/dev/null || git -C SC-500 pull -q)
P=~/SC-500/IaC/day-09-11-data-security/scripts
az vm run-command invoke -g $RG_DATA -n $VM --command-id RunShellScript --scripts @$P/probe-kv.sh \
  --parameters $KV pathfinder-day10-synthetic pathfinder-other-secret --query "value[0].message" -o tsv
```

Portal alternative: **VM > Operations > Run command > RunShellScript**, paste the contents of [`probe-kv.sh`](../../IaC/day-09-11-data-security/scripts/probe-kv.sh) with the three values hard-coded at the top, then **Run**.

Expected output:
```
== 1. DNS from inside the VNet (expect privatelink CNAME + 10.x address)
10.21.3.x       <vault>.privatelink.vaultcore.azure.net <vault>.vault.azure.net
== 2. Managed identity token from IMDS (no secret stored on the VM)
token acquired (length ...)
-- GET authorized secret pathfinder-day10-synthetic (expect 200) -> HTTP 200
   secret value length: 2x (value not printed)
-- GET other secret pathfinder-other-secret (expect 403) -> HTTP 403
   error: Forbidden - Caller is not authorized to perform action on resource...
-- LIST secrets (expect 403: role is scoped to one secret) -> HTTP 403
```

That one output covers three objectives: the identity reads **only** the authorized secret, the request went over the **private endpoint**, and no value appears in your evidence.

---

## Part 7: Private endpoint and private DNS (10 min)

Your Day 10 vault already has a private endpoint (0.3). Confirm each part of the chain:

```bash
PE_ID=$(az network private-endpoint-connection list --id $KV_ID --query "[0].properties.privateEndpoint.id" -o tsv); echo $PE_ID
az network private-endpoint show --ids $PE_ID --query "{subnet:subnet.id, ip:customDnsConfigs[0].ipAddresses[0], fqdn:customDnsConfigs[0].fqdn}" -o jsonc
az network private-dns record-set a list -g $RG_CORE -z privatelink.vaultcore.azure.net --query "[].{name:name, ip:aRecords[0].ipv4Address}" -o table
az network private-dns link vnet list -g $RG_CORE -z privatelink.vaultcore.azure.net --query "[].{link:name, vnet:virtualNetwork.id, state:virtualNetworkLinkState}" -o table
nslookup $KV.vault.azure.net | tail -4     # from Cloud Shell: a PUBLIC address (Cloud Shell is not in vnet-app)
```

Expected: endpoint in `snet-private-endpoints`, an A record `<vault>` pointing to the same 10.21.3.x, links to `vnet-app` (and `vnet-hub`), and the probe output in 6.3 resolving to that IP.

**If the private endpoint is missing** (for example, a redo from scratch): **Networking > Private endpoint connections > + Create**

| Tab | Setting | Value |
|---|---|---|
| Basics | RG / Name / Region | `rg-sc500-data-cc` / `pe-<vault>-vault` / Canada Central |
| Resource | Target sub-resource | `vault` |
| Virtual Network | VNet / Subnet | `vnet-app` / `snet-private-endpoints` |
| DNS | Integrate with private DNS zone | **Yes**, zone `privatelink.vaultcore.azure.net` in **`rg-sc500-core-cc`** (reuse it if it exists) |

Then link the zone to `vnet-hub` too (**Private DNS zone > Virtual network links > + Add**, name `link-vnet-hub`).

**Broken-DNS exercise (optional, 3 minutes):** temporarily remove the `link-vnet-app` link, re-run 6.3, and see step 1 resolve to a **public** IP and the call fail. Re-add the link and retest. It shows that DNS is part of the security boundary.

---

## Part 8: Failure test matrix

First give `dev.pathfinder` a **temporary Contributor** role on the vault, so you can prove that a management-plane role doesn't open the data plane:
```bash
az role assignment create --assignee-object-id $DEV_ID --assignee-principal-type User --role Contributor --scope $KV_ID -o none
sleep 120
```

Run the tests (each test user is signed in from 0.2):

```bash
S="https://$KV.vault.azure.net/secrets/pathfinder-day10-synthetic"
echo "T1 Contributor + Reader cannot read value:"; asuser dev keyvault secret show --id $S --query "length(value)" 2>&1 | grep -oE "Forbidden|not authorized" | head -1
echo "T2 Reader sees metadata:";                  asuser dev keyvault secret list --vault-name $KV --query "[].name" -o tsv
echo "T3 Crypto Officer cannot read secrets:";    asuser sec keyvault secret show --id $S 2>&1 | grep -oE "Forbidden|not authorized" | head -1
echo "T4 Crypto Officer can sign:";               asuser sec keyvault key sign --vault-name $KV -n pathfinder-data-key --algorithm RS256 --digest $(printf x | openssl dgst -sha256 -binary | base64) --query kid -o tsv
echo "T5 Secrets Officer cannot use keys:";       asuser op keyvault key sign --vault-name $KV -n pathfinder-data-key --algorithm RS256 --digest $(printf x | openssl dgst -sha256 -binary | base64) 2>&1 | grep -oE "Forbidden|not authorized" | head -1
echo "T6 Contributor cannot grant itself a data role:"; asuser dev role assignment create --assignee $DEV_ID --role "Key Vault Secrets User" --scope $KV_ID 2>&1 | grep -oE "AuthorizationFailed" | head -1
```

| # | Test | Expected | Actual |
|---|---|---|---|
| 1 | Contributor (with Key Vault Reader) reads a secret value | Forbidden | |
| 2 | Key Vault Reader lists secret names and metadata | names listed | |
| 3 | Crypto Officer reads a secret | Forbidden | |
| 4 | Crypto Officer signs with the key | success | |
| 5 | Secrets Officer signs with the key | Forbidden | |
| 6 | Contributor grants itself a data role | `AuthorizationFailed` | |
| 7 | Workload reads authorized secret / other secret / list | 200 / 403 / 403 (6.3) | |
| 8 | Disabled secret version / disabled key version | `SecretDisabled` / disabled-key error (Part 4) | |
| 9 | Purge with purge protection on | refused (4.3) | |
| 10 | Public client after private-only | `ForbiddenByConnection` (9.3) | |
| 11 | Audit log shows the denials | rows in the Part 5 query | |

Remove the temporary Contributor right away:
```bash
az role assignment delete --assignee $DEV_ID --role Contributor --scope $KV_ID
```

---

## Part 9: Teardown: back to private-only

### 9.1 Delete the probe VM
```bash
az vm delete -g $RG_DATA -n $VM --yes          # OS disk and NIC go with it (delete options set in 6.1)
az resource list -g $RG_DATA --query "[?contains(name,'vm-sc500-probe')].{name:name,type:type}" -o table   # empty
```

### 9.2 Remove temporary role assignments
```bash
# The VM identity's assignment is now orphaned ("Identity not found"): remove it
az role assignment list --scope "$KV_ID/secrets/pathfinder-day10-synthetic" --query "[?principalName==''].id" -o tsv | xargs -r -n1 az role assignment delete --ids
# The four test-role assignments from Part 2 (the brief calls them test roles)
for a in "$OP_ID|Key Vault Secrets Officer" "$OP_ID|Key Vault Certificates Officer" "$SEC_ID|Key Vault Crypto Officer" "$DEV_ID|Key Vault Reader"; do
  az role assignment delete --assignee ${a%%|*} --role "${a##*|}" --scope $KV_ID
done
az role assignment list --scope $KV_ID --query "[].{who:principalName, role:roleDefinitionName, scope:scope}" -o table
```
Keep any assignments created by **Day 13** (Web App identity) or **Day 17** (`id-sc500-pathfinder-api`) on `pathfinder-synthetic-config`. Those are not today's.

### 9.3 Close the firewall and prove it
**Networking > Firewalls and virtual networks > Disable public access > Apply.** Or:
```bash
az keyvault network-rule remove -n $KV --ip-address $CS_IP/32 -o none
az keyvault update -n $KV --public-network-access Disabled -o none
sleep 60
az keyvault secret show --vault-name $KV -n pathfinder-day10-synthetic --query "length(value)" 2>&1 | grep -oE "ForbiddenByConnection|Public network access is disabled" | head -1
az keyvault show -n $KV --query "{public:properties.publicNetworkAccess, ipRules:properties.networkAcls.ipRules}" -o jsonc
```
Expected: `ForbiddenByConnection` and `public: Disabled` with no IP rules.

### 9.4 Keep and clean
- **Keep:** the vault, its private endpoint and DNS zone, the secret, key (with rotation policy), certificate and diagnostic setting. Days 13, 17 and 20 use them, and Day 30 removes everything.
- **Clean:** `pathfinder-temp-delete-test` can stay (it is free) or be deleted. With purge protection it then sits soft-deleted until retention ends, which is fine.
- Sign the test users out: `rm -rf ~/.az-op ~/.az-sec ~/.az-dev`.
- **End-of-day cost check:** Cost Management, grouped by resource. Key Vault should show cents and no "Automated Key Rotation" charge unless you clicked Rotate now.

---

## Part 10: Bicep replay

Folder: [`IaC/day-09-11-data-security`](../../IaC/day-09-11-data-security)

```
day10.bicep                  subscription scope, creates rg-sc500-d10-bicep-cc
day10.bicepparam             your values (no secrets; the synthetic value is generated at deploy time)
modules/keyvault.bicep       Standard vault, RBAC, soft delete 7 days, purge protection, firewall (bypass None),
                             secret with 30-day expiry + decoy, RSA-2048 key (wrap/unwrap/sign/verify) with rotation policy,
                             4 separated role assignments, Secrets User on ONE secret for the workload, AuditEvent logs
modules/network.bicep        replay VNet (snet-pe, snet-probe), never peered          [only with a cost switch on]
modules/private-endpoint.bicep  PE + its own privatelink.vaultcore.azure.net zone + link [deployPrivateEndpoint]
modules/probe-vm.bicep       B2ats_v2 Trusted Launch, system identity, no public IP     [deployProbeVm]
scripts/probe-kv.sh          the same Run Command probe used in 6.3
```

The replay uses its own vault, VNet and Private DNS zone, so it never touches the Day 10 vault or the shared zone in `rg-sc500-core-cc`. The certificate isn't in Bicep because certificates are a data-plane object; create it with the 3.3 CLI command if you want it.

### 10.1 Validate (free)
```bash
source ~/d10.env; cd ~/SC-500/IaC/day-09-11-data-security
WS_ID=$(az monitor log-analytics workspace show -g $RG_SEC -n $LAW --query id -o tsv)
az bicep build --file day10.bicep
az deployment sub what-if -l $LOC -n d10-bicep -f day10.bicep -p day10.bicepparam -p suffix=$SUFFIX workspaceResourceId=$WS_ID \
  -p roleHolders="{\"secretsOfficer\":\"$OP_ID\",\"cryptoOfficer\":\"$SEC_ID\",\"certificatesOfficer\":\"$OP_ID\",\"metadataReader\":\"$DEV_ID\"}"
```

### 10.2 Deploy the private-only version with the probe (about US$0.02/hr while it exists)
```bash
az deployment sub create -l $LOC -n d10-bicep -f day10.bicep -p day10.bicepparam -p suffix=$SUFFIX workspaceResourceId=$WS_ID \
  -p roleHolders="{\"secretsOfficer\":\"$OP_ID\",\"cryptoOfficer\":\"$SEC_ID\",\"certificatesOfficer\":\"$OP_ID\",\"metadataReader\":\"$DEV_ID\"}" \
  -p deployPrivateEndpoint=true deployProbeVm=true
KVB=$(az deployment sub show -n d10-bicep --query properties.outputs.vaultName.value -o tsv)
az vm run-command invoke -g rg-sc500-d10-bicep-cc -n vm-sc500-probe-d10 --command-id RunShellScript \
  --scripts @scripts/probe-kv.sh --parameters $KVB --query "value[0].message" -o tsv
```
Expected: the same 200 / 403 / 403 pattern as 6.3, with a `10.31.1.x` address.

### 10.3 Teardown
```bash
az group delete -n rg-sc500-d10-bicep-cc --yes
az keyvault list-deleted --query "[?name=='$KVB'].{name:name, purgeAfter:properties.scheduledPurgeDate}" -o table
```
The replay vault stays **soft-deleted for 7 days** and can't be purged (purge protection). It costs nothing in that state and its name is reserved. If you want to deploy the replay again within 7 days, use a different `suffix`.

---

## Part 11: Production notes

**Standard vs Premium (decision note).** Standard keeps keys in software, protected by Microsoft's FIPS 140 Level 1 validated modules. Premium adds **HSM-backed keys** (FIPS 140-3 Level 3) at a higher price per key operation. Choose Premium (or **Managed HSM** for single-tenant control and key sovereignty) only when a regulation, contract or crypto requirement names HSM-backed keys, for example CMK for regulated data or PCI key management. "Sounds more secure" is not a requirement. Pathfinder's POC has synthetic data and no HSM mandate, so Standard is the right choice.

- **Vault per app per environment.** Don't share one vault across workloads: the vault is the blast-radius boundary and the throttling unit.
- **Who gets data roles:** apps get **Secrets User** at secret scope (or vault scope when they need many). Humans get Officer roles through **PIM** (Day 3), time-bound. Hand out **Key Vault Data Access Administrator** with a condition that limits which roles it can assign, instead of Owner.
- **Azure Policy guardrails:** *Key vaults should use RBAC permission model*, *should have deletion protection enabled*, *should disable public network access*, *Key Vault secrets/keys should have an expiration date*, *Keys should have a rotation policy*, *Certificates should have the specified lifetime action triggers*. Start in Audit, then Deny.
- **Rotation that apps survive:** reference secrets **without a version** (Key Vault references, CSI driver with rotation on, as on Day 17), so a new version is picked up automatically. Use Event Grid `SecretNearExpiry` / `CertificateNearExpiry` events to trigger rotation functions. For dual-credential services (storage keys, SQL logins), rotate the inactive credential first.
- **Network:** private endpoint per consuming VNet or a hub with one shared `privatelink.vaultcore.azure.net` zone (and Private DNS Resolver for on-premises). Keep **trusted services bypass** off unless a named service needs it (for example SQL TDE with CMK, Day 11).
- **Monitoring:** alert on 403 spikes, `SecretPurge`/`VaultDelete` attempts and access from unexpected IPs. **Defender for Key Vault** (enabled on Day 20 as a trial) adds anomaly detection: unusual access patterns, Tor IPs, suspicious enumeration.
- **Cost traps:** automated key rotation US$1 each, certificate renewals US$3 each, RSA 3072/4096 and EC keys billed at the "advanced" operation rate (US$0.15 per 10k), and HSM keys billed per key per month on Premium.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| `ForbiddenByConnection` from Cloud Shell during the lab | Firewall exception missing or the Cloud Shell IP changed | Re-run 0.3 with the new IP |
| `Forbidden ... Caller is not authorized` for yourself | Vault is RBAC and you have no data role | Assign yourself **Key Vault Administrator** (or Secrets Officer) at vault scope |
| Probe step 1 resolves to a public IP | Zone not linked to `vnet-app`, or the A record is missing | Part 7 checks; re-add `link-vnet-app` |
| Probe step 2 "No token" | System-assigned identity off | **VM > Security > Identity > System assigned: On** |
| Probe authorized secret returns 403 | Role not propagated (wait 5 min) or assigned at the wrong scope | Recheck 6.2; scope must end in `/secrets/pathfinder-day10-synthetic` |
| Run Command hangs | VM agent not ready yet | Wait 2 to 3 minutes after create; check **VM > Help > Boot diagnostics** |
| Rotation policy save fails "expiryTime" | Rotate trigger longer than expiry | Rotate at 30 days before a 1-year expiry |
| Certificate stuck *In progress* | Policy issue (key size/type) | **Certificate operation** tab shows the error; delete the pending operation and retry |
| Purge works | Purge protection is off | Turn it on (Part 1); it can't be turned off again |

---

## Evidence checklist

Copy [`templates/evidence-log.md`](../../templates/evidence-log.md) to `labs/completed/day-10.md` and attach:

- [ ] Cost checkpoint at start and end
- [ ] Vault properties (Part 1): Standard, RBAC, soft delete days, purge protection
- [ ] IAM list with the four roles (Part 2), and the post-teardown list (9.2)
- [ ] Secret versions with expiry; key rotation policy JSON and keyOps; certificate policy (exportable false, 80% auto-renew)
- [ ] `SecretDisabled` and disabled-key errors, then recovery; purge refused; secret recovered
- [ ] KQL results from Part 5
- [ ] Probe output: private IP, 200 / 403 / 403, value length only
- [ ] Private endpoint, A record and VNet links (Part 7)
- [ ] `ForbiddenByConnection` after closing the firewall
- [ ] Failure test matrix filled in
- [ ] Standard vs Premium decision note; "Defender for Key Vault: Day 20" note

Redact tenant/subscription IDs, object IDs, IPs and every secret value.

---

## Sources

- [Key Vault security features](https://learn.microsoft.com/azure/key-vault/general/security-features) · [Azure RBAC for Key Vault data plane](https://learn.microsoft.com/azure/key-vault/general/rbac-guide) · [RBAC vs access policies](https://learn.microsoft.com/azure/key-vault/general/rbac-access-policy)
- [Soft delete overview](https://learn.microsoft.com/azure/key-vault/general/soft-delete-overview) · [Recovery and purge protection](https://learn.microsoft.com/azure/key-vault/general/key-vault-recovery)
- [Configure key auto-rotation](https://learn.microsoft.com/azure/key-vault/keys/how-to-configure-key-rotation) · [Certificate lifecycle and renewal](https://learn.microsoft.com/azure/key-vault/certificates/overview-renew-certificate)
- [Key Vault logging](https://learn.microsoft.com/azure/key-vault/general/logging) · [Monitor Key Vault](https://learn.microsoft.com/azure/key-vault/general/monitor-key-vault)
- [Key Vault private link](https://learn.microsoft.com/azure/key-vault/general/private-link-service) · [Key Vault network security](https://learn.microsoft.com/azure/key-vault/general/network-security)
- [Managed identities: get a token on a VM (IMDS)](https://learn.microsoft.com/entra/identity/managed-identities-azure-resources/how-to-use-vm-token) · [Run Command for Linux VMs](https://learn.microsoft.com/azure/virtual-machines/linux/run-command)
- [Key Vault pricing](https://azure.microsoft.com/pricing/details/key-vault/) · [About keys (Standard vs Premium vs Managed HSM)](https://learn.microsoft.com/azure/key-vault/keys/about-keys)
