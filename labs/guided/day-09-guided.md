# Day 9 Guided Lab: Storage authorization, SAS, shared-key denial, and Entra Kerberos for Azure Files

> Companion to [`labs/day-09-storage-auth-kerberos.md`](../day-09-storage-auth-kerberos.md). Every objective in that lab is covered here as click-by-click portal steps, verification commands, a Bicep replay and a teardown.
> Checked against Microsoft Learn on **2026-12-05**. Portal labels drift over time. If a label differs, search the blade for the setting name used here.

> **You already finished Day 9.** Use this guide as a reference or to redo the lab. It works on the **existing** Day 8 storage account (`stsc500data<SUFFIX>` in `rg-sc500-data-cc`, private endpoint `pe-stsc500data-blob`) and never asks you to delete it. Every step starts with a check, so if a setting is already in place you just confirm it and move on. The only thing created and deleted today is the optional Kerberos test account in Part 5.

| | |
|---|---|
| **Time** | About 2 hours (blob lanes 75 min, Kerberos lane 45 min) |
| **Region** | Canada Central (`canadacentral`) |
| **Estimated cost** | **Under US$0.05.** Storage transactions and a few MB of logs. The optional Kerberos account is a 5 GiB HDD share that lives for under an hour. |
| **Biggest risk** | Leaving the storage firewall open to your IP after testing (Day 8 ended with public access **Disabled**). Part 6 closes it and proves it. Second risk: turning off Shared Key while something still uses the account key. Part 4.1 checks the logs first. |

---

## Contents

0. [Prep and state check (15 min)](#part-0-prep-and-state-check-15-min)
1. [Container, roles and the Entra-only data plane (20 min)](#part-1-container-roles-and-the-entra-only-data-plane-20-min)
2. [User delegation SAS: create, test, expire, revoke (20 min)](#part-2-user-delegation-sas-create-test-expire-revoke-20-min)
3. [SAS expiration policy and diagnostic logs (15 min)](#part-3-sas-expiration-policy-and-diagnostic-logs-15-min)
4. [Disable Shared Key safely (10 min)](#part-4-disable-shared-key-safely-10-min)
5. [Azure Files with Microsoft Entra Kerberos (45 min, optional hands-on)](#part-5-azure-files-with-microsoft-entra-kerberos-45-min)
6. [Failure test matrix, teardown and cost check](#part-6-failure-test-matrix-teardown-and-cost-check)
7. [Bicep replay](#part-7-bicep-replay)
8. [Decision record: which delegation method?](#part-8-decision-record-which-delegation-method)
9. [Production notes](#part-9-production-notes)
10. [Troubleshooting](#troubleshooting), [evidence checklist](#evidence-checklist), [sources](#sources)

---

## Objective map

| Lab objective (from `day-09-storage-auth-kerberos.md`) | Where it is done | Evidence |
|---|---|---|
| Container with anonymous access disabled | 1.1 | `allowBlobPublicAccess=false`, container access level Private |
| `platform.operator` = Storage Blob Data Contributor at **container** scope; `dev.pathfinder` = Reader on the account only | 1.2 | IAM screenshots showing both scopes |
| Operator uploads with Entra auth; developer cannot read blob contents | 1.3, 1.4 | Upload output, `AuthorizationPermissionMismatch` for dev |
| Short-lived **user delegation SAS** for one blob, HTTPS only, minimum permissions | 2.1 | SAS fields (`skoid`, `sp=r`, `spr=https`) with the signature redacted |
| Test before and after expiry | 2.2, 2.3 | 200 then 403 `AuthenticationFailed` |
| SAS expiration policy | 3.1 | Configuration screenshot + 403 for an over-long SAS |
| Review diagnostic logs | 3.2, 3.3 | `StorageBlobLogs` KQL output |
| Disable Shared Key after checking dependencies; key request fails, Entra still works | Part 4 | `KeyBasedAuthenticationNotPermitted` + successful `--auth-mode login` |
| Compare account SAS, service SAS, user delegation SAS, stored access policy | Part 8 | Decision record |
| Azure Files Entra Kerberos lane (cloud-only identities) | Part 5 | Identity-based access status, admin consent, `klist` output or a labelled simulation |
| CA exception only for the storage app, documented and monitored | 5.5 | CA policy exclusion + sign-in log query |
| Delete the short-lived files account, keep the GPv2 account | 6.3 | `az storage account show` error for the deleted account |

---

## Budget and cost estimate

| Item | Price used | Lab usage | Estimate |
|---|---|---|---:|
| Blob transactions (LRS hot) | about US$0.0065 per 10k writes, US$0.0005 per 10k reads | under 200 operations | < US$0.01 |
| Blob private endpoint (from Day 8, already running) | about US$0.01/hr | already part of your baseline | US$0 extra |
| Log Analytics ingestion | first 5 GB/month free per billing account, daily cap 0.2 GB on `law-sc500-sec-cc` | a few MB | US$0 |
| Kerberos test account: Standard GPv2, 5 GiB transaction-optimized share | about US$0.06 per GiB-month, billed on used data | under 1 hour, almost empty | < US$0.01 |
| Entra Kerberos, share-level RBAC, SAS policy | no charge | | US$0 |
| **Total** | | | **under US$0.05** |

This sits inside the "Persistent PaaS, storage, SQL" bucket from [cost control](../../docs/cost-control.md). There is no burst resource to watch except the Kerberos account, which Part 6 deletes.

---

## Architecture you will verify

```mermaid
flowchart LR
    OP["platform.operator<br/>(Entra token)"] -->|"Blob Data Contributor<br/>on case-docs only"| C["container case-docs<br/>in stsc500data&lt;SUFFIX&gt;<br/>anonymous access: off"]
    DEV["dev.pathfinder<br/>(Entra token)"] -->|"Reader on the account<br/>(management plane only)"| ST["stsc500data&lt;SUFFIX&gt;<br/>(Day 8 GPv2, shared key off)"]
    DEV -. "data read denied" .-> C
    OP -->|"generateUserDelegationKey"| UDK["user delegation key<br/>(max 7 days)"]
    UDK --> SAS["user delegation SAS<br/>sp=r, spr=https, 10 min"]
    EXT["SAS holder"] -->|"HTTPS GET before expiry"| C
    KEY["anyone with the account key"] -. "KeyBasedAuthenticationNotPermitted" .-> ST
    ST -->|"StorageRead/Write/Delete"| LAW["law-sc500-sec-cc"]
    W11["Entra-joined Windows 11"] -->|"Kerberos ticket from Entra<br/>(no domain controller)"| AF["stsc500kerb&lt;SUFFIX&gt;<br/>share 'pilot' (delete today)"]
```

---

## Part 0: Prep and state check (15 min)

### 0.1 Cost checkpoint
**Cost Management > Cost analysis > Daily costs.** Fill in the checkpoint block of your evidence log ([template](../../templates/evidence-log.md)).

### 0.2 Cloud Shell variables
Open **Cloud Shell (Bash)** and save the variables to a file, because Cloud Shell forgets them when it times out:

```bash
cat > ~/d09.env <<'EOF'
export LOC=canadacentral
export RG_DATA=rg-sc500-data-cc
export RG_CORE=rg-sc500-core-cc
export RG_SEC=rg-sc500-sec-cc
export SUFFIX=CHANGE_ME                 # the suffix you used on Day 8
export ST=stsc500data$SUFFIX            # if your Day 8 account has another name, put it here
export DOMAIN=$(az ad signed-in-user show --query userPrincipalName -o tsv | cut -d@ -f2)
export TENANT_ID=$(az account show --query tenantId -o tsv)
export LAW=law-sc500-sec-cc
EOF
nano ~/d09.env      # set SUFFIX (and ST if different)
source ~/d09.env
```

Not sure of the account name? List the GPv2 accounts in the data RG:

```bash
az storage account list -g $RG_DATA --query "[].{name:name,kind:kind,sku:sku.name}" -o table
```

If `DOMAIN` prints something like `contoso.onmicrosoft.com`, it is correct. If you sign in with a guest or personal account, set it by hand to the tenant domain your Day 2 users use.

Add the user object IDs and the account resource ID:

```bash
cat >> ~/d09.env <<EOF
export OP_UPN=platform.operator@$DOMAIN
export DEV_UPN=dev.pathfinder@$DOMAIN
export OP_ID=$(az ad user show --id platform.operator@$DOMAIN --query id -o tsv)
export DEV_ID=$(az ad user show --id dev.pathfinder@$DOMAIN --query id -o tsv)
export ST_ID=$(az storage account show -g $RG_DATA -n $ST --query id -o tsv)
EOF
source ~/d09.env; echo "$OP_ID $DEV_ID"; echo $ST_ID
```

### 0.3 Record the current security state
This tells you which steps are already done:

```bash
az storage account show -g $RG_DATA -n $ST --query "{publicNetwork:publicNetworkAccess, defaultAction:networkAcls.defaultAction, \
ipRules:networkAcls.ipRules[].value, sharedKey:allowSharedKeyAccess, anonymousBlob:allowBlobPublicAccess, \
tls:minimumTlsVersion, httpsOnly:enableHttpsTrafficOnly, oauthDefault:defaultToOAuthAuthentication, sasPolicy:sasPolicy}" -o jsonc
az network private-endpoint list -g $RG_DATA --query "[].{name:name,state:privateLinkServiceConnections[0].privateLinkServiceConnectionState.status}" -o table
```

Expected after Days 8 and 9: `publicNetwork: Disabled`, `anonymousBlob: false`, `tls: TLS1_2`, `httpsOnly: true`, and a private endpoint `pe-stsc500data-blob` that is **Approved**. If your Day 9 run already set `sharedKey: false` and a `sasPolicy`, you will only confirm those in Parts 3 and 4. If you removed the Blob private endpoint at the end of Day 8 (the Day 8 guide suggests it, since no later lab needs it), nothing here changes: every test in this guide goes through the temporary firewall exception in 0.4.

### 0.4 Open a temporary, narrow firewall exception
Day 8 made the account private-only, and Cloud Shell is a public client. So for the duration of this lab you allow **only** your Cloud Shell IP and your browser IP. This is the Storage firewall objective in practice.

```bash
CS_IP=$(curl -s https://api.ipify.org); echo "Cloud Shell IP: $CS_IP"; echo "export CS_IP=$CS_IP" >> ~/d09.env
```

**Storage accounts > (your account) > Security + networking > Networking > Firewalls and virtual networks** (the tab may be called **Public access**):

| Setting | Value |
|---|---|
| Public network access | **Enabled from selected networks** (older label: *Enabled from selected virtual networks and IP addresses*) |
| Virtual networks | leave empty |
| Firewall > Address range | add the Cloud Shell IP. Tick **Add your client IP address** for your browser. |
| Exceptions | leave **Allow Azure services on the trusted services list** as it was |

Select **Save**. Write down the time: it closes in Part 6.

CLI equivalent:
```bash
az storage account update -g $RG_DATA -n $ST --public-network-access Enabled --default-action Deny
az storage account network-rule add -g $RG_DATA -n $ST --ip-address $CS_IP
```

Firewall changes take up to a minute to apply. The private endpoint is unaffected: workloads in `vnet-app` keep using it.

### 0.5 Diagnostic logs (do this before any test)
Logs only capture what happens after they are switched on, so enable them first.

1. If `law-sc500-sec-cc` does not exist yet, create it now exactly as in [Day 13 step 0.3](day-13-guided.md#03-security-log-analytics-workspace-reused-on-day-28): RG `rg-sc500-sec-cc`, Canada Central, then **Usage and estimated costs > Daily cap = 0.2 GB**. Day 13 and Day 28 then reuse it.
2. **Storage account > Monitoring > Diagnostic settings > blob > + Add diagnostic setting**:
   - Name `diag-blob-to-law`
   - Logs: **StorageRead**, **StorageWrite**, **StorageDelete**
   - Destination: **Send to Log Analytics workspace** > `law-sc500-sec-cc`
   - **Save**

If a setting already exists from your first run, open it and confirm the three categories.

---

## Part 1: Container, roles and the Entra-only data plane (20 min)

### 1.1 Container with anonymous access disabled
1. **Settings > Configuration:** confirm **Allow Blob anonymous access = Disabled** and **Default to Microsoft Entra authorization in the Azure portal = Enabled**. **Save** if you changed anything.
2. **Data storage > Containers > + Add container:** Name `case-docs`. **Anonymous access level** is greyed out at **Private (no anonymous access)** because of step 1. Select **Create**. (Skip if `case-docs` exists.)

Account-level `allowBlobPublicAccess=false` is the real control. It overrides any container setting, so nobody can make a container public later without changing the account.

### 1.2 Role assignments at two different planes
**Container `case-docs` > Access control (IAM) > + Add > Add role assignment**

| Field | Value |
|---|---|
| Role | **Storage Blob Data Contributor** |
| Members | User, group, or service principal > `platform.operator` |
| Scope (shown at the top) | `.../blobServices/default/containers/case-docs` |

**Storage account > Access control (IAM) > + Add > Add role assignment**

| Field | Value |
|---|---|
| Role | **Reader** (Job function roles tab) |
| Members | `dev.pathfinder` |

Verify both scopes:
```bash
az role assignment list --all --assignee $OP_ID --query "[?contains(scope,'$ST')].{role:roleDefinitionName,scope:scope}" -o table
az role assignment list --all --assignee $DEV_ID --query "[?contains(scope,'$ST')].{role:roleDefinitionName,scope:scope}" -o table
```

**Why this split matters (exam point):** Reader is a **management-plane** role. It shows the account, its settings and its containers in the portal, but it contains no `Microsoft.Storage/.../blobs/read` **data action**. Owner and Contributor have no blob data actions either. They can, however, list the account keys, which is exactly why Part 4 turns keys off.

### 1.3 Sign in as the test users without leaving Cloud Shell
Give each test user its own Azure CLI profile, so your admin session stays untouched:

```bash
asuser() { local u=$1; shift; AZURE_CONFIG_DIR=$HOME/.az-$u az "$@"; }
echo 'asuser() { local u=$1; shift; AZURE_CONFIG_DIR=$HOME/.az-$u az "$@"; }' >> ~/d09.env

asuser op  login --use-device-code --allow-no-subscriptions --tenant $TENANT_ID   # sign in as platform.operator
asuser dev login --use-device-code --allow-no-subscriptions --tenant $TENANT_ID   # sign in as dev.pathfinder
```

Open the device-code link in an **InPrivate/Incognito** window so you don't sign your admin browser out. If your Day 4 Conditional Access blocks **device code flow**, use an InPrivate portal session as the test user instead, and run the same actions in **Storage browser**. The result codes are the same.

### 1.4 Prove who can touch data
```bash
echo "synthetic resume - not real" > resume-001.txt

# Operator: upload and list with an Entra token (expect success)
asuser op storage blob upload --auth-mode login --account-name $ST -c case-docs -f resume-001.txt -n resume-001.txt --overwrite
asuser op storage blob list   --auth-mode login --account-name $ST -c case-docs --query "[].name" -o tsv

# Developer: management plane works...
asuser dev storage account show -n $ST --query "{name:name, sharedKey:allowSharedKeyAccess}" -o table
# ...data plane does not (expect AuthorizationPermissionMismatch)
asuser dev storage blob list --auth-mode login --account-name $ST -c case-docs -o table
asuser dev storage blob download --auth-mode login --account-name $ST -c case-docs -n resume-001.txt -f /tmp/x.txt
```

Expected for the developer: `This request is not authorized to perform this operation using this permission.` with `ErrorCode:AuthorizationPermissionMismatch`. In the portal as `dev.pathfinder`, the container shows *"You do not have permissions to list the data using your user account with Microsoft Entra ID"*.

`AuthorizationPermissionMismatch` means **authenticated but no data role**. `AuthorizationFailure` means the **network** (firewall) rejected the request. Telling these two apart is the quickest way to troubleshoot storage access.

---

## Part 2: User delegation SAS: create, test, expire, revoke (20 min)

A **user delegation SAS** is signed with a short-lived key that Storage issues to an **Entra identity**. No account key is involved. The token carries the signer's object ID (`skoid`), and it can never grant more than that identity's own RBAC permissions.

### 2.1 Create a 10-minute, read-only, HTTPS-only SAS for one blob
**Portal, as `platform.operator`** (or yourself): **Container case-docs > resume-001.txt > ... > Generate SAS**

| Field | Value |
|---|---|
| Signing method | **User delegation key** |
| Permissions | **Read** only |
| Start | now |
| Expiry | now **+ 10 minutes** |
| Allowed IP addresses | optional: the Cloud Shell IP |
| Allowed protocols | **HTTPS only** |

Select **Generate SAS token and URL** and copy the **Blob SAS URL**.

**CLI equivalent** (the operator's identity signs it):
```bash
EXP=$(date -u -d '+10 minutes' +%Y-%m-%dT%H:%MZ)
SAS_URL=$(asuser op storage blob generate-sas --account-name $ST -c case-docs -n resume-001.txt \
  --permissions r --expiry $EXP --https-only --as-user --auth-mode login --full-uri -o tsv)
echo "$SAS_URL" | sed 's/sig=[^&]*/sig=REDACTED/'
```

Read the redacted URL and find: `skoid` (the signer's object ID), `sp=r` (read only), `spr=https`, `se=` (expiry) and `sr=b` (one blob). Save the **redacted** version as evidence. Never save `sig=`.

### 2.2 Test before expiry
```bash
curl -s -o /dev/null -w "GET with SAS: %{http_code}\n" "$SAS_URL"                                   # 200
curl -s -o /dev/null -w "PUT with read-only SAS: %{http_code}\n" -X PUT -H "x-ms-blob-type: BlockBlob" \
  --data "tamper" "$SAS_URL"                                                                          # 403
curl -s -o /dev/null -w "Plain HTTP: %{http_code}\n" "${SAS_URL/https:/http:}"                      # 400 or 403
```

### 2.3 Test after expiry
Wait until the expiry time passes (`date -u`), then:
```bash
curl -s "$SAS_URL" | grep -oE "<Code>[^<]+</Code>|<AuthenticationErrorDetail>[^<]+"
```
Expected: `AuthenticationFailed` and *"Signed expiry time ... must be after signed start time"* or *"Signature not valid in the specified time frame"*. Nothing had to be revoked: the token simply died.

### 2.4 The kill switch (know it, use it once)
If a user delegation SAS leaks before it expires, you have two options:

- Remove the signer's RBAC role. Their SAS tokens stop working, because Storage checks the signer's permissions on every request.
- Revoke **all** user delegation keys on the account. This breaks every user delegation SAS that account has issued:
  ```bash
  az storage account revoke-delegation-keys -g $RG_DATA -n $ST
  ```
  Create a fresh SAS, run the revoke, and confirm the new SAS returns 403. This is safe in the lab because no app depends on these SAS tokens.

---

## Part 3: SAS expiration policy and diagnostic logs (15 min)

### 3.1 Cap every SAS at 1 hour
**Storage account > Settings > Configuration**

| Setting | Value |
|---|---|
| **Shared access signature (SAS) expiration policy** | **Enabled** |
| **Upper limit for SAS expiry interval** | 0 days, 1 hour, 0 minutes |
| Expiration action | **Block** (production: start with **Log**, then switch to Block; see Part 9) |

**Save.** If the policy is greyed out, the account keys have never been rotated (`keyCreationTime` is null). Rotate key1 and key2 once under **Security + networking > Access keys > Rotate key**, then retry. Rotation is fine even though you are about to disable keys.

CLI check:
```bash
az storage account show -g $RG_DATA -n $ST --query sasPolicy -o jsonc
# set it from the CLI if you prefer:
# az rest --method patch --url "https://management.azure.com$ST_ID?api-version=2024-01-01" \
#   --body '{"properties":{"sasPolicy":{"sasExpirationPeriod":"0.01:00:00","expirationAction":"Block"}}}'
```

Prove that it blocks an over-long token. A user delegation SAS valid for 2 hours is now out of policy:
```bash
LONG=$(asuser op storage blob generate-sas --account-name $ST -c case-docs -n resume-001.txt --permissions r \
  --start $(date -u +%Y-%m-%dT%H:%MZ) --expiry $(date -u -d '+2 hours' +%Y-%m-%dT%H:%MZ) \
  --https-only --as-user --auth-mode login --full-uri -o tsv)
curl -s -o /dev/null -w "2-hour SAS under a 1-hour policy: %{http_code}\n" "$LONG"   # 403
```

The policy also requires a **signed start** (`st=`) field. A SAS without one counts as out of policy.

### 3.2 Read the logs
Wait about 5 minutes for ingestion, then open **law-sc500-sec-cc > Logs** and run:

```kusto
// Who touched case-docs, how they authenticated, and what happened
StorageBlobLogs
| where TimeGenerated > ago(2h) and AccountName == "<your account>"
| project TimeGenerated, OperationName, StatusCode, StatusText, AuthenticationType,
          Requester = coalesce(RequesterUpn, RequesterObjectId), CallerIpAddress, SasExpiryStatus, Uri
| order by TimeGenerated desc
```

Find each test in the output:

| Test | Expected row |
|---|---|
| Operator upload (1.4) | `PutBlob`, 201, `AuthenticationType = OAuth`, operator's UPN |
| Developer list (1.4) | `ListBlobs`, 403, `AuthorizationPermissionMismatch`, developer's UPN |
| SAS read (2.2) | `GetBlob`, 200, `AuthenticationType = DelegationSas` |
| Expired SAS (2.3) | `GetBlob`, 403, `AuthenticationFailed` (or `SasExpired`) |
| 2-hour SAS (3.1) | 403, and `SasExpiryStatus` starts with `Policy violated` |

### 3.3 Two queries worth saving for production
```kusto
// Anything still using account keys or key-signed SAS (run BEFORE disabling Shared Key)
StorageBlobLogs
| where TimeGenerated > ago(7d)
| where AuthenticationType in ("AccountKey", "SAS")
| summarize Requests = count(), LastSeen = max(TimeGenerated) by AccountName, AuthenticationType, CallerIpAddress, UserAgentHeader

// SAS policy violations
StorageBlobLogs
| where SasExpiryStatus startswith "Policy violated"
| summarize count() by AccountName, SasExpiryStatus
```

In `StorageBlobLogs`, `SAS` means a service SAS or account SAS, both signed with the key. `DelegationSas` means a user delegation SAS.

---

## Part 4: Disable Shared Key safely (10 min)

### 4.1 Dependency check
Run the first query from 3.3 against **your account over 7 days**. Then check these known consumers:

| Possible key user | How to check | This lab |
|---|---|---|
| Apps with connection strings | the KQL above, plus search app settings for `AccountKey=` | none on this account |
| Day 13 Function / Logic App | they use **managed identity** against `stsc500d13<SUFFIX>`, a different account | not affected |
| Azure Files SMB with key | `net use` with the storage key | not used |
| Portal blades | **Default to Microsoft Entra authorization** = Enabled (1.1) | covered |

Shared Key authorization covers account keys, **account SAS** and **service SAS**. Turning it off kills all three at once. User delegation SAS keeps working.

### 4.2 Turn it off
**Settings > Configuration > Allow storage account key access = Disabled > Save.**

```bash
az storage account update -g $RG_DATA -n $ST --allow-shared-key-access false   # same thing from the CLI
az storage account show -g $RG_DATA -n $ST --query allowSharedKeyAccess          # false
```

### 4.3 Prove key requests fail and Entra still works
```bash
KEY=$(az storage account keys list -g $RG_DATA -n $ST --query [0].value -o tsv)   # listing keys is still possible for Owners...
az storage blob list --account-name $ST -c case-docs --account-key "$KEY" -o table 2>&1 | grep -o "KeyBasedAuthenticationNotPermitted"
unset KEY                                                                           # ...but the key is now useless
az storage blob list --account-name $ST -c case-docs --auth-mode login --query "[].name" -o tsv   # still works with Entra
asuser op storage blob generate-sas --account-name $ST -c case-docs -n resume-001.txt --permissions r \
  --expiry $(date -u -d '+5 minutes' +%Y-%m-%dT%H:%MZ) --https-only --as-user --auth-mode login --full-uri -o tsv \
  | xargs curl -s -o /dev/null -w "user delegation SAS after key disable: %{http_code}\n"   # 200
```

Expected: `KeyBasedAuthenticationNotPermitted`, then the blob list via Entra, then 200 for a new user delegation SAS. If you also want a **policy guardrail**, look up the built-in Azure Policy *"Storage accounts should prevent shared key access"* (audit/deny). Day 5's initiative is a natural home for it.

---

## Part 5: Azure Files with Microsoft Entra Kerberos (45 min)

**What changed since the lab was written:** Entra-only (cloud-only) identities for Azure Files SMB became **generally available in May 2026**, on both **HDD and SSD** shares, at no extra cost. Your Day 9 brief expected a premium account; a **Standard GPv2** account is now enough. That is why this lane is cheap. Share-level RBAC for Entra-only users and groups is still rolling out by region. If Canada Central rejects it in 5.4, use the fallback described there.

**What you need for the full hands-on test:** a Windows 11 Enterprise/Pro device (or Windows Server 2025) with current cumulative updates that is **Microsoft Entra joined**, plus outbound TCP 445 to Azure (many home ISPs block 445). If you don't have one, do 5.1 to 5.5 for real, mark 5.6 as **simulated**, and capture the screens. The identity and CA design is the exam objective.

### 5.1 Short-lived files account
**Storage accounts > + Create**

| Tab | Setting | Value |
|---|---|---|
| Basics | Resource group | `rg-sc500-data-cc` |
| | Name | `stsc500kerb<SUFFIX>` |
| | Region | Canada Central |
| | Primary service | **Azure Files** |
| | Performance / Redundancy | **Standard**, **LRS** |
| Advanced | Require secure transfer / Minimum TLS | On / **1.2** |
| | Allow enabling anonymous access on containers | Off |
| | **Enable storage account key access** | **Off** |
| | Default to Microsoft Entra authorization in the Azure portal | On |
| Networking | Public network access | Enabled from all networks (SMB needs 445 from your client; this account is deleted within the hour) |
| Tags | `lifetime` | `delete-same-session` |

**Review + create > Create.** Then **Data storage > File shares > + File share:** name `pilot`, access tier **Transaction optimized**, quota **5 GiB** (set under **Provisioning/Size** if shown). **Create.**

```bash
echo "export KST=stsc500kerb$SUFFIX" >> ~/d09.env; source ~/d09.env
```

### 5.2 Enable Microsoft Entra Kerberos as the only identity source
**Storage account `stsc500kerb<SUFFIX>` > Data storage > File shares** (the menu can read **Classic file shares**)

1. Next to **Identity-based access**, select the status (**Not configured**).
2. Under **Microsoft Entra Kerberos**, select **Set up**.
3. Tick **Microsoft Entra Kerberos**. Leave **domain name/GUID** empty: they apply only to hybrid identities, and File Explorer ACL editing is not supported for cloud-only users.
4. **Save.**

Verify that it is the only directory source:
```bash
az storage account show -g $RG_DATA -n $KST --query azureFilesIdentityBasedAuthentication -o jsonc
# expect "directoryServiceOptions": "AADKERB"
```

You can use only one identity source per account (AD DS, Entra Domain Services or Entra Kerberos). "Entra Kerberos as the only source" means no AD DS or Entra Domain Services is involved, which matches the brief's "Entra Domain Services is not a reason to deploy".

### 5.3 Admin consent and cloud-only group SIDs
Enabling Entra Kerberos created an app registration called **[Storage Account] stsc500kerb<SUFFIX>.file.core.windows.net**.

**Admin consent.** **Entra admin center > Entra ID > App registrations > All applications >** that app **> API permissions > Grant admin consent for <tenant> > Yes.** It needs `openid`, `profile` and `User.Read`.

**Cloud-only group support.** Kerberos tickets only carry cloud-only group SIDs if you ask for them. The legacy preview tag `kdc_enable_cloud_group_sids` has been replaced by an optional claim:

1. Same app **> Manage > Token configuration > + Add groups claim**.
2. Membership scope: **Groups assigned to the application** (recommended: keeps tickets small). If your tenant has no Entra ID P1/P2 (needed to assign groups to apps), pick **Security groups** instead.
3. Expand **Kerberos** and tick **Cloud-only group SIDs**. **Save.**
4. If you chose "Groups assigned to the application": **Enterprise applications >** the same app **> Users and groups > + Add user/group >** the pilot group from 5.4.

Don't change anything else on this generated app: it is managed by Storage.

### 5.4 Share-level RBAC for a cloud-only group
1. **Entra admin center > Groups > New group:** Security, name `GRP-Files-Pilot`, membership **Assigned**, member `alex.counsellor`. (Or reuse `GRP-Pathfinder-Users`.)
2. **File share `pilot` > Access control (IAM) > + Add > Add role assignment:** role **Storage File Data SMB Share Contributor**, members **GRP-Files-Pilot**. **Review + assign.**

```bash
SHARE_ID="$(az storage account show -g $RG_DATA -n $KST --query id -o tsv)/fileServices/default/fileshares/pilot"
az role assignment list --scope "$SHARE_ID" --query "[].{role:roleDefinitionName,who:principalName}" -o table
```

**Fallback if the region rejects share-level RBAC for Entra-only principals:** **File shares > Identity-based access > Default share-level permissions > Enable permissions for all authenticated users and groups**, role **Storage File Data SMB Share Contributor**. Write this down as a weaker control (every authenticated tenant user gets share access) and note that NTFS ACLs must then do the narrowing.

### 5.5 Conditional Access: one exclusion, documented and monitored
Entra Kerberos for Azure Files **does not support MFA**. If a CA policy demands MFA for **All resources**, the mount fails with *System error 1327: Account restrictions are preventing this user from signing in*.

**Entra admin center > Protection > Conditional Access > Policies >** your Day 4 MFA policy **> Target resources > Exclude > Select resources > `[Storage Account] stsc500kerb<SUFFIX>.file.core.windows.net` > Save.**

Rules for the exception:
- Exclude **only** this storage app. Never exclude users or groups, and never switch the policy off.
- Compensating controls: the user still did MFA when they signed in to Windows (the PRT). Keep the device compliance / Entra-joined requirement, and keep share-level RBAC narrow.
- Record it in your evidence log: policy name, excluded app, reason, owner, review date (today + 90 days).
- Monitor it:
  ```kusto
  // Sign-ins to the storage app (needs Entra sign-in logs routed to the workspace, set up on Day 28)
  SigninLogs
  | where AppDisplayName startswith "[Storage Account]"
  | project TimeGenerated, UserPrincipalName, AppDisplayName, ResultType, ConditionalAccessStatus, DeviceDetail
  ```
  Until Day 28, use **Entra ID > Monitoring > Sign-in logs**, filter **Application** contains `Storage Account`.

### 5.6 Mount from an Entra-joined Windows 11 client
1. Turn on cloud Kerberos ticket retrieval:
   - **Intune:** **Devices > Configuration > Create > Settings catalog > Kerberos > Cloud Kerberos Ticket Retrieval Enabled = Enabled**, assigned to the device. Or:
   - **Local test device**, elevated prompt:
     ```cmd
     reg add HKLM\SYSTEM\CurrentControlSet\Control\Lsa\Kerberos\Parameters /v CloudKerberosTicketRetrievalEnabled /t REG_DWORD /d 1 /f
     ```
   Reboot or sign out and in again.
2. Sign in to Windows as `alex.counsellor` (a member of `GRP-Files-Pilot`).
3. PowerShell:
   ```powershell
   $acct = "stsc500kerb<SUFFIX>"
   Test-NetConnection "$acct.file.core.windows.net" -Port 445      # TcpTestSucceeded : True
   net use Z: "\\$acct.file.core.windows.net\pilot"
   klist get "cifs/$acct.file.core.windows.net"
   klist | Select-String -Context 0,4 "cifs/$acct"
   ```
4. Expected `klist` entry: `Server: cifs/stsc500kerb<SUFFIX>.file.core.windows.net @ KERBEROS.MICROSOFTONLINE.COM`. That realm means **Entra issued the ticket, with no domain controller**. Create a file on `Z:` to prove write access.
5. **Negative test:** sign in as `dev.pathfinder` (not in the group). `net use` fails with *System error 5: Access is denied*.

Save the `klist` output with the account name redacted.

**If you can't do 5.6:** label it *simulated*, attach screenshots of 5.2 to 5.5, and write down the exact commands and expected outputs above.

---

## Part 6: Failure test matrix, teardown and cost check

### 6.1 Failure test matrix

| # | Test | Command / place | Expected | Actual |
|---|---|---|---|---|
| 1 | Developer reads blob data | 1.4 | `AuthorizationPermissionMismatch` | |
| 2 | Read-only SAS used to write | 2.2 PUT | 403 | |
| 3 | SAS over plain HTTP | 2.2 | 400/403 | |
| 4 | Expired SAS | 2.3 | 403 `AuthenticationFailed` | |
| 5 | SAS longer than the policy | 3.1 | 403, `SasExpiryStatus` = Policy violated | |
| 6 | Account-key request | 4.3 | `KeyBasedAuthenticationNotPermitted` | |
| 7 | Entra request after key disable | 4.3 | success | |
| 8 | Public client after firewall closed | 6.2 | `AuthorizationFailure` | |
| 9 | Non-member mounts the Kerberos share | 5.6 step 5 | System error 5 | |
| 10 | Logs record each of the above | 3.2 KQL | one row per test | |

### 6.2 Close the firewall again (back to the Day 8 state)
**Networking > Public network access = Disabled > Save.** Or:

```bash
az storage account network-rule remove -g $RG_DATA -n $ST --ip-address $CS_IP 2>/dev/null
az storage account update -g $RG_DATA -n $ST --public-network-access Disabled
sleep 60
az storage blob list --auth-mode login --account-name $ST -c case-docs -o table 2>&1 | grep -oE "AuthorizationFailure|not authorized"
az storage account show -g $RG_DATA -n $ST --query "{public:publicNetworkAccess, ipRules:networkAcls.ipRules}" -o jsonc
```

Expected: `AuthorizationFailure` from Cloud Shell, and `public: Disabled` with an empty IP list. If you kept the Blob private endpoint, the private path from `vnet-app` is unchanged.

### 6.3 Delete today's short-lived items
1. Remove the CA exclusion from 5.5 (the app is about to disappear). Save the screenshot first.
2. Turn Entra Kerberos off, then delete the account:
   ```bash
   az storage account update -g $RG_DATA -n $KST --enable-files-aadkerb false
   az storage account delete -g $RG_DATA -n $KST --yes
   az storage account show -g $RG_DATA -n $KST 2>&1 | grep -o "ResourceNotFound" || echo "still there"
   ```
3. **Entra ID > App registrations > All applications**, search `stsc500kerb`. If the `[Storage Account] ...` app is still there, delete it.
4. Optional: delete `GRP-Files-Pilot` if you created it only for this lab.
5. Sign the test users out of Cloud Shell: `rm -rf ~/.az-op ~/.az-dev`.

### 6.4 Keep
The Day 8 account (and its private endpoint and zone, if you kept them), the `case-docs` container, both role assignments, the SAS policy, Shared Key **disabled** and the diagnostic setting. Later days rely on them, and Day 30 removes everything.

### 6.5 End-of-day cost check
**Cost Management > Cost analysis**, group by **Resource**, last 7 days. Storage lines should be cents. Fill in the checkpoint block.

---

## Part 7: Bicep replay

Folder: [`IaC/day-09-11-data-security`](../../IaC/day-09-11-data-security)

```
day09.bicep                    subscription scope, creates rg-sc500-d09-bicep-cc
day09.bicepparam               your values (no secrets)
modules/storage-auth.bicep     GPv2: shared key off, anonymous off, TLS 1.2, SAS policy (1 h, Block), firewall,
                               container case-docs, operator role on the container, developer Reader on the account, blob logs
modules/files-kerberos.bicep   Standard GPv2 + AADKERB, SMB 3.1.1 Kerberos-only + AES-256, share pilot, share-level RBAC
```

It deploys into a **separate resource group** so it never touches the Day 8 account.

### 7.1 Validate (free)
```bash
source ~/d09.env
cd ~/SC-500 && git pull && cd IaC/day-09-11-data-security
WS_ID=$(az monitor log-analytics workspace show -g $RG_SEC -n $LAW --query id -o tsv)
az bicep build --file day09.bicep
az deployment sub what-if -l $LOC -n d09-bicep -f day09.bicep -p day09.bicepparam \
  -p suffix=$SUFFIX operatorObjectId=$OP_ID developerObjectId=$DEV_ID workspaceResourceId=$WS_ID allowedIps="['$CS_IP']"
```

### 7.2 Deploy and re-run the tests
```bash
az deployment sub create -l $LOC -n d09-bicep -f day09.bicep -p day09.bicepparam \
  -p suffix=$SUFFIX operatorObjectId=$OP_ID developerObjectId=$DEV_ID workspaceResourceId=$WS_ID allowedIps="['$CS_IP']"
STB=$(az deployment sub show -n d09-bicep --query properties.outputs.storageAccountName.value -o tsv); echo $STB
```
Re-run 1.4, 2.1 to 2.3, 3.1 and 4.3 with `--account-name $STB`. Role assignments can take up to 5 minutes to apply.

Optional Kerberos replay: add `-p deployKerberosShare=true fileShareGroupObjectId=$(az ad group show -g GRP-Files-Pilot --query id -o tsv)`. Admin consent, the cloud-only group SIDs claim and the CA exclusion stay manual (5.3 and 5.5): ARM can't do them.

### 7.3 Teardown
```bash
az group delete -n rg-sc500-d09-bicep-cc --yes --no-wait
az group wait -n rg-sc500-d09-bicep-cc --deleted 2>/dev/null; az group exists -n rg-sc500-d09-bicep-cc   # false
```
If you deployed the Kerberos replay, delete its `[Storage Account] stsc500kerb...` app registration as in 6.3.

---

## Part 8: Decision record: which delegation method?

Copy [`templates/decision-record.md`](../../templates/decision-record.md) and use this as the core table:

| | Account SAS | Service SAS | Stored access policy | **User delegation SAS** |
|---|---|---|---|---|
| Signed with | account key | account key | (a service SAS that references a policy on the container) | **user delegation key from an Entra identity** |
| Scope | one or more services, service/container/object level | one service, one resource | container/share/queue/table | **Blob / Data Lake only**, container or blob |
| Max lifetime | any (cap with SAS policy) | any (cap with SAS policy) | set in the policy | **7 days** (key lifetime) and the SAS policy |
| Identity in logs | none (key) | none (key) | none (key) | **signer's object ID (`skoid`)** |
| Revoke one early | rotate the key (breaks everything) | rotate the key | **edit/delete the policy** | remove the signer's role, or revoke all delegation keys |
| Works with Shared Key **off** | no | no | no | **yes** |
| Use when | avoid | legacy tools only | you need key-based SAS **and** per-token revocation | **default for Blob** |

**Decision for Pathfinder:** user delegation SAS, scoped to one blob, read-only, HTTPS-only, at most 1 hour (policy enforced), signed by an identity with the narrowest data role. Shared Key is disabled, so account SAS, service SAS and stored access policies are deliberately unavailable. Revisit only if a non-Blob service (Files REST, Queues, Tables) needs delegated access. Those services don't support user delegation SAS, so they would need key-based SAS with stored access policies, on a **separate** account.

---

## Part 9: Production notes

- **Shared Key off everywhere, guarded by policy.** Use *"Storage accounts should prevent shared key access"* in **Audit** mode first, then **Deny** for new accounts. Most failures after the switch come from old SDK connection strings, Azure Files key mounts and third-party backup tools. Run the 7-day `AuthenticationType` query first.
- **SAS policy rollout:** **Log** first, watch `SasExpiryStatus` for 2 to 4 weeks, then **Block**. Azure File Sync needs a cap of at least 3 days.
- **Who can mint SAS:** the `generateUserDelegationKey` action is in every Blob data role (and in **Storage Blob Delegator**). Grant **Delegator** at account scope plus a narrow data role at container scope, so a SAS can never exceed the container.
- **Firewall + private endpoint:** private endpoints for workloads, `publicNetworkAccess=Disabled`, no IP rules in production. If a public exception is unavoidable, use a **resource instance rule** or a trusted service exception, never broad IP ranges. Network Security Perimeter is the newer option for PaaS-to-PaaS boundaries.
- **Monitoring:** alert on `AuthorizationPermissionMismatch` spikes (probing), any `AccountKey` usage (should be zero), and SAS policy violations. Defender for Storage (Day 20) adds anomaly and malware detection on top.
- **Azure Files Kerberos at scale:** deploy the ticket-retrieval setting with Intune, keep users under the **1,010 group SID** limit (sign-in error `140011` means too many groups), use **Groups assigned to the application** for the claim, and review the CA exclusion quarterly. For hybrid shops with AD DS, Entra Kerberos still removes the need for line-of-sight to a DC for the ticket, but NTFS ACL editing needs AD connectivity.
- **Data protection:** blob soft delete, container soft delete and versioning (the replay turns on 7-day soft delete). Use immutability policies only where legal hold or retention rules require them.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| `AuthorizationFailure` from Cloud Shell | Firewall: Cloud Shell's IP changed (new session) | Re-run 0.4 with the new `curl -s https://api.ipify.org` |
| `AuthorizationPermissionMismatch` for the operator | Role not propagated yet (up to 5 min), or assigned on the wrong container | Wait; check the scope in 1.2 |
| `generate-sas --as-user` fails *"not authorized"* | Signer lacks a Blob data role, or the firewall blocks the key request | Use the operator (or give yourself Blob Data Reader on the container) |
| SAS policy setting greyed out | Keys never rotated (`keyCreationTime` null) | Rotate both keys once (3.1) |
| Every SAS returns 403 after 3.1 | No `st=` start time, or the lifetime exceeds 1 hour | Add `--start`, shorten `--expiry` |
| Portal container blade says *"access key"* errors | Portal still defaults to key auth | **Configuration > Default to Microsoft Entra authorization = Enabled** |
| Device-code sign-in blocked | Day 4 CA blocks device code flow | Use an InPrivate portal session as the test user |
| `net use` System error 1327 | MFA CA policy applies to the storage app | 5.5 exclusion |
| `net use` System error 86 / 5 | Missing share RBAC, user not in group, too many groups, or ticket retrieval not enabled | 5.4, 5.6 step 1, `klist purge` and retry |
| `Test-NetConnection` 445 fails | ISP or corporate firewall blocks SMB | Use a different network, or mark 5.6 simulated |

---

## Evidence checklist

Copy [`templates/evidence-log.md`](../../templates/evidence-log.md) to `labs/completed/day-09.md` and attach:

- [ ] Cost checkpoint at start and end
- [ ] State check output from 0.3 (before) and 6.2 (after: public Disabled, no IP rules)
- [ ] IAM screenshots: operator on the **container**, developer Reader on the **account**
- [ ] Operator upload output; developer `AuthorizationPermissionMismatch`
- [ ] Redacted user delegation SAS URL (no `sig=`) with `skoid`, `sp=r`, `spr=https`
- [ ] curl results: 200, 403 (write), 403 (expired), 403 (over-long under policy)
- [ ] SAS policy configuration screenshot
- [ ] `KeyBasedAuthenticationNotPermitted` + successful Entra list after the key disable
- [ ] KQL output from 3.2
- [ ] Kerberos lane: identity-based access = Microsoft Entra Kerberos, admin consent granted, group claim, share IAM, CA exclusion record, `klist` output (or a **simulated** label)
- [ ] Deletion proof for `stsc500kerb<SUFFIX>` and its app registration
- [ ] Decision record (Part 8)
- [ ] Failure test matrix filled in

Redact tenant/subscription IDs, object IDs, SAS signatures and IP addresses.

---

## Sources

- [Authorize access to data in Azure Storage](https://learn.microsoft.com/azure/storage/common/authorize-data-access) · [Assign Azure roles for blob data](https://learn.microsoft.com/azure/storage/blobs/assign-azure-role-data-access)
- [Prevent Shared Key authorization](https://learn.microsoft.com/azure/storage/common/shared-key-authorization-prevent)
- [SAS overview](https://learn.microsoft.com/azure/storage/common/storage-sas-overview) · [Create a user delegation SAS (CLI)](https://learn.microsoft.com/azure/storage/blobs/storage-blob-user-delegation-sas-create-cli) · [SAS expiration policy](https://learn.microsoft.com/azure/storage/common/sas-expiration-policy)
- [Prevent anonymous read access to blobs](https://learn.microsoft.com/azure/storage/blobs/anonymous-read-access-prevent)
- [Storage firewall and network rules](https://learn.microsoft.com/azure/storage/common/storage-network-security)
- [StorageBlobLogs table reference](https://learn.microsoft.com/azure/azure-monitor/reference/tables/storagebloblogs)
- [Enable Microsoft Entra Kerberos for Azure Files (hybrid and cloud-only identities)](https://learn.microsoft.com/azure/storage/files/storage-files-identity-auth-hybrid-identities-enable) · [Assign share-level permissions](https://learn.microsoft.com/azure/storage/files/storage-files-identity-assign-share-level-permissions)
- [Azure Files Entra-only identities GA (May 2026)](https://azure.microsoft.com/blog/azure-files-entra-only-identities-advancing-cloud-native-identity-and-security/)
- [Configure optional group claims for Kerberos tickets](https://learn.microsoft.com/entra/identity/authentication/configure-optional-group-claims-kerberos) · [Microsoft Entra Kerberos overview](https://learn.microsoft.com/entra/identity/authentication/kerberos)
