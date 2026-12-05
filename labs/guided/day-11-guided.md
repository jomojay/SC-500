# Day 11 Guided Lab: Azure SQL security, auditing, and encryption

> Companion to [`labs/day-11-sql-security.md`](../day-11-sql-security.md). Every objective in that lab is covered here as click-by-click portal steps, verification commands, a Bicep replay and a teardown.
> Checked against Microsoft Learn on **2026-12-05**. Portal labels drift over time. If a label differs, search the blade for the setting name used here.

> **You already finished Day 11.** Use this guide as a reference or to redo the lab. It works on your **existing** Day 11 logical server and free database in `rg-sc500-data-cc` and never asks you to delete them. Every part starts with a check, so a setting that is already in place is just confirmed. The only things created and removed today are a small probe VM and temporary firewall rules.

| | |
|---|---|
| **Time** | About 2 hours (plus 30 min for the optional SSMS Always Encrypted lane) |
| **Region** | Canada Central (`canadacentral`) |
| **Estimated cost** | **About US$0.05.** The probe VM runs under 2 hours. The free database draws on its 100,000 vCore-second monthly allowance (a 2-hour session uses roughly 15,000 to 30,000). |
| **Biggest risk** | Leaving a tool connected (Query editor tab, SSMS) so the database never auto-pauses and burns the free allowance. Second risk: leaving the SQL firewall open after testing. Part 10 handles both. |

---

## Contents

0. [Prep and state check (15 min)](#part-0-prep-and-state-check-15-min)
1. [Server and free database baseline (5 min)](#part-1-server-and-free-database-baseline-5-min)
2. [Entra admin, Entra-only authentication and auditing (15 min)](#part-2-entra-admin-entra-only-authentication-and-auditing-15-min)
3. [Probe VM: the workload identity inside the VNet (10 min)](#part-3-probe-vm-the-workload-identity-inside-the-vnet-10-min)
4. [Synthetic data, contained users, least privilege (15 min)](#part-4-synthetic-data-contained-users-least-privilege-15-min)
5. [TLS and TDE (10 min)](#part-5-tls-and-tde-10-min)
6. [Private endpoint and private DNS (15 min)](#part-6-private-endpoint-and-private-dns-15-min)
7. [Audit evidence in Log Analytics (10 min)](#part-7-audit-evidence-in-log-analytics-10-min)
8. [Always Encrypted with a Key Vault column master key (30 min, SSMS)](#part-8-always-encrypted-with-a-key-vault-column-master-key-30-min-ssms)
9. [Customer-managed TDE and Defender for SQL (design)](#part-9-customer-managed-tde-and-defender-for-sql-design)
10. [Failure test matrix and teardown](#part-10-failure-test-matrix-and-teardown)
11. [Bicep replay](#part-11-bicep-replay)
12. [Production notes](#part-12-production-notes), [troubleshooting](#troubleshooting), [evidence checklist](#evidence-checklist), [sources](#sources)

---

## Objective map

| Lab objective (from `day-11-sql-security.md`) | Where it is done | Evidence |
|---|---|---|
| Logical server + free serverless database | Part 1 | `useFreeLimit: true`, auto-pause behavior |
| Entra admin, then Entra-only authentication | 2.1, 2.2 | `azureADOnlyAuthentication: true` |
| Contained users for a group and a managed identity, minimum permissions | Part 4 | `sys.database_permissions` result |
| Ten synthetic rows | Part 4 | Row count = 10 |
| TLS requirement and TDE status; what TDE does and does not protect | Part 5 | `encrypt_option = TRUE`, `encryption_state = 3`, explanation |
| Auditing to Log Analytics; successful and failed queries found | 2.3, Part 7 | KQL output with succeeded = true and false |
| Private endpoint + `privatelink.database.windows.net`; private resolution; deny public access | Part 6, 10.2 | 10.x answer + client IP from the VM, "Deny Public Network Access" error |
| Always Encrypted with a Key Vault CMK; ciphertext vs plaintext | Part 8 | Two screenshots |
| Customer-managed TDE review | 9.1 | Design table |
| Defender for SQL review (enable on Day 20) | 9.2 | Note |
| Failure tests | 10.1 | Matrix |
| Close tools so serverless auto-pauses; no accidental paid resources | 10.3 | "Paused" status, resource list |

---

## Budget and cost estimate

| Item | Price used | Lab usage | Estimate |
|---|---|---|---:|
| Azure SQL Database **free offer** (GP serverless) | 100,000 vCore-seconds + 32 GB data + 32 GB backup per DB per month, free. Set to **auto-pause** when exhausted, so it can't bill. | about 15–30k vCore-s | US$0 |
| Probe VM `Standard_B2ats_v2` Linux + Standard HDD | about US$0.01/hr | under 2 hours | US$0.02 |
| SQL private endpoint (from Day 11, already running) | about US$0.01/hr | already in your baseline | US$0 extra |
| Auditing to Log Analytics | 5 GB/month free, daily cap 0.2 GB | a few MB | US$0 |
| Key Vault operations for the CMK (Part 8) | US$0.03 per 10,000 | a few dozen | < US$0.01 |
| **Total** | | | **about US$0.05** |

The free allowance resets on the 1st of each month. Check what's left on **Database > Overview > Free monthly vCore amount** before you start.

---

## Architecture you will verify

```mermaid
flowchart LR
    ADMIN["You (Entra admin)<br/>portal Query editor / SSMS"] -->|"TLS 1.2+, Entra token<br/>temporary firewall rule"| DB
    subgraph VNET["vnet-app 10.21.0.0/16"]
      VM["vm-sc500-probe (snet-app)<br/>system identity = contained user"]
      PE["pe-&lt;server&gt;-sql<br/>snet-private-endpoints"]
    end
    VM -->|"DNS: database.windows.net -> privatelink -> 10.21.3.x"| ZONE["privatelink.database.windows.net<br/>(rg-sc500-core-cc)"]
    VM -->|"ActiveDirectoryManagedIdentity :1433"| PE
    PE --> DB["sql-sc500-&lt;SUFFIX&gt; (Entra-only, public access denied)<br/>sqldb-pathfinder (free, serverless)<br/>TDE on, ClientRef = Always Encrypted"]
    DB -. "CMK (column master key)" .-> KV["Day 10 Key Vault"]
    DB -->|"SQLSecurityAuditEvents"| LAW["law-sc500-sec-cc"]
```

---

## Part 0: Prep and state check (15 min)

### 0.1 Cost checkpoint
**Cost Management > Cost analysis > Daily costs.** Fill in the checkpoint block of your evidence log.

### 0.2 Cloud Shell variables
```bash
cat > ~/d11.env <<'EOF'
export LOC=canadacentral
export RG_DATA=rg-sc500-data-cc
export RG_CORE=rg-sc500-core-cc
export RG_SEC=rg-sc500-sec-cc
export SUFFIX=CHANGE_ME
export SQL=CHANGE_ME              # your Day 11 logical server name (no .database.windows.net)
export DB=CHANGE_ME               # your Day 11 database name
export KV=CHANGE_ME               # your Day 10 vault (Part 8)
export LAW=law-sc500-sec-cc
export VM=vm-sc500-probe
EOF
az sql server list -g rg-sc500-data-cc --query "[].name" -o tsv                       # find SQL
az sql db list -g rg-sc500-data-cc -s <server> --query "[?name!='master'].name" -o tsv   # find DB
nano ~/d11.env; source ~/d11.env
echo "export SQL_ID=$(az sql server show -g $RG_DATA -n $SQL --query id -o tsv)" >> ~/d11.env; source ~/d11.env
```

### 0.3 State check
```bash
az sql server show -g $RG_DATA -n $SQL --query "{admin:administrators.login, adminType:administrators.principalType, entraOnly:administrators.azureAdOnlyAuthentication, \
tls:minimalTlsVersion, public:publicNetworkAccess, sqlLogin:administratorLogin}" -o jsonc
az sql db show -g $RG_DATA -s $SQL -n $DB --query "{sku:currentServiceObjectiveName, free:useFreeLimit, whenExhausted:freeLimitExhaustionBehavior, status:status}" -o jsonc
az sql server audit-policy show -g $RG_DATA -n $SQL --query "{state:state, azureMonitor:isAzureMonitorTargetEnabled}" -o jsonc
az sql db tde show -g $RG_DATA -s $SQL --database $DB --query state -o tsv
az network private-endpoint-connection list --id $SQL_ID --query "[].{pe:properties.privateEndpoint.id, state:properties.privateLinkServiceConnectionState.status}" -o table
az sql server firewall-rule list -g $RG_DATA -s $SQL -o table
```

Expected after Day 11: an Entra admin set, `entraOnly: true`, `tls: 1.2`, `public: Disabled`, `free: true` with `AutoPause`, auditing Enabled to Azure Monitor, TDE `Enabled`, one **Approved** private endpoint, and no firewall rules.

### 0.4 Temporary firewall opening for your browser and Cloud Shell
The portal **Query editor** runs from your browser's IP, so it needs a firewall rule while public access is allowed.

**SQL server > Security > Networking > Public access**

| Setting | Value |
|---|---|
| Public network access | **Selected networks** |
| Firewall rules | **+ Add your client IPv4 address** (your browser), plus a rule `lab-cloudshell` for the Cloud Shell IP |
| Exceptions: Allow Azure services and resources to access this server | **unticked** (it would let any Azure customer's resource reach the gateway) |

**Save.** CLI equivalent for Cloud Shell's IP:
```bash
CS_IP=$(curl -s https://api.ipify.org); echo "export CS_IP=$CS_IP" >> ~/d11.env
az sql server update -g $RG_DATA -n $SQL --enable-public-network true -o none
az sql server firewall-rule create -g $RG_DATA -s $SQL -n lab-cloudshell --start-ip-address $CS_IP --end-ip-address $CS_IP -o none
```

---

## Part 1: Server and free database baseline (5 min)

Confirm on **Database > Overview**: **Pricing tier** = General Purpose serverless with the **Free offer applied**, **Free monthly vCore amount** remaining, and **Behavior when free limit reached** = **Auto-pause the database until next month**.

If you are redoing Day 11 from scratch, create it from the free offer: go to `aka.ms/azuresqlhub` > **Create a database** > **Start free**. RG `rg-sc500-data-cc`, database `sqldb-pathfinder`, new server `sql-sc500-<SUFFIX>` in Canada Central, **Authentication method: Use Microsoft Entra-only authentication** with yourself as admin. Keep **Auto-pause** as the exhaustion behavior. The cost card must read **Estimated Cost/Month 0**. Then continue with Part 2 to confirm.

Two facts worth knowing: the free database pauses after **15 minutes** of inactivity (fixed), and an open connection keeps it awake. You can't convert an existing paid database to the free offer.

---

## Part 2: Entra admin, Entra-only authentication and auditing (15 min)

### 2.1 Microsoft Entra admin
**SQL server > Settings > Microsoft Entra ID**

| Setting | Value |
|---|---|
| Microsoft Entra admin | Your admin account, or better a **group** (for example `GRP-Cloud-SecOps` if you are in it). A group admin survives people leaving. |
| **Support only Microsoft Entra authentication for this server** | **ticked** |

**Save.** Before ticking Entra-only on a server that still has SQL logins in use, confirm that you can connect with Entra (2.2). That's the order the brief asks for.

```bash
az sql server ad-admin list -g $RG_DATA -s $SQL --query "[].{login:login, type:principalType}" -o table
az sql server ad-only-auth get -g $RG_DATA -n $SQL --query azureAdOnlyAuthentication   # true
# enable from the CLI if needed:  az sql server ad-only-auth enable -g $RG_DATA -n $SQL
```

### 2.2 Prove the two authentication paths
**Database > Query editor (preview)**

1. Select **Continue as <you>** under **Microsoft Entra authentication**. Run `SELECT SUSER_SNAME() AS me, DB_NAME() AS db;`. It returns your UPN.
2. Sign out of the editor, pick **SQL server authentication**, and enter the server's SQL admin login (from 0.3 `sqlLogin`, or anything if it is null) with any password. Expected: *Login failed ... Reason: Azure Active Directory only authentication is enabled* (error **18456**). The probe repeats this test from inside the VNet in Part 6.

Entra-only means that even the SQL admin login created with the server can no longer sign in. There is no password left to steal or spray.

### 2.3 Server auditing to Log Analytics (before generating test traffic)
**SQL server > Security > Auditing**

| Setting | Value |
|---|---|
| Enable Azure SQL Auditing | **On** |
| Audit log destination | **Log Analytics** > `law-sc500-sec-cc` (create it first as in [Day 13 step 0.3](day-13-guided.md#03-security-log-analytics-workspace-reused-on-day-28) if it doesn't exist) |
| Enable Auditing of Microsoft support operations | On (free, useful evidence) |
| Storage / Event Hub | Off (no duplicate destinations) |

**Save.** Server-level auditing covers every database on the server, so leave database-level auditing **off** to avoid duplicates. The default action groups are `SUCCESSFUL_DATABASE_AUTHENTICATION_GROUP`, `FAILED_DATABASE_AUTHENTICATION_GROUP` and `BATCH_COMPLETED_GROUP`: every login and every batch with its result.

```bash
az sql server audit-policy show -g $RG_DATA -n $SQL --query "{state:state, azureMonitor:isAzureMonitorTargetEnabled, groups:auditActionsAndGroups}" -o jsonc
```

---

## Part 3: Probe VM: the workload identity inside the VNet (10 min)

The probe plays the Pathfinder app. It sits in `snet-app`, uses its **system-assigned managed identity** as a contained database user, and reaches SQL through the private endpoint. For SQL it also downloads **go-sqlcmd** from GitHub, so it needs outbound internet.

### 3.1 Check outbound access on `snet-app`
```bash
az network vnet subnet show -g $RG_CORE --vnet-name vnet-app -n snet-app --query "{defaultOutbound:defaultOutboundAccess, nsg:networkSecurityGroup.id, nat:natGateway.id}" -o jsonc
```
- `defaultOutbound: false` (a private subnet) and no NAT gateway means no internet. For this session only, run `az network vnet subnet update -g $RG_CORE --vnet-name vnet-app -n snet-app --default-outbound-access true` and switch it back in 10.3.
- If Day 7 added an outbound **deny Internet** rule to `nsg-app`, the download fails. Check **nsg-app > Outbound security rules**.

### 3.2 Create the probe
Use exactly the portal table in [Day 10 step 6.1](day-10-guided.md#61-create-the-probe-vm) (RG `rg-sc500-data-cc`, `vm-sc500-probe`, Ubuntu 24.04, `Standard_B2ats_v2`, `vnet-app/snet-app`, no public IP, **system-assigned identity on**). Or the CLI:

```bash
SNET_ID=$(az network vnet subnet show -g $RG_CORE --vnet-name vnet-app -n snet-app --query id -o tsv)
az vm create -g $RG_DATA -n $VM --image Ubuntu2404 --size Standard_B2ats_v2 --subnet $SNET_ID \
  --public-ip-address "" --nsg "" --assign-identity '[system]' --security-type TrustedLaunch \
  --enable-secure-boot true --enable-vtpm true --storage-sku Standard_LRS \
  --os-disk-delete-option Delete --nic-delete-option Delete \
  --admin-username probeadmin --admin-password "$(openssl rand -base64 18)Aa1!" -o table
az vm auto-shutdown -g $RG_DATA -n $VM --time 2300 -o none
```

The identity's display name is the VM name, `vm-sc500-probe`. That's the name you use in `CREATE USER`.

---

## Part 4: Synthetic data, contained users, least privilege (15 min)

**Database > Query editor (preview)**, signed in as the Entra admin. Open [`sql/day11-setup.sql`](../../IaC/day-09-11-data-security/sql/day11-setup.sql), paste **sections 1 and 2**, and **Run**. The script is safe to re-run.

What it does, and why:

| Statement | Purpose |
|---|---|
| `CREATE TABLE dbo.CaseRecords` + 10 rows `NCES-SYN-0001..0010` | Synthetic case data; `ClientRef` is the sensitive identifier for Part 8 |
| `CREATE TABLE dbo.CaseNotesInternal` | A table nobody is granted, for the denial test |
| `DROP USER IF EXISTS` + `CREATE USER [vm-sc500-probe] FROM EXTERNAL PROVIDER` | **Contained** user for the managed identity. No server login, no password. Recreated each run because a new VM gets a new identity. |
| `CREATE USER [GRP-Pathfinder-Developers] FROM EXTERNAL PROVIDER` | Contained user for a Day 2 **group**: membership is managed in Entra |
| `CREATE ROLE app_case_reader` + `GRANT SELECT ON dbo.CaseRecords` | The app reads one table, nothing else. No `db_datareader`, no `db_owner`. |
| `GRANT VIEW DEFINITION ON SCHEMA::dbo TO [GRP-Pathfinder-Developers]` | Developers can see the schema to write code, but **no rows** |

Then run **section 3a** and save the result. Expected: `app_case_reader | SELECT | GRANT | OBJECT_OR_COLUMN | CaseRecords` and `GRP-Pathfinder-Developers | VIEW DEFINITION | GRANT | SCHEMA | dbo`. Run `SELECT COUNT(*) FROM dbo.CaseRecords;` and expect **10**.

If `CREATE USER ... FROM EXTERNAL PROVIDER` fails with *"Principal could not be resolved"*, you are not connected as an Entra principal (check `SELECT SUSER_SNAME()`), or the name doesn't match the Entra display name exactly.

---

## Part 5: TLS and TDE (10 min)

### 5.1 TLS
**SQL server > Security > Networking > Connectivity > Encryption in transit: Minimum TLS version = 1.2** (choose **1.3** if all your clients support it). **Save.**

Run **section 3b** of the script. Expected: `encrypt_option = TRUE` for your session. Azure SQL Database **always** encrypts connections. The minimum TLS setting rejects older protocol versions at the gateway, so a TLS 1.0/1.1 client gets an error instead of a downgraded session.

### 5.2 TDE
**Database > Security > Data Encryption > Transparent data encryption:** **Data encryption = On**, key = **Service-managed key**.

Run **section 3c**. Expected: `encryption_state = 3` (ENCRYPTED), `key_algorithm = AES`, `key_length = 256`.

**Write this explanation in your evidence log (exam point):** TDE encrypts the **database files, transaction log and backups at rest**. It protects against someone getting the storage media, a copied `.bak`, or a backup in the wrong place. It does **nothing** against an authorized query: anyone who can `SELECT` gets plaintext, including a DBA or an attacker who stole a valid token. Protecting values from operators requires **Always Encrypted** (Part 8), where the key never reaches the server. Restricting who sees which rows or columns uses **RLS**, **dynamic data masking** or column permissions.

---

## Part 6: Private endpoint and private DNS (15 min)

### 6.1 Confirm the chain
```bash
PE_ID=$(az network private-endpoint-connection list --id $SQL_ID --query "[0].properties.privateEndpoint.id" -o tsv); echo $PE_ID
az network private-endpoint show --ids $PE_ID --query "{subnet:subnet.id, dns:customDnsConfigs}" -o jsonc
az network private-dns record-set a list -g $RG_CORE -z privatelink.database.windows.net --query "[].{name:name, ip:aRecords[0].ipv4Address}" -o table
az network private-dns link vnet list -g $RG_CORE -z privatelink.database.windows.net --query "[].{link:name, state:virtualNetworkLinkState}" -o table
```

**If it is missing** (a redo from scratch): **SQL server > Security > Networking > Private access > + Create a private endpoint**: name `pe-<server>-sql`, sub-resource **sqlServer**, `vnet-app` / `snet-private-endpoints`, **Integrate with private DNS zone: Yes**, zone `privatelink.database.windows.net` in **`rg-sc500-core-cc`**. Then add a `link-vnet-hub` link on the zone.

### 6.2 Test from inside the VNet with the managed identity
```bash
cd ~ && (git clone -q https://github.com/jomojay/SC-500.git 2>/dev/null || git -C SC-500 pull -q)
P=~/SC-500/IaC/day-09-11-data-security/scripts
SQLLOGIN=$(az sql server show -g $RG_DATA -n $SQL --query administratorLogin -o tsv); SQLLOGIN=${SQLLOGIN:-sqladminuser}
az vm run-command invoke -g $RG_DATA -n $VM --command-id RunShellScript --scripts @$P/probe-sql.sh \
  --parameters $SQL $DB $SQLLOGIN --query "value[0].message" -o tsv
```

Expected output (steps 1 to 4; step 5 is for Part 8):

| Probe step | Expected | Proves |
|---|---|---|
| 1. DNS | `<server>.privatelink.database.windows.net` → **10.21.3.x** | Normal hostname resolves privately inside the VNet |
| 2. MI query | `whoami=vm-sc500-probe  rows=10` and `client_ip=10.21.1.x  transport=TCP` | Entra workload identity, no secret; traffic arrived over the private path |
| 3. Unauthorized table | `Msg 229 ... The SELECT permission was denied on the object 'CaseNotesInternal'` | Least privilege |
| 4. SQL auth | `Login failed ... only Microsoft Entra authentication is allowed` (18456) | Entra-only enforced |

From Cloud Shell, the same name resolves to a **public** gateway address: `nslookup $SQL.database.windows.net | tail -3`. After 10.2 denies public access, that public path is refused.

---

## Part 7: Audit evidence in Log Analytics (10 min)

Generate one more failure as yourself in Query editor: `SELECT * FROM dbo.TableThatDoesNotExist;` (Msg 208). Wait 5 to 10 minutes, then **law-sc500-sec-cc > Logs**:

```kusto
// Successful and failed activity in the last 2 hours
AzureDiagnostics
| where TimeGenerated > ago(2h) and Category == "SQLSecurityAuditEvents"
| project TimeGenerated, action_name_s, succeeded_s, server_principal_name_s, database_principal_name_s,
          client_ip_s, application_name_s, statement_s = substring(statement_s, 0, 120), additional_information_s
| order by TimeGenerated desc
```

```kusto
// Failures only: logins refused (Entra-only), permission denied, bad objects
AzureDiagnostics
| where Category == "SQLSecurityAuditEvents" and succeeded_s == "false"
| summarize Count = count(), Example = any(substring(statement_s, 0, 80)) by action_name_s, server_principal_name_s, client_ip_s
```

Find these rows:

| Event | Expected |
|---|---|
| Your Query editor login | `DATABASE AUTHENTICATION SUCCEEDED`, your UPN, your browser IP |
| Probe MI query (6.2 step 2) | `BATCH COMPLETED`, `succeeded_s = true`, client IP **10.21.1.x** |
| Probe denied SELECT (step 3) | `BATCH COMPLETED`, `succeeded_s = false`, statement on `CaseNotesInternal` |
| SQL auth attempt (step 4) | `DATABASE AUTHENTICATION FAILED`, the SQL login name |
| Missing table | `BATCH COMPLETED`, `succeeded_s = false` |

If your workspace receives the resource-specific table, use `SQLSecurityAuditEvents` with the same column names minus the `_s` suffix.

---

## Part 8: Always Encrypted with a Key Vault column master key (30 min, SSMS)

**Needs:** Windows with **SSMS 21 or later**, network reach to SQL (your laptop IP in the SQL firewall, 0.4) and to the Day 10 vault. The vault is private-only, so add your laptop IP to its firewall for this part only (**Key vault > Networking > Allow public access from specific virtual networks and IP addresses > Add your client IP address > Apply**). You need **Key Vault Crypto Officer** (or Administrator) on the vault to create the key; clients that decrypt need `get`, `unwrapKey`, `wrapKey`, `sign` and `verify` on that key (**Key Vault Crypto User**).

No Windows? Do 8.4 as a design table, mark this part **simulated**, and keep the probe's step 5 output, which shows ciphertext only if encryption exists.

### 8.1 Connect
SSMS **Connect > Database Engine**: Server `<server>.database.windows.net`, Authentication **Microsoft Entra MFA**, user = your UPN. **Options > Connection Properties > Connect to database** = your DB, **Encryption = Mandatory**. **Connect.**

### 8.2 Encrypt `ClientRef`
**Object Explorer > Databases > (your DB) > Tables > dbo.CaseRecords > right-click > Encrypt Columns...**

| Page | Setting | Value |
|---|---|---|
| Column Selection | `ClientRef` | **Encryption Type: Deterministic**, Encryption Key: **CEK_Auto1 (New)** |
| Master Key Configuration | Select the key store provider | **Azure Key Vault**, **Sign in**, pick the Day 10 vault. The wizard creates a key such as `CMKAuto1` there. |
| Run Settings | | **Proceed to finish now** |

**Finish.** Deterministic encryption lets the app search `WHERE ClientRef = @ref`. Randomized is stronger, but allows no comparisons. The wizard also changes the column collation to a `BIN2` collation, as deterministic encryption requires.

Verify metadata (works without keys):
```sql
SELECT name, key_store_provider_name, key_path FROM sys.column_master_keys;
SELECT name FROM sys.column_encryption_keys;
SELECT c.name, c.encryption_type_desc, c.encryption_algorithm_name FROM sys.columns c WHERE c.encryption_type IS NOT NULL;
```

### 8.3 Ciphertext vs plaintext
1. **Without** column encryption (your current connection): `SELECT TOP 3 CaseId, ClientRef FROM dbo.CaseRecords;` returns `0x01A3...` binary. You are the **Entra admin**, and you still can't read it. That's the point: database operators manage the data without seeing it.
2. **Probe (no CMK access, no AE driver setting):** re-run the 6.2 command. Step 5 prints the same ciphertext.
3. **Authorized AE client:** **Connect** again, **Options > Always Encrypted tab > Enable Always Encrypted (column encryption)**, no enclave. Run the same `SELECT`. It shows `NCES-SYN-0001`... in plaintext. The driver in SSMS fetched the CMK from Key Vault with **your** identity and decrypted on the client. The server never saw the key.
4. Parameterized search: **Query > Query Options > Execution > Advanced > Enable Parameterization for Always Encrypted**, then:
   ```sql
   DECLARE @r varchar(20) = 'NCES-SYN-0004';
   SELECT CaseId, Program FROM dbo.CaseRecords WHERE ClientRef = @r;
   ```

Screenshot steps 1 and 3 side by side. Afterwards, **remove your laptop IP from the vault firewall** and set it back to **Disable public access** (Day 10 9.3).

### 8.4 Who can decrypt (design to record)

| Principal | DB permission | Key Vault on CMK | Sees `ClientRef` |
|---|---|---|---|
| Entra admin / DBA, no key access | db_owner | none | ciphertext |
| Probe MI (`app_case_reader`) | SELECT on table | none | ciphertext |
| Pathfinder app identity (production) | SELECT + `VIEW ANY COLUMN MASTER KEY DEFINITION`, `VIEW ANY COLUMN ENCRYPTION KEY DEFINITION` | **Key Vault Crypto User** on the CMK key only | plaintext |
| Security officer who rotates keys | ALTER ANY COLUMN MASTER KEY / ENCRYPTION KEY | Crypto Officer | plaintext only via an AE client |

---

## Part 9: Customer-managed TDE and Defender for SQL (design)

### 9.1 Customer-managed TDE: design, not deployed today
Implementing it today would add a hard dependency: if the server loses access to the key, the database becomes **inaccessible** within minutes. That risk isn't justified for a synthetic POC, so record this design:

| Element | Choice |
|---|---|
| Key | RSA 3072 in the Day 10 vault (or a dedicated vault per data tier in production), `wrapKey`/`unwrapKey` only, rotation policy with auto-rotate |
| Server identity | **User-assigned** managed identity, set as the server's primary identity (survives server re-creation and supports pre-granting) |
| Permission | **Key Vault Crypto Service Encryption User** on the **key** for that identity |
| Vault requirements | soft delete + **purge protection** (mandatory for TDE protectors); public access disabled with the **trusted Microsoft services** exception on, because the logical server reaches the vault through the trusted-service path, not your private endpoint |
| Portal path | **SQL server > Security > Transparent data encryption > Customer-managed key > Select a key** (+ tick **Auto-rotate key**) |
| Rotation | Auto-rotate key versions with the server's "auto-rotation" option. Rotation is online: only the DEK is re-wrapped, no data re-encryption. |
| Failure mode | Key deleted or access revoked: DB inaccessible. Restore access within the grace window; keep backups of the key (purge protection prevents permanent deletion). |
| Monitoring | Alert on Key Vault `KeyUnwrap` 403s from the server identity and on `Microsoft.Sql/servers/encryptionProtector` changes |
| Rollback | Switch back to **Service-managed key** (online) before deleting or rotating vaults |

### 9.2 Defender for SQL: review now, enable on Day 20
**SQL server > Security > Microsoft Defender for Cloud.** It shows **Not enabled** unless a trial is running. Note what you get once it's on (Day 20): **vulnerability assessment** (express configuration, no storage account needed) and **Advanced Threat Protection** alerts (SQL injection, anomalous logins, brute force, data exfiltration patterns). Pricing is about US$15 per server per month after the trial, and [Day 20](day-20-guided.md) handles enabling and disabling it.

---

## Part 10: Failure test matrix and teardown

### 10.1 Failure test matrix

| # | Test | Where | Expected | Actual |
|---|---|---|---|---|
| 1 | SQL password login after Entra-only | 2.2 and probe step 4 | 18456, Entra-only reason | |
| 2 | MI reads an ungranted table | probe step 3 | Msg 229 | |
| 3 | Developers group has no row access | `sys.database_permissions` (3a): only VIEW DEFINITION | no SELECT granted | |
| 4 | Client without CMK access reads the encrypted column | 8.3 steps 1 and 2 | ciphertext | |
| 5 | Public connection after private-only | 10.2 | "Deny Public Network Access is set to Yes" (47073) | |
| 6 | Audit shows success and failure | Part 7 | rows with `succeeded_s` true and false | |
| 7 | Private resolution from the VNet | probe step 1 | 10.21.3.x | |

### 10.2 Close public access and prove it
```bash
az sql server firewall-rule list -g $RG_DATA -s $SQL --query "[].name" -o tsv | xargs -r -n1 az sql server firewall-rule delete -g $RG_DATA -s $SQL -n
az sql server update -g $RG_DATA -n $SQL --enable-public-network false -o none
az sql server show -g $RG_DATA -n $SQL --query publicNetworkAccess -o tsv     # Disabled
```
Portal: **Networking > Public access > Disable > Save**. Then open **Query editor** again and select **Continue as <you>**. Expected: *"Reason: An instance-specific error occurred while establishing a connection to SQL Server. Connection was denied since Deny Public Network Access is set to Yes"*. Screenshot it. Re-run the probe (6.2): steps 1 to 4 still behave the same, because the private path is unaffected.

### 10.3 Remove today's items
```bash
az vm delete -g $RG_DATA -n $VM --yes
az resource list -g $RG_DATA --query "[?contains(name,'vm-sc500-probe')].name" -o tsv     # empty
# Revert outbound access only if you changed it in 3.1:
# az network vnet subnet update -g $RG_CORE --vnet-name vnet-app -n snet-app --default-outbound-access false
```
- The contained user `[vm-sc500-probe]` is now orphaned: its identity is gone, so nothing can sign in as it. The setup script drops and recreates it on every run, because a new VM with the same name gets a new identity. Drop it next time you connect (`DROP USER IF EXISTS [vm-sc500-probe];`) if you want a tidy permission list.
- Disconnect **SSMS** (File > Disconnect Object Explorer) and close the **Query editor** tab, so the database can auto-pause. Check 20 minutes later: `az sql db show -g $RG_DATA -s $SQL -n $DB --query status -o tsv` should read **Paused**.
- Vault firewall: back to **Disable public access** if you opened it in Part 8.
- Accidental resources: `az resource list -g $RG_DATA -o table`. Delete any extra database (`az sql db list -s $SQL -g $RG_DATA`), duplicate private endpoint or second audit destination you didn't intend.

**Keep:** the server, the free database (auto-pause), Entra-only auth, auditing, TDE, the private endpoint and DNS zone, `CaseRecords` with its encrypted column, and the `GRP-Pathfinder-Developers` user. Day 20 and Day 30 use them.

**End-of-day cost check:** Cost Management grouped by resource. SQL should show US$0 (free offer), and the free vCore amount should have dropped by roughly the session length.

---

## Part 11: Bicep replay

Folder: [`IaC/day-09-11-data-security`](../../IaC/day-09-11-data-security)

```
day11.bicep                     subscription scope, creates rg-sc500-d11-bicep-cc
day11.bicepparam                your values (no secrets: the server is created Entra-only, so no SQL password exists)
modules/sql.bicep               server (Entra-only admin, TLS 1.2, public access per switch), firewall rules for your IPs,
                                free-offer GP serverless DB (AutoPause on exhaustion), TDE asserted,
                                server auditing to Azure Monitor + diagnostic setting on master (SQLSecurityAuditEvents)
modules/private-endpoint.bicep  PE + its own privatelink.database.windows.net zone + link   [deployPrivateEndpoint]
modules/probe-vm.bicep          B2ats_v2 probe with a system identity                       [deployProbeVm]
sql/day11-setup.sql             table, rows, contained users, grants, evidence queries (T-SQL, run after deploy)
scripts/probe-sql.sh            the same Run Command probe used in 6.2
```

Contained users, grants and Always Encrypted live in T-SQL and the client driver, not ARM, so they stay as scripts.

### 11.1 Validate (free)
```bash
source ~/d11.env; cd ~/SC-500/IaC/day-09-11-data-security
WS_ID=$(az monitor log-analytics workspace show -g $RG_SEC -n $LAW --query id -o tsv)
ME=$(az ad signed-in-user show --query "{n:userPrincipalName,id:id}" -o tsv)
az bicep build --file day11.bicep
az deployment sub what-if -l $LOC -n d11-bicep -f day11.bicep -p day11.bicepparam -p suffix=$SUFFIX workspaceResourceId=$WS_ID \
  entraAdminLogin=$(echo $ME | cut -d' ' -f1) entraAdminObjectId=$(echo $ME | cut -d' ' -f2) entraAdminType=User allowedIps="['$CS_IP']"
```
The free offer allows **10 free databases per subscription**, so the replay database is free too. It uses the same region as your first free database.

### 11.2 Deploy, load data, probe (about US$0.02/hr while it exists)
```bash
az deployment sub create -l $LOC -n d11-bicep -f day11.bicep -p day11.bicepparam -p suffix=$SUFFIX workspaceResourceId=$WS_ID \
  entraAdminLogin=$(echo $ME | cut -d' ' -f1) entraAdminObjectId=$(echo $ME | cut -d' ' -f2) entraAdminType=User \
  allowedIps="['$CS_IP']" deployPrivateEndpoint=true deployProbeVm=true
```
1. Add **your browser IP** to the replay server's firewall, then open its **Query editor**. Run `day11-setup.sql` sections 1 to 3 after replacing `vm-sc500-probe` with **`vm-sc500-probe-d11`** (three places).
2. Probe:
   ```bash
   az vm run-command invoke -g rg-sc500-d11-bicep-cc -n vm-sc500-probe-d11 --command-id RunShellScript \
     --scripts @scripts/probe-sql.sh --parameters sql-sc500-d11-$SUFFIX sqldb-pathfinder --query "value[0].message" -o tsv
   ```
   Expected: a `10.31.1.x` DNS answer, rows = 10, Msg 229, and the Entra-only login refusal.

### 11.3 Teardown
```bash
az group delete -n rg-sc500-d11-bicep-cc --yes --no-wait
az group wait -n rg-sc500-d11-bicep-cc --deleted 2>/dev/null; az group exists -n rg-sc500-d11-bicep-cc   # false
```

---

## Part 12: Production notes

- **Identity:** Entra-only on every server, enforced by the Azure Policy *"Azure SQL Database should have Microsoft Entra-only authentication enabled"* (Deny at creation). Use a **group** as the Entra admin, with membership in PIM. Apps connect with managed identities as contained users, never SQL logins.
- **Least privilege in the database:** custom roles per app function (`app_case_reader`, `app_case_writer`), schema-level grants, no `db_owner` for apps. Add **row-level security** if counsellors may only see their own cases, and **dynamic data masking** for support staff.
- **Network:** private endpoint + `publicNetworkAccess=Disabled`, **Allow Azure services** off, and **outbound networking restrictions** on (`restrictOutboundNetworkAccess`) to stop data exfiltration via linked servers. Use the Proxy connection policy through private endpoints unless you open the Redirect port range 11000–11999 inside the VNet.
- **Auditing:** server-level to the Sentinel workspace (`SQLSecurityAuditEvents`), plus long-term retention to immutable storage if regulation requires. Build analytics rules for failed-login bursts, `succeeded=false` permission-denied spikes, and changes to auditing or firewall settings.
- **Encryption:** TDE always on (service-managed is fine for most). Use CMK TDE when policy demands key ownership or revocation (9.1). Use Always Encrypted for a few high-value columns (government IDs, banking details), keeping in mind that it limits queries (deterministic = equality only, unless you use secure enclaves).
- **Defender for SQL** on production servers (Day 20): vulnerability assessment baselines in CI, threat alerts into Defender XDR/Sentinel.
- **Cost:** serverless with auto-pause for dev/test, and the free offer for POCs. For production, size vCores and watch out for tools that keep connections open.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| Query editor: *"Cannot open server ... Client with IP address ... is not allowed"* | No firewall rule for your browser IP | 0.4 **Add your client IPv4 address** |
| Query editor: *Deny Public Network Access is set to Yes* during the lab | Public access still Disabled | 0.4 set **Selected networks** |
| `CREATE USER ... FROM EXTERNAL PROVIDER` fails | Not connected as an Entra principal, or a name mismatch | `SELECT SUSER_SNAME()`; use the exact Entra display name |
| Probe: download failed | `snet-app` has no outbound internet or the NSG blocks it | 3.1 |
| Probe step 2: *Login failed for user '<token-identified principal>'* | Contained user missing, or the VM name differs from the user name | Re-run section 2 of the script with the right name |
| Probe step 1 resolves to a public IP | Zone not linked to `vnet-app` or A record missing | 6.1 checks |
| Database never shows **Paused** | A tool is still connected (SSMS, Query editor, VS Code) | Close every connection; check **Monitoring > Metrics > Free amount remaining** |
| AE wizard can't list vault keys | Vault firewall blocks your laptop, or you lack a Crypto role | Part 8 prerequisites |
| SSMS shows `0x...` even with AE enabled | Missing Key Vault permissions for your identity on the CMK | Grant **Key Vault Crypto User** on that key |
| Audit query returns nothing | Ingestion delay (up to 15 min), or the diagnostic setting is on the user DB, not server-level | Wait; recheck 2.3 |

---

## Evidence checklist

Copy [`templates/evidence-log.md`](../../templates/evidence-log.md) to `labs/completed/day-11.md` and attach:

- [ ] Cost checkpoint at start and end, plus the free vCore amount before and after
- [ ] State check output (0.3)
- [ ] Entra admin + Entra-only setting; the 18456 Entra-only error
- [ ] Auditing configuration (server level, Log Analytics only)
- [ ] `sys.database_permissions` result and row count = 10
- [ ] `encrypt_option = TRUE`, minimum TLS 1.2, `encryption_state = 3`, plus your TDE explanation
- [ ] Private endpoint, A record, VNet links; probe output (private IP, MI query, Msg 229, Entra-only refusal)
- [ ] KQL results showing success and failure events
- [ ] Always Encrypted: CMK metadata, ciphertext screenshot, plaintext screenshot (or a **simulated** label + 8.4 table)
- [ ] CMK TDE design table; Defender for SQL note
- [ ] "Deny Public Network Access" error after 10.2; database **Paused**
- [ ] Failure test matrix filled in

Redact tenant/subscription IDs, object IDs, IP addresses and anything resembling a connection string.

---

## Sources

- [Azure SQL Database free offer](https://learn.microsoft.com/azure/azure-sql/database/free-offer) · [Free offer FAQ](https://learn.microsoft.com/azure/azure-sql/database/free-offer-faq)
- [Microsoft Entra-only authentication](https://learn.microsoft.com/azure/azure-sql/database/authentication-azure-ad-only-authentication) · [Contained users mapped to Entra identities](https://learn.microsoft.com/azure/azure-sql/database/authentication-aad-configure)
- [Auditing overview](https://learn.microsoft.com/azure/azure-sql/database/auditing-overview) · [Audit to Log Analytics](https://learn.microsoft.com/azure/azure-sql/database/auditing-setup)
- [Minimum TLS version](https://learn.microsoft.com/azure/azure-sql/database/connectivity-settings) · [TDE overview](https://learn.microsoft.com/azure/azure-sql/database/transparent-data-encryption-tde-overview) · [TDE with customer-managed keys](https://learn.microsoft.com/azure/azure-sql/database/transparent-data-encryption-byok-overview)
- [Azure Private Link for Azure SQL](https://learn.microsoft.com/azure/azure-sql/database/private-endpoint-overview) · [Deny public network access](https://learn.microsoft.com/azure/azure-sql/database/connectivity-settings#deny-public-network-access)
- [Always Encrypted](https://learn.microsoft.com/sql/relational-databases/security/encryption/always-encrypted-database-engine) · [Always Encrypted wizard](https://learn.microsoft.com/sql/relational-databases/security/encryption/always-encrypted-wizard) · [CMK in Azure Key Vault](https://learn.microsoft.com/sql/relational-databases/security/encryption/create-and-store-column-master-keys-always-encrypted)
- [go-sqlcmd authentication methods](https://learn.microsoft.com/sql/tools/sqlcmd/sqlcmd-authentication)
- [Defender for Azure SQL](https://learn.microsoft.com/azure/defender-for-cloud/defender-for-sql-introduction)
