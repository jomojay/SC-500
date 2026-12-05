# Day 13 Guided Lab: Secure application platform services (with a WAF deep dive)

> Companion to [`labs/day-13-app-platform.md`](../day-13-app-platform.md). Every objective in that lab is covered here as click-by-click portal steps, verification commands, a Bicep replay and a teardown.
> Checked against Microsoft Learn on **2026-12-05**. Portal labels drift over time. If a label differs, search the blade for the setting name used here.

| | |
|---|---|
| **Time** | About 3 hours, including a **WAF window of 75 minutes or less** |
| **Region** | Canada Central (`canadacentral`) |
| **Estimated cost** | **About US$1.50 to US$2.50** if you finish on time (details in [Budget](#budget-and-cost-estimate)) |
| **Biggest risk** | Leaving Application Gateway WAF_v2 running. That costs about **US$12/day**, so a forgotten week burns about US$85 of your US$180. |

---

## Contents

0. [Prep (20 min)](#part-0-prep-20-min)
1. [App Service (30 min)](#part-1-app-service-30-min)
2. [Function: blob event + no account keys (30 min)](#part-2-function-blob-event-with-no-account-keys-30-min)
3. [Logic App: alert-shaped intake (20 min)](#part-3-logic-app-alert-shaped-intake-20-min)
4. [Container Apps station (20 min, then delete)](#part-4-container-apps-station-20-min-then-delete)
5. [**WAF on Application Gateway (timed, 75 min max)**](#part-5-waf-on-application-gateway-timed)
6. [APIM backend protection design for Day 25](#part-6-apim-backend-protection-design-for-day-25)
7. [Failure test matrix](#part-7-failure-test-matrix)
8. [Teardown and cost check](#part-8-teardown-and-cost-check)
9. [Bicep replay](#part-9-bicep-replay)
10. [Production notes for putting WAF in front of a real app](#part-10-production-notes-for-putting-waf-in-front-of-a-real-app)
11. [Troubleshooting](#troubleshooting) and [evidence checklist](#evidence-checklist)

---

## Objective map

| Lab objective (from `day-13-app-platform.md`) | Where it is done | Evidence |
|---|---|---|
| App Service: free tier, HTTPS, TLS, FTPS off, secure deployment | 1.1 to 1.3 | Configuration screenshot |
| Easy Auth with `Pathfinder-Case-API`, health endpoint excluded | 1.6 to 1.7 | 401 vs 200 curl output |
| Managed identity + Key Vault reference | 1.4 to 1.5 | Green "Key vault Reference" status, `keyVaultReferenceResolved: true` |
| Access restrictions / VNet integration / private endpoint review | 1.8 and 5.5 | Decision note + 403 from the direct URL |
| Consumption Function, blob event, MI, no account keys | Part 2 | `allowSharedKeyAccess=false` and the function still runs |
| Logic App alert event, sanitized record, MI, restricted trigger, key rotation | Part 3 | Sanitized blob, rejected caller, old URL fails |
| Diagnostics to the security workspace | 0.3, 1.9, 2.8, 3.6, 4.2, 5.4 | KQL results |
| ACI vs Container Apps comparison + one Container App via ACR + MI | Part 4 | Comparison table, app response, deletion proof |
| WAF policy: OWASP managed rules, exclusions, detection then prevention, logs | Part 5 | Detection logs, 403 in prevention, KQL |
| APIM backend protections design (Day 25) | Part 6 | Policy design record |
| Failure tests | Part 7 | Test table |
| Delete WAF, public IP, paid plans | Part 8 | `az resource list` empty output |

---

## Budget and cost estimate

**Why Application Gateway WAF_v2 and not Front Door?** The lab objective is OWASP *managed* rules on Application Gateway. On Front Door, managed rules need **Premium**, which has a US$330/month base fee. Front Door Standard (US$35/month) supports custom rules only, so it does not meet the objective. Application Gateway WAF_v2 bills per hour, so a 75-minute window costs under a dollar.

| Item | Price used (check the portal's Review + create page) | Lab usage | Estimate |
|---|---|---|---:|
| App Gateway WAF_v2 fixed | about US$0.443/hr in East US. Canada Central is slightly higher, so plan on **US$0.50/hr**. | 1.5 h (create, test, delete) | US$0.75 |
| App Gateway capacity units | about US$0.0144/CU-hour; min instances = 0 | 1–2 CU | < US$0.05 |
| Standard public IP | about US$0.005/hr | 1.5 h | < US$0.01 |
| ACR Basic | about US$0.167/day | 1 day | US$0.17 |
| Container Apps (consumption) | Monthly free grant: 180k vCPU-s, 360k GiB-s, 2M requests | tiny | US$0 |
| Functions Flex Consumption | Monthly free grant: 100k GB-s and 250k executions | tiny | US$0 |
| Logic App (consumption) | Fractions of a cent per action | about 20 runs | < US$0.01 |
| App Service **F1 Free** | free | kept to Day 30 | US$0 |
| Storage (LRS) + Event Grid | Event Grid's first 100k operations/month are free | tiny | < US$0.05 |
| Log Analytics | 5 GB/month free per billing account; daily cap 0.2 GB | < 50 MB | US$0 |
| **Total** | | | **about US$1.50 (US$2.50 worst case)** |

Your Day 1 budget bucket for "Firewall, gateway, WAF, and other network burst labs" is US$35, so this uses about 3% of it.

**Rules for this lab**

1. Do Parts 0–4 first. They are free or almost free. Start the Application Gateway only when everything else is ready.
2. Write down the time you click **Create** on the Application Gateway. Set a phone timer for **60 minutes**.
3. Delete the gateway and its public IP **before** writing up evidence. Take screenshots during the window, and write them up after.
4. Run the [cost checkpoint](../../docs/cost-control.md#daily-cost-checkpoint) at the start and end.

---

## Architecture you will build

```mermaid
flowchart LR
    C["Cloud Shell / laptop (test client)"] -->|"HTTP :80 (lab only)"| AGW["App Gateway WAF_v2<br/>wafpol-sc500-d13<br/>DRS 2.2 + Bot Manager"]
    AGW -->|"HTTPS :443, service endpoint"| APP["App Service F1<br/>app-sc500-pathfinder-SUFFIX<br/>Easy Auth + MI"]
    APP -->|"Key Vault reference (MI)"| KV["Day 10 Key Vault"]
    ST["Storage stsc500d13SUFFIX<br/>shared key OFF"] -->|"BlobCreated (Event Grid)"| FN["Function (Flex Consumption)<br/>func-sc500-docs-SUFFIX"]
    C -->|"POST alert (IP-restricted)"| LA["Logic App (consumption)<br/>logic-sc500-analyst-task"]
    LA -->|"PUT sanitized record (MI)"| ST
    ACR["ACR Basic"] -->|"AcrPull (UAMI)"| ACA["Container App"]
    AGW & APP & FN & LA & ACA -.->|"diagnostics"| LAW["law-sc500-sec-cc<br/>(reused by Sentinel on Day 28)"]
```

---

## Part 0: Prep (20 min)

### 0.1 Cost checkpoint
Open **Cost Management > Cost analysis > Daily costs** and fill in the checkpoint block in your evidence log. Confirm that nothing from Day 12 (Firewall, public IPs) is still billing.

### 0.2 Cloud Shell variables
Open **Cloud Shell (Bash)** from the portal top bar. Cloud Shell loses variables when it times out, so save them to a file:

```bash
cat > ~/d13.env <<'EOF'
export LOC=canadacentral
export RG_APP=rg-sc500-app-cc
export RG_SEC=rg-sc500-sec-cc
export RG_CORE=rg-sc500-core-cc
export RG_DATA=rg-sc500-data-cc
export SUFFIX=CHANGE_ME          # 6 lowercase letters/digits, e.g. output of: openssl rand -hex 3
export APP=app-sc500-pathfinder-$SUFFIX
export FUNC=func-sc500-docs-$SUFFIX
export ST=stsc500d13$SUFFIX
export LAW=law-sc500-sec-cc
export KV=CHANGE_ME              # your Day 10 Key Vault name
export API_CLIENT_ID=CHANGE_ME   # Pathfinder-Case-API application (client) ID
export TENANT_ID=$(az account show --query tenantId -o tsv)
EOF
nano ~/d13.env        # replace the three CHANGE_ME values
source ~/d13.env      # run this again every time Cloud Shell restarts
```

Get the lab code. If the Day 13 files are not merged into your repo yet, upload them with Cloud Shell **Manage files > Upload**.

```bash
cd ~ && git clone https://github.com/jomojay/SC-500.git 2>/dev/null || (cd SC-500 && git pull)
cd ~/SC-500/IaC/day-13-app-platform && ls src/webapp src/function
```

### 0.3 Security Log Analytics workspace (reused on Day 28)
The lab sends diagnostics "to the security workspace later used by Sentinel". Create it once now. Day 28 then onboards Sentinel onto this workspace instead of making a new one.

1. Portal search **Log Analytics workspaces > + Create**.
2. **Basics:** Resource group `rg-sc500-sec-cc`, Name `law-sc500-sec-cc`, Region **Canada Central**. Select **Review + Create > Create**.
3. Open the workspace and go to **Settings > Usage and estimated costs > Daily cap**. Set it to **On** with **0.2 GB/day**, then **OK**.
4. Leave retention at 30 days, which is free for the Analytics tier.

### 0.4 Prepare `Pathfinder-Case-API` (Day 4 registration) for token tests
**Microsoft Entra admin center > App registrations > Pathfinder-Case-API**

1. **Overview:** copy the **Application (client) ID** into `API_CLIENT_ID`.
2. **Expose an API:** confirm that **Application ID URI** = `api://<client-id>` (select **Add** if it is empty). Confirm that the `Case.Read` scope from Day 4 exists.
3. **Expose an API > + Add a client application:** Client ID `04b07795-8ddb-461a-bbee-02f9e1bf7b46` (Azure CLI). Tick `Case.Read`, then **Add application**. This lets you get a test token with `az` without a consent prompt.
4. **Manifest:** set `"requestedAccessTokenVersion": 2` (in older manifest views this is `"accessTokenAcceptedVersion": 2`), then **Save**. This makes tokens match the v2.0 issuer you configure in Easy Auth.

### 0.5 Synthetic secret and Key Vault network check
**Key vaults > (Day 10 vault)**

1. **Objects > Secrets > + Generate/Import:** Name `pathfinder-synthetic-config`, Secret value `synthetic-not-real-<random>`, set an **expiration date** 30 days out, then **Create**.
2. **Settings > Networking:** note the current mode. Day 10 ended with **public access disabled**. An F1 Web App cannot reach a private-only vault because Free has no VNet integration. You will open a narrow firewall exception in step 1.5 and close it in teardown.

---

## Part 1: App Service (30 min)

### 1.1 Create the Web App on the Free tier
**App Services > + Create > Web App**

| Tab | Setting | Value |
|---|---|---|
| Basics | Resource group | `rg-sc500-app-cc` |
| | Name | `app-sc500-pathfinder-<SUFFIX>`. Leave **Secure unique default hostname** **On**: it prevents subdomain takeover. The commands below read the real hostname. |
| | Publish | **Code** |
| | Runtime stack | **Node 22 LTS** |
| | Operating system | **Linux** |
| | Region | **Canada Central**. If you get a quota error, use **Canada East** (see [Troubleshooting](#troubleshooting)). Everything else in the guide stays the same. |
| | Linux plan | **Create new** > `asp-sc500-d13-free` |
| | Pricing plan | **Free F1** (open "Explore pricing plans" if it is not listed). A quota error here? See [Troubleshooting](#troubleshooting). |
| Database | | none |
| Deployment | Basic authentication | **Disable** |
| Networking | Enable public access | **On** (F1 cannot use VNet integration or private endpoints) |
| Monitoring | Application Insights | **No** (diagnostic settings are used instead, which keeps it free) |

Select **Review + create > Create**.

### 1.2 Harden platform settings
**Web App > Settings > Configuration > General settings**

| Setting | Value | Why |
|---|---|---|
| Startup Command | `node server.js` | |
| SCM Basic Auth Publishing Credentials | **Off** | Deployments must use Entra identities, not a shared password |
| FTP Basic Auth Publishing Credentials | **Off** | |
| FTP state | **Disabled** | The lab asks for FTPS disabled. Disabled blocks both FTP and FTPS. |
| HTTP version | **2.0** | |
| HTTPS Only | **On** | Redirects HTTP to HTTPS |
| Minimum Inbound TLS Version | **1.2** (1.3 is acceptable if all clients support it) | |
| SCM Minimum Inbound TLS Version | **1.2** | |
| Remote debugging | **Off** | |
| Incoming client certificates | **Ignore** | |

Select **Save > Continue**.

**Monitoring > Health check** needs Basic (B1) or above, so it's unavailable on F1. Skip it. The App Gateway runs its own `/health` probe in step 5.3. On Basic+ you would enable it with path `/health`.

### 1.3 Deploy the stub API
In Cloud Shell:

```bash
source ~/d13.env
cd ~/SC-500/IaC/day-13-app-platform/src/webapp
zip -q -r /tmp/webapp.zip server.js package.json
echo "export APP_HOST=$(az webapp show -g $RG_APP -n $APP --query defaultHostName -o tsv)" >> ~/d13.env && source ~/d13.env
az webapp deploy -g $RG_APP -n $APP --src-path /tmp/webapp.zip --type zip
curl -s https://$APP_HOST/health; echo
```
Expected output: `{"status":"ok"}`. Basic auth is off, so the deploy goes through your Entra login.

### 1.4 Managed identity and least-privilege Key Vault access
1. **Web App > Settings > Identity > System assigned:** set Status to **On**, then **Save > Yes**. Copy the **Object (principal) ID**.
2. **Key Vault > Objects > Secrets > pathfinder-synthetic-config > Access control (IAM) > + Add > Add role assignment.**
   - Role: **Key Vault Secrets User**
   - Members: **Managed identity** > App Service > `app-sc500-pathfinder-<SUFFIX>`
   - **Review + assign.** The scope is this one secret, not the whole vault.

### 1.5 Key Vault reference
1. **Key Vault > Settings > Networking > Firewalls and virtual networks:** select **Allow public access from specific virtual networks and IP addresses**. Under **Firewall**, add each of the app's outbound IPs. List them with:
   ```bash
   az webapp show -g $RG_APP -n $APP --query possibleOutboundIpAddresses -o tsv | tr ',' '\n'
   ```
   Select **Apply**.
   > **Heads-up (seen in a real run):** App Service resolves Key Vault references from *platform* IPs that may not be in `possibleOutboundIpAddresses`. If the reference stays `AccessToKeyVaultDenied` (a ForbiddenByFirewall error), enable the vault's **AuditEvent** diagnostic to `law-sc500-sec-cc`, restart the app, and query `AzureDiagnostics | where ResourceProvider == "MICROSOFT.KEYVAULT" | where identity_claim_oid_g == "<app principal id>" | project TimeGenerated, CallerIPAddress, ResultSignature`. Add those `CallerIPAddress` values. Denied calls are logged too, so the firewall can stay on Deny.

   *(Residual risk: Free-tier outbound IPs are shared with other tenants on the same stamp. RBAC still blocks them, but in production you would use Basic+ with VNet integration and a private endpoint. This exception is closed in teardown.)*
2. **Web App > Settings > Environment variables > App settings > + Add:**
   - Name `PATHFINDER_SYNTHETIC_CONFIG`
   - Value `@Microsoft.KeyVault(VaultName=<KV>;SecretName=pathfinder-synthetic-config)`
   - **Apply > Apply > Confirm**.
3. Reopen **Environment variables**. The **Source** column should show **Key vault Reference** with a green tick. A red mark means a role or firewall problem; see [Troubleshooting](#troubleshooting).

### 1.6 App Service Authentication (Easy Auth)
**Web App > Settings > Authentication > Add identity provider**

| Setting | Value |
|---|---|
| Identity provider | **Microsoft** |
| Tenant type | Workforce configuration (current tenant) |
| App registration type | **Provide the details of an existing app registration** (this stops the portal from adding a client secret to your API registration) |
| Application (client) ID | `<API_CLIENT_ID>` |
| Client secret | *(leave empty: this is an API that only validates bearer tokens)* |
| Issuer URL | `https://login.microsoftonline.com/<TENANT_ID>/v2.0` |
| Allowed token audiences | `api://<API_CLIENT_ID>` and `<API_CLIENT_ID>` (one per line) |
| Client application requirement | **Allow requests from specific client applications** > `04b07795-8ddb-461a-bbee-02f9e1bf7b46` |
| Identity requirement | Allow requests from any identity |
| Tenant requirement | **Allow requests only from the issuer tenant** |
| Restrict access | **Require authentication** |
| Unauthenticated requests | **HTTP 401 Unauthorized: recommended for APIs** |
| Token store | Off (not needed for a bearer-token API) |

Select **Add**.

### 1.7 Exclude only `/health` from authentication
The portal has no field for excluded paths, so set it through the ARM API. This helper is reused in Part 2.

```bash
cat >> ~/d13.env <<'EOF'
exclude_auth_paths() {  # usage: exclude_auth_paths <rg> <site> '<json array>'
  local id; id=$(az resource show -g "$1" -n "$2" --resource-type Microsoft.Web/sites --query id -o tsv)
  az rest --method get --url "$id/config/authsettingsV2?api-version=2024-04-01" \
    | jq --argjson p "$3" '{properties: (.properties | .globalValidation.excludedPaths = $p)}' > /tmp/auth.json
  az rest --method put --url "$id/config/authsettingsV2?api-version=2024-04-01" --body @/tmp/auth.json -o none \
    && echo "excludedPaths now: $3"
}
EOF
source ~/d13.env
exclude_auth_paths $RG_APP $APP '["/health"]'
```

**Verify (save this output as evidence):**
```bash
curl -s -o /dev/null -w "anonymous /        -> %{http_code}\n" https://$APP_HOST/
curl -s -o /dev/null -w "anonymous /health  -> %{http_code}\n" https://$APP_HOST/health
TOKEN=$(az account get-access-token --scope api://$API_CLIENT_ID/Case.Read --query accessToken -o tsv)
curl -s -H "Authorization: Bearer $TOKEN" https://$APP_HOST/; echo
curl -s -o /dev/null -w "http:// redirect   -> %{http_code}\n" http://$APP_HOST/
```
Expected results: `401`, `200`, then a JSON body with `"keyVaultReferenceResolved":true` and your UPN as `caller`, then `301`.
> If `get-access-token` fails in Cloud Shell, run `az login --use-device-code` once in Cloud Shell, or run the command from your local Azure CLI.

### 1.8 Networking review (decision record, no deployment)
**Web App > Settings > Networking** shows what each tier allows. Record this table:

| Control | F1 Free | B1 Basic and up | Used today |
|---|---|---|---|
| Access restrictions (IP, service tag, service endpoint) | Yes | Yes | **Yes**: lock the app to the App Gateway subnet in 5.5 |
| VNet integration (outbound) | No | Yes | No. That is why the Key Vault firewall exception is needed. |
| Private endpoint (inbound) | No | Yes | No |

Decision: keep F1 for the POC (US$0). Production uses Basic+ (or Premium v3) with a **private endpoint** and VNet integration, with App Gateway in the same VNet. Public access is then disabled entirely.

### 1.9 Diagnostics
**Web App > Monitoring > Diagnostic settings > + Add diagnostic setting**
- Name `to-law-sc500-sec`
- Logs: **allLogs** (or tick HTTP logs, Console, App, Audit, IPSecurity Audit, Platform, Authentication if listed)
- Destination: **Send to Log Analytics workspace** > `law-sc500-sec-cc`. Select **Resource specific** if asked.
- **Save**

---

## Part 2: Function, blob event with no account keys (30 min)

The design uses **Flex Consumption**, the current consumption plan. Linux Consumption is on a retirement path, and Flex supports managed identity for *both* host storage and deployment storage. That is what "avoid account keys in settings" needs.

### 2.1 Storage account for documents
**Storage accounts > + Create**
- Basics: RG `rg-sc500-app-cc`, name `stsc500d13<SUFFIX>`, region Canada Central, Performance Standard, Redundancy **LRS**
- Advanced: **Require secure transfer** on, **Allow enabling anonymous access on individual containers** off, **Default to Microsoft Entra authorization in the Azure portal** on, Minimum TLS **1.2**. Leave **Enable storage account key access** *on for now*. You will switch it off in 2.7 as the proof test.
- **Review + create > Create**

Then:
- **Data storage > Containers > + Container:** create `intake`, `records` and `deployments`, all private.
- **Access control (IAM) > Add role assignment:** give *yourself* **Storage Blob Data Contributor** on this account so the portal can upload with Entra.

Confirm Flex Consumption is offered in the region (it lists in the portal only where supported):
```bash
az functionapp list-flexconsumption-locations --query "[?name=='canadacentral']" -o table
```
If nothing returns, use **East US 2** for the Function only, and record why.

### 2.2 Create the Function App
**Function App > + Create > Flex Consumption > Select**

| Tab | Setting | Value |
|---|---|---|
| Basics | RG / Name / Region | `rg-sc500-app-cc` / `func-sc500-docs-<SUFFIX>` / Canada Central |
| | Runtime stack / Version | **Python** / **3.12** |
| | Instance size | 2048 MB |
| Storage | Storage account | `stsc500d13<SUFFIX>` |
| Networking | Public access | On |
| Monitoring | Application Insights | **Yes** > Create new `appi-sc500-d13`, Workspace `law-sc500-sec-cc` |
| Deployment | Basic authentication | **Disable** |
| Authentication | Host storage / Application Insights / Deployment storage | **Managed identity** > **System-assigned** for each (where the tab offers it) |

Select **Review + create > Create**.

### 2.3 Remove any key-based settings and wire identity
**Function App > Settings > Identity:** confirm that **System assigned = On**.

Assign roles on the **storage account > Access control (IAM)** to the function's managed identity:
- **Storage Blob Data Owner** (host storage + deployment package)
- **Storage Queue Data Contributor**
- **Storage Table Data Contributor**

Then on **Application Insights `appi-sc500-d13` > Access control (IAM)**: add **Monitoring Metrics Publisher** for the function's identity. Next, go to **Configure > Properties > Local Authentication > Disabled** and **Save**.

**Function App > Settings > Environment variables:**
- If `AzureWebJobsStorage` exists with a connection string, **delete it** and add `AzureWebJobsStorage__accountName` = `stsc500d13<SUFFIX>`.
- Add `APPLICATIONINSIGHTS_AUTHENTICATION_STRING` = `Authorization=AAD` if the portal did not.
- Confirm there is **no** value containing `AccountKey=` anywhere. **Apply.**

Then go to **Settings > Configuration > General settings**: FTP state **Disabled**, HTTPS Only **On**, minimum TLS **1.2**, SCM basic auth **Off**. **Save.**

CLI check for any key-based settings:
```bash
az functionapp config appsettings list -g $RG_APP -n $FUNC --query "[?contains(value,'AccountKey')].name" -o tsv   # expect empty
az functionapp show -g $RG_APP -n $FUNC --query "properties.functionAppConfig.deployment.storage.authentication" -o json
```
The second command should show `"type": "SystemAssignedIdentity"`. If it shows a connection string, change **Settings > Deployment settings > Authentication** to system-assigned identity.

### 2.4 Deploy the function code
```bash
cd ~/SC-500/IaC/day-13-app-platform/src/function
zip -q -r /tmp/func.zip function_app.py host.json requirements.txt
echo "export FUNC_HOST=$(az functionapp show -g $RG_APP -n $FUNC --query defaultHostName -o tsv)" >> ~/d13.env && source ~/d13.env
az functionapp deployment source config-zip -g $RG_APP -n $FUNC --src /tmp/func.zip --build-remote true
az functionapp function list -g $RG_APP -n $FUNC --query "[].name" -o tsv
```
Expected: `intake_blob_created` and `intake_status`.

### 2.5 Require Entra auth for HTTP routes
Repeat **step 1.6** on the Function App, with the same values. Then exclude the Event Grid webhook path. That path is still protected by the Functions system key that Event Grid uses:
```bash
exclude_auth_paths $RG_APP $FUNC '["/runtime/webhooks/eventgrid"]'
```

### 2.6 Send a synthetic blob event
**Storage account > Events > + Event Subscription**

| Setting | Value |
|---|---|
| Name | `evgs-intake-to-func` |
| Event Schema | Event Grid Schema |
| System Topic Name | `evgt-stsc500d13` |
| Filter to Event Types | **Blob Created** only |
| Endpoint Type | **Azure Function** > select `func-sc500-docs-<SUFFIX>` / `intake_blob_created` |
| *Filters* tab | **Enable subject filtering** > Subject Begins With `/blobServices/default/containers/intake/` |

Select **Create**. Then upload a synthetic file. In **Containers > intake > Upload**, the authentication method should say **Microsoft Entra user account**. Upload a file such as `resume-synthetic-001.txt` containing `Synthetic resume - not real data`.

Verify in **Log Analytics `law-sc500-sec-cc` > Logs** (allow 2–5 minutes):
```kusto
AppTraces
| where TimeGenerated > ago(30m)
| where Message has "Pathfinder intake event"
| project TimeGenerated, AppRoleName, Message
```

### 2.7 Proof test: switch account keys off
**Storage account > Settings > Configuration > Allow storage account key access > Disabled > Save.**

Upload `resume-synthetic-002.txt` and rerun the KQL. **A new log line means the function runs with no account keys.** That line is your strongest evidence for this objective.

### 2.8 Unauthorized caller test and diagnostics
```bash
KEY=$(az functionapp keys list -g $RG_APP -n $FUNC --query functionKeys.default -o tsv)
curl -s -o /dev/null -w "no token, no key -> %{http_code}\n" "https://$FUNC_HOST/api/intake-status"
curl -s -o /dev/null -w "key, no token   -> %{http_code}\n" "https://$FUNC_HOST/api/intake-status?code=$KEY"
TOKEN=$(az account get-access-token --scope api://$API_CLIENT_ID/Case.Read --query accessToken -o tsv)
curl -s -o /dev/null -w "token + key     -> %{http_code}\n" -H "Authorization: Bearer $TOKEN" "https://$FUNC_HOST/api/intake-status?code=$KEY"
unset KEY TOKEN
```
Expected: `401`, `401`, `200`. Defense in depth: Entra identity first, then the function key.

Diagnostics: logs already flow to `law-sc500-sec-cc` through workspace-based Application Insights. Also add **Function App > Monitoring > Diagnostic settings > + Add**: `FunctionAppLogs` to `law-sc500-sec-cc`, if offered.

---

## Part 3: Logic App, alert-shaped intake (20 min)

### 3.1 Create
**Logic apps > + Add > Consumption (Multi-tenant) > Select**
- RG `rg-sc500-app-cc`, name `logic-sc500-analyst-task`, region Canada Central
- **Enable log analytics: Yes** > workspace `law-sc500-sec-cc`
- **Review + create > Create**

**Settings > Identity > System assigned > On > Save.**
**Storage account > Data storage > Containers > `records` > Access Control (IAM) > Add role assignment:** **Storage Blob Data Contributor** for the Logic App's identity. The scope is that one container.

### 3.2 Build the workflow (designer)
**Development Tools > Logic app designer**

1. Trigger **Request > When a HTTP request is received**.
   - Method: **POST**
   - **Use sample payload to generate schema**, paste:
     ```json
     {"alertId":"ALR-0001","severity":"high","title":"Synthetic impossible travel","caseId":"CASE-1001","reporterEmail":"someone@example.org","notes":"free text with personal details"}
     ```
   - Trigger **Settings** tab: turn on **Secure inputs** (the raw payload is hidden from run history).
2. **+ > Add an action > Data Operations > Compose**, rename it to `Sanitize`. Inputs (switch to code view or paste):
   ```json
   {
     "alertId": "@{triggerBody()?['alertId']}",
     "severity": "@{toUpper(triggerBody()?['severity'])}",
     "title": "@{take(triggerBody()?['title'], 80)}",
     "caseId": "@{triggerBody()?['caseId']}",
     "createdUtc": "@{utcNow()}",
     "source": "logic-sc500-analyst-task"
   }
   ```
   `reporterEmail` and `notes` are **intentionally dropped**. That is the "sanitized record".
3. **+ > HTTP > HTTP**, rename it to `Write_record`:
   - Method **PUT**
   - URI `https://stsc500d13<SUFFIX>.blob.core.windows.net/records/@{triggerBody()?['alertId']}-@{guid()}.json`
   - Headers: `x-ms-blob-type: BlockBlob`, `x-ms-version: 2023-11-03`, `Content-Type: application/json`
   - Body: **Outputs** of `Sanitize`
   - Advanced parameters > **Authentication: Managed identity**, **System-assigned managed identity**, Audience `https://storage.azure.com/`
   *(Same result as the Blob connector, with no API connection object and no key. The Blob managed connector with "Logic Apps Managed Identity" auth is the equivalent alternative.)*
4. **+ > Request > Response**, status code **202**, body `{"status":"accepted"}`.
5. **Save**. Open the trigger and copy the **HTTP URL**.

### 3.3 Restrict inbound trigger access
1. In Cloud Shell, run `curl -s https://api.ipify.org; echo` to get Cloud Shell's current egress IP.
2. **Settings > Workflow settings > Access control configuration > Allowed inbound IP addresses: Specific IP ranges.** Set **IP ranges for triggers** to `<that IP>/32`. **Save.**

### 3.4 Test allowed, then denied
```bash
LA_URL='<paste trigger URL>'
curl -s -w "\n%{http_code}\n" -X POST "$LA_URL" -H "Content-Type: application/json" \
  -d '{"alertId":"ALR-0001","severity":"high","title":"Synthetic impossible travel","caseId":"CASE-1001","reporterEmail":"someone@example.org","notes":"free text"}'
```
Expected: `202`. Open **Containers > records**. The new JSON contains **no** `reporterEmail` or `notes`.

Denied path: send the same request from your **laptop** (a different IP):
```powershell
Invoke-RestMethod -Method Post -Uri '<trigger URL>' -ContentType 'application/json' -Body '{"alertId":"ALR-0002","severity":"low","title":"t"}'
```
Expected: an authorization error naming your IP as not allowed.

### 3.5 Rotate the callback URL
The URL contains a SAS signature (`sig=`), so treat it like a password.
**Settings > Access keys > Regenerate** the **Primary** key. Re-run the Cloud Shell `curl` with the *old* URL. Expected: **401**. Copy the new URL from the trigger. Then run `unset LA_URL`.

> Production: also add an **Authorization policy** (Microsoft Entra ID OAuth) so callers need a token, and front the trigger with APIM.

### 3.6 Diagnostics check
```kusto
AzureDiagnostics
| where TimeGenerated > ago(1h)
| where ResourceProvider == "MICROSOFT.LOGIC"
| project TimeGenerated, OperationName, status_s, resource_actionName_s
| order by TimeGenerated desc
```

---

## Part 4: Container Apps station (20 min, then delete)

### 4.1 Compare (fill into your evidence)

| Concern | Azure Container Instances (ACI) | Azure Container Apps (ACA) |
|---|---|---|
| Best for | Short, isolated task or job; per-second billing | Long-running HTTP apps/APIs, revisions, scale to zero |
| Managed identity | System + user-assigned | System + user-assigned |
| ACR pull without admin creds | Yes, with a user-assigned MI that has AcrPull | Yes, MI (system or user) with AcrPull |
| Secrets | Secure environment variables / secret volumes | App secrets, Key Vault references with MI |
| Ingress exposure | Public IP/DNS label or VNet-only; no built-in HTTPS termination | Managed ingress: external, environment-only or VNet-only; automatic HTTPS |
| TLS | You terminate TLS (sidecar or App Gateway) | Platform-managed TLS; HTTP redirected to HTTPS |
| VNet/private | VNet injection (container group in a subnet) | Custom VNet environment, internal environment, private endpoint |
| Logs | Log Analytics (ContainerInstanceLog) | Log Analytics / Azure Monitor (ContainerAppConsoleLogs / SystemLogs) |
| Decision | Batch/one-off processing (for example a document scan job) | Pathfinder services that need ingress, revisions and autoscale |

### 4.2 Deploy one Container App, pulling from ACR with MI
1. **Container registries > + Create:** RG `rg-sc500-app-cc`, name `acrsc500d13<SUFFIX>`, Canada Central, **Pricing plan Basic**. **Create.** Then open **Settings > Access keys** and confirm **Admin user is unchecked**.
2. Import a tiny public image (no Docker needed):
   ```bash
   az acr import -n acrsc500d13$SUFFIX --source mcr.microsoft.com/k8se/quickstart:latest --image pathfinder/hello:v1
   ```
3. **Managed Identities > + Create:** `id-sc500-d13-acapull` in `rg-sc500-app-cc`. Then on **ACR > Access control (IAM)**: add **AcrPull** for that identity.
4. **Container Apps > + Create > Container App**

| Tab | Setting | Value |
|---|---|---|
| Basics | Name / Region | `ca-sc500-hello` / Canada Central |
| | Container Apps environment | **Create new** `cae-sc500-d13`: type **Workload profiles** (Consumption only), zone redundancy off. **Monitoring:** Azure Log Analytics > `law-sc500-sec-cc`. **Networking:** default (public). |
| Container | Use quickstart image | **Unticked** |
| | Image source | **Azure Container Registry** > `acrsc500d13<SUFFIX>` / `pathfinder/hello` / `v1` |
| | Authentication | **Managed identity** > **User-assigned** > `id-sc500-d13-acapull` |
| | CPU / Memory | 0.25 / 0.5 Gi |
| Ingress | Ingress | **Enabled** |
| | Ingress traffic | **Accepting traffic from anywhere** (for the first test) |
| | Ingress type / Target port | HTTP / **80** |
| | Allow insecure connections | **Unticked** |

Select **Review + create > Create**.

### 4.3 Test, then tighten ingress
```bash
CA_FQDN=$(az containerapp show -g $RG_APP -n ca-sc500-hello --query properties.configuration.ingress.fqdn -o tsv)
curl -s -o /dev/null -w "https -> %{http_code}\n" https://$CA_FQDN
curl -s -o /dev/null -w "http  -> %{http_code} (redirect)\n" http://$CA_FQDN
```
Then go to **Container App > Settings > Ingress > Ingress traffic: Limited to Container Apps Environment > Save.** Re-run the `https` curl. Expected: **404** or no response. The app is now reachable only from inside the environment, which is "internal where the test permits".

Check **ACR > Access keys**: still no admin user. Check **Container App > Settings > Identity**: the user-assigned identity is attached and no registry password secret exists under **Settings > Secrets**.

### 4.4 Delete now
```bash
az containerapp delete -g $RG_APP -n ca-sc500-hello --yes
az containerapp env delete -g $RG_APP -n cae-sc500-d13 --yes --no-wait
az acr delete -g $RG_APP -n acrsc500d13$SUFFIX --yes
az identity delete -g $RG_APP -n id-sc500-d13-acapull
```
Day 16 creates its own ACR. Keeping this one for 3 days would cost about US$0.50 for nothing.

---

## Part 5: WAF on Application Gateway (timed)

### 5.0 How the WAF evaluates a request (2-minute read)
- **Custom rules run first**, in priority order. A matching **Block** or **Allow** stops evaluation.
- **Managed rules (DRS 2.2, based on OWASP CRS 3.3.4)** use **anomaly scoring**. Each matched rule adds to a score: Critical = 5, Error = 4, Warning = 3, Notice = 2. In **Prevention** mode a score of **5 or more blocks** the request (one critical SQLi/XSS hit is enough). In **Detection** mode the same request is only *logged*.
- **Exclusions** remove a specific request field (header, cookie, argument name) from inspection by a specific rule or group. They are how you fix false positives without switching rules off.
- **Bot Manager 1.1** classifies good, bad and unknown bots, using Microsoft threat intelligence.

### 5.1 Create the WAF policy first (free, no clock yet)
**Web Application Firewall policies (WAF) > + Create**

| Tab | Setting | Value |
|---|---|---|
| Basics | Policy for | **Regional WAF (Application Gateway)** |
| | RG / Name / Location | `rg-sc500-app-cc` / `wafpol-sc500-d13` / Canada Central |
| | Policy state | **Enabled** |
| | Policy mode | **Detection** |
| Managed rules | Managed rule set | **Microsoft_DefaultRuleSet_2.2** |
| | Bot protection / additional set | Add **Microsoft_BotManagerRuleSet_1.1** |
| Policy settings | Request body inspection | **On** |
| | Max request body size / Enforce | 128 KB / On |
| | File upload limit / Enforce | 10 MB / On |
| | Block response status code | 403 |
| Custom rules | Rule 1 | see below |
| | Rule 2 | see below |
| Association | | *skip; you associate it during gateway creation* |

**Custom rule 1: `BlockLabMarker`** (proves custom rules win)
- Rule type **Match**, Priority **10**, Status Enabled
- If: Match type **String**, Match variable **QueryString**, Operation **is**, Operator **Contains**, Transformations **Lowercase** + **URL decode**, Match values `lab=blockme`
- Then: **Deny traffic**

**Custom rule 2: `RateLimitPerClientIp`** (throttling)
- Rule type **Rate limit**, Priority **20**, Rate limit duration **1 minute**, threshold **100**, Group rate limit traffic by **Client address**
- If: Match type **String**, Match variable **RequestUri**, Operator **Begins with**, value `/`
- Then: **Deny traffic**

**Exclusion** (Managed rules tab > **Exclusions > + Add exclusions**, or later under **Settings > Managed rules**)
- Applies to: **Microsoft_DefaultRuleSet 2.2** > rule group **SQLI** (whole group, not the full rule set)
- Match variable **Request arg name**, Operator **Equals**, Selector `notes`
- Story: case workers type free-text notes such as `select candidates where status = 'open' or 1=1`. These are legitimate and must not be blocked. Exclude **only that field, only from SQLi**. XSS and the other groups still inspect it.

**Review + create > Create.**

### 5.2 Dedicated subnet for the gateway
**Virtual networks > `vnet-app` (rg-sc500-core-cc) > Settings > Subnets > + Subnet**
- Name `snet-appgw`, Starting address `10.21.4.0`, size **/24**
- **Service endpoints:** **Microsoft.Web** (lets the Web App trust *this subnet* only)
- No NSG, no route table. If you ever attach an NSG, it must allow inbound **GatewayManager** on TCP **65200–65535** and **AzureLoadBalancer**, otherwise the gateway breaks. A UDR `0.0.0.0/0` to a firewall is also unsupported for a public gateway.
- **Save**

### 5.3 Create the Application Gateway (start the clock)
**Application gateways > + Create**

| Tab | Setting | Value |
|---|---|---|
| Basics | RG / Name / Region | `rg-sc500-app-cc` / `agw-sc500-d13` / Canada Central |
| | Tier | **WAF V2** |
| | Enable autoscaling | **Yes**, Minimum instance count **0**, Maximum **2** |
| | Availability zone | None |
| | HTTP2 | Enabled |
| | WAF Policy | **wafpol-sc500-d13** |
| | Virtual network / Subnet | `vnet-app` / `snet-appgw` |
| Frontends | Frontend IP address type | **Public** > Add new `pip-agw-sc500-d13` |
| Backends | Add a backend pool | Name `pool-webapp`, Add without targets **No**, Target type **App Services** > `app-sc500-pathfinder-<SUFFIX>` |
| Configuration | Add a routing rule | Name `rule-webapp`, Priority **100** |
| | Listener | Name `listener-http`, Frontend IP **Public IPv4**, Protocol **HTTP**, Port **80**, Listener type **Basic** |
| | Backend targets | Target type **Backend pool** > `pool-webapp`. Backend settings **Add new**: name `bes-webapp-https`, protocol **HTTPS**, port **443**, **Use well known CA certificate: Yes**, cookie affinity Disabled, request timeout 30, **Override with new host name: Yes > Pick host name from backend target**. **Add > Add.** |

On **Review + create**, read the **estimated price** and record it. Then select **Create** and **write down the time**. Provisioning takes about 5–10 minutes.

When it finishes, add a health probe on `/health`. The default probe hits `/`, which returns 401 because of Easy Auth, and the backend would show *Unhealthy*.
**Application gateway > Settings > Health probes.** If the wizard already created a probe named `bes-webapp-https…` (it does when "Create custom probes" was Yes), **edit that one** instead. A backend setting holds only one probe, so the Add panel's Backend settings dropdown will be empty. Otherwise use **+ Add**:
- Name `probe-health`, Protocol **HTTPS**, **Pick host name from backend settings: Yes**, Path `/health`, interval 30, timeout 30, unhealthy threshold 3
- Backend settings: `bes-webapp-https`
- **Test > Add**

Check **Monitoring > Backend health**: status should be **Healthy**.

### 5.4 Turn on WAF logging (before any test)
**Application gateway > Monitoring > Diagnostic settings > + Add diagnostic setting**
- Name `to-law-sc500-sec`
- Logs: **ApplicationGatewayAccessLog**, **ApplicationGatewayFirewallLog** (skip the performance log and metrics)
- Destination: **Log Analytics** > `law-sc500-sec-cc`, Destination table **Resource specific**. This gives the `AGWAccessLogs` and `AGWFirewallLogs` tables instead of the legacy `AzureDiagnostics`.
- **Save**

### 5.5 Lock the backend so the WAF cannot be bypassed
**Web App > Settings > Networking > Public network access > Enabled from select virtual networks and IP addresses**
- **Main site:** Unmatched rule action **Deny**. **+ Add:** name `allow-appgw-subnet`, Action **Allow**, Priority **100**, Type **Virtual Network**, VNet `vnet-app`, Subnet `snet-appgw`. **Add rule.**
- **+ Add** a second rule: name `allow-appgw-public-ip`, Action **Allow**, Priority **110**, Type **IPv4**, IP address block `<AGW public IP>/32`. **Add rule.** *(Needed if your Web App is in Canada East: a Canada Central subnet's service endpoint may not cover a Canada East app, and then the gateway arrives from its public IP instead. It's harmless when both are in the same region.)*
- **Advanced tool site:** untick **Use main site rules**. Leave unmatched action **Allow** so that `az webapp deploy` still works. Kudu basic auth is off anyway.
- **Save**

```bash
source ~/d13.env
AGW_IP=$(az network public-ip show -g $RG_APP -n pip-agw-sc500-d13 --query ipAddress -o tsv); echo $AGW_IP
curl -s -o /dev/null -w "direct to app   -> %{http_code}\n" https://$APP_HOST/health
curl -s -o /dev/null -w "through the WAF -> %{http_code}\n" http://$AGW_IP/health
```
Expected: `403` (Ip Forbidden) and `200`. **The only path in is through the WAF.**

### 5.6 Detection mode tests (harmless payloads)
```bash
t() { printf "%-34s -> %s\n" "$1" "$(curl -s -o /dev/null -w '%{http_code}' "${@:2}")"; }
t "benign"                     "http://$AGW_IP/health?id=42"
t "SQLi in query"              "http://$AGW_IP/health?id=1%27%20OR%20%271%27%3D%271"
t "XSS in query"               "http://$AGW_IP/health?q=%3Cscript%3Ealert(1)%3C%2Fscript%3E"
t "custom rule marker"         "http://$AGW_IP/health?lab=blockme"
t "SQLi in 'comment' (POST)"   -X POST "http://$AGW_IP/health" --data-urlencode "comment=1' OR '1'='1"
t "SQLi in 'notes' (excluded)" -X POST "http://$AGW_IP/health" --data-urlencode "notes=1' OR '1'='1"
```
In **Detection**, every line returns **200**. The WAF only logs. Wait **5–10 minutes** for logs to arrive, then run these queries in **law-sc500-sec-cc > Logs**.

**Q1: what did the WAF see?**
```kusto
AGWFirewallLogs
| where TimeGenerated > ago(1h)
| project TimeGenerated, ClientIp, RequestUri, RuleSetType, RuleId, Action, Message, DetailedMessage, TransactionId
| order by TimeGenerated desc
```
**Q2: one row per request, with rule hits and the final HTTP status.**
```kusto
AGWAccessLogs
| where TimeGenerated > ago(1h)
| project TimeGenerated, ClientIp, HttpMethod, OriginalRequestUriWithArgs, HttpStatus, ServerStatus, WafMode, TransactionId
| join kind=leftouter (
    AGWFirewallLogs
    | where TimeGenerated > ago(1h)
    | summarize Rules = make_set(RuleId), Actions = make_set(Action) by TransactionId
  ) on TransactionId
| project-away TransactionId1
| order by TimeGenerated desc
```
**Q3: tuning view. Which rules fire most, and on which URIs?** (Use this at work to find false positives before switching to Prevention.)
```kusto
AGWFirewallLogs
| where TimeGenerated > ago(7d)
| summarize Hits = count(), Clients = dcount(ClientIp), SampleUris = make_set(RequestUri, 5) by RuleId, Message, Action
| order by Hits desc
```
Expected in Detection: individual rule rows (for example **942100** SQLi via libinjection, **941100** XSS via libinjection) with Action **Matched**, plus an anomaly-score row with Action **Detected**. The custom rule row shows **BlockLabMarker**. The `notes` POST produces **no SQLI rule hit**, which proves the exclusion. The `comment` POST *does* hit SQLI.

### 5.7 Switch to Prevention and repeat
**WAF policy `wafpol-sc500-d13` > Overview > Switch to prevention mode** (or **Settings > Policy settings > Mode: Prevention > Save**). Wait about 1 minute, then rerun the same `t` lines.

Expected:

| Test | Prevention result |
|---|---|
| benign | 200 |
| SQLi in query | **403** |
| XSS in query | **403** |
| custom rule marker | **403** |
| SQLi in `comment` | **403** |
| SQLi in `notes` (excluded) | **200** |

Optional rate-limit test (about 30 seconds):
```bash
for i in $(seq 1 160); do curl -s -o /dev/null -w "%{http_code}\n" http://$AGW_IP/health; done | sort | uniq -c
```
You should see some 200s followed by 403s once you pass about 100/min. The count is approximate because each instance counts separately.

After 5–10 minutes, rerun **Q2**. Blocked requests show `HttpStatus 403`, `WafMode Prevention`, an empty `ServerStatus` (they never reached the app) and Action **Blocked**.

**Screenshot now:** WAF policy overview, backend health, Q1/Q2 results, and curl output for both modes.

### 5.8 Delete the gateway (stop the clock)
```bash
az network application-gateway delete -g $RG_APP -n agw-sc500-d13
az network public-ip delete -g $RG_APP -n pip-agw-sc500-d13
az resource list -g $RG_APP --query "[?type=='Microsoft.Network/applicationGateways' || type=='Microsoft.Network/publicIPAddresses'].name" -o tsv   # expect empty
```
Note the end time, which is your billed window. Then restore direct access to the app for the rest of the course, because the access restriction would otherwise block all traffic:
**Web App > Networking > Public network access > Enabled from all networks > Save.** Optionally delete `snet-appgw` too (subnets are free).

Keep `wafpol-sc500-d13`. **A WAF policy with no gateway costs nothing**, and you can reuse it in the Bicep replay or as a reference.

---

## Part 6: APIM backend protection design for Day 25

No deployment today. Write this as a decision record (use `templates/decision-record.md`). The policy below is what Day 25 implements in front of the Pathfinder API and AI backends.

```xml
<policies>
  <inbound>
    <base />
    <!-- 1. Network: only the App Gateway / known partner ranges (drop if APIM is internal-VNet only) -->
    <ip-filter action="allow">
      <address-range from="10.21.4.0" to="10.21.4.255" />
    </ip-filter>
    <!-- 2. Identity: Entra token for Pathfinder-Case-API with the right scope/role -->
    <validate-azure-ad-token tenant-id="{{tenant-id}}" header-name="Authorization"
        failed-validation-httpcode="401" failed-validation-error-message="Unauthorized">
      <client-application-ids><application-id>{{allowed-client-app-id}}</application-id></client-application-ids>
      <audiences><audience>api://{{pathfinder-case-api-client-id}}</audience></audiences>
      <required-claims>
        <claim name="scp" match="any" separator=" "><value>Case.Read</value></claim>
      </required-claims>
    </validate-azure-ad-token>
    <!-- 3. Size: reject bodies over 128 KB (matches the WAF body limit) -->
    <validate-content unspecified-content-type-action="prevent" max-size="131072" size-exceeded-action="prevent" errors-variable-name="bodyErrors" />
    <!-- 4. Abuse: per-caller rate and quota -->
    <rate-limit-by-key calls="60" renewal-period="60" counter-key="@(context.Request.Headers.GetValueOrDefault("Authorization","").AsJwt()?.Subject ?? context.Request.IpAddress)" />
    <quota-by-key calls="10000" renewal-period="86400" counter-key="@(context.Subscription?.Id ?? context.Request.IpAddress)" />
    <!-- 5. Backend auth: APIM's managed identity, no keys in policy -->
    <authentication-managed-identity resource="api://{{pathfinder-case-api-client-id}}" />
    <set-header name="Ocp-Apim-Subscription-Key" exists-action="delete" />
  </inbound>
  <backend><base /></backend>
  <outbound>
    <base />
    <set-header name="X-Powered-By" exists-action="delete" />
    <set-header name="X-AspNet-Version" exists-action="delete" />
  </outbound>
  <on-error><base /></on-error>
</policies>
```

| Control | Policy | Threat it addresses |
|---|---|---|
| Validate JWT | `validate-azure-ad-token` (Entra-specific form of `validate-jwt`) | Anonymous or forged callers, wrong audience, missing scope |
| Request size | `validate-content max-size` | Payload bombs, body-based evasion of WAF limits |
| IP restriction | `ip-filter` | Bypassing App Gateway / WAF |
| Rate + quota | `rate-limit-by-key`, `quota-by-key` | Scraping, brute force, cost exhaustion (AI token spend on Day 25) |
| Backend MI auth | `authentication-managed-identity` | Static backend keys in config |

Recommended layering for work: **App Gateway WAF (OWASP/bot/geo) → APIM internal (identity, quotas, schema) → backend with a private endpoint**. WAF handles generic web attacks. APIM handles *who* may call *what*, and how often.

---

## Part 7: Failure test matrix

| # | Test | Command / place | Expected | Actual |
|---|---|---|---|---|
| 1 | Anonymous app request | 1.7 curl `/` | 401 | |
| 2 | Health endpoint open | 1.7 curl `/health` | 200 | |
| 3 | App identity reads allowed secret | 1.7 `keyVaultReferenceResolved` | true | |
| 4 | User without data role cannot read the secret | Sign in as a Day 2 test user with only Reader (or Key Vault Reader), then **Key Vault > Secrets > Show Secret Value**, or `az keyvault secret show --vault-name $KV -n pathfinder-synthetic-config` | Forbidden / "not authorized" | |
| 5 | Unauthorized Function request | 2.8 | 401, 401, 200 | |
| 6 | Function works with storage keys disabled | 2.7 | New AppTraces line | |
| 7 | Logic App from a non-allowed IP | 3.4 laptop | Rejected | |
| 8 | Logic App old callback URL after rotation | 3.5 | 401 | |
| 9 | Container App external access after tightening | 4.3 | 404 / unreachable | |
| 10 | Direct app access bypassing WAF | 5.5 | 403 | |
| 11 | SQLi/XSS in Prevention | 5.7 | 403 | |
| 12 | Exclusion works only for `notes` | 5.7 | notes 200, comment 403 | |
| 13 | Diagnostics contain access + platform events | KQL below | Rows from each source | |

```kusto
// 13: one query to prove each source reports to the security workspace
union withsource=Table AppServiceHTTPLogs, AppServiceIPSecAuditLogs, AppTraces, AGWAccessLogs, AGWFirewallLogs,
      (AzureDiagnostics | where ResourceProvider == "MICROSOFT.LOGIC")
| where TimeGenerated > ago(4h)
| summarize Rows = count(), Last = max(TimeGenerated) by Table
```

---

## Part 8: Teardown and cost check

**Delete today (paid or burst):**
```bash
source ~/d13.env
# WAF clock items (should already be gone from 5.8)
az network application-gateway list -g $RG_APP -o table
az network public-ip list -g $RG_APP -o table
# Container station (should already be gone from 4.4)
az containerapp list -g $RG_APP -o table; az acr list -g $RG_APP -o table
# Anything else billable left in the app RG?
az resource list -g $RG_APP --query "[].{name:name,type:type}" -o table
```

**Close the Key Vault exception.** Go to **Key Vault > Networking > Disable public access > Apply.** The Web App's reference will turn red. That is expected and documented as the F1 limitation. If a later lab needs the reference to work, temporarily re-add the IPs.

**Keep until Day 30 (free or consumption):** App Service F1, the Function (Flex), the Logic App (disable it under **Overview > Disable** if you prefer zero runs), the storage account, App Insights, `law-sc500-sec-cc`, and the WAF policy object.

**Remove the Event Grid subscription if you want zero background activity:** **Storage > Events > Event Subscriptions > evgs-intake-to-func > Delete.**

**End-of-day cost check:** **Cost Management > Cost analysis**, grouped by **Resource**, last 7 days. Application Gateway should show only today's hours. Record the checkpoint block.

---

## Part 9: Bicep replay

Folder: [`IaC/day-13-app-platform`](../../IaC/day-13-app-platform)

```
main.bicep                 subscription-scope orchestrator (creates rg-sc500-app-bicep-cc)
main.bicepparam            your values (no secrets)
modules/webapp.bicep       F1 Web App: HTTPS/TLS/FTPS/basic-auth off, MI, KV reference, Easy Auth (/health excluded), diagnostics
modules/kv-secret-reader.bicep   Key Vault Secrets User on ONE secret
modules/function.bicep     Flex Consumption Function, shared-key-disabled storage, MI host + deployment storage, Entra-only App Insights, Easy Auth
modules/logicapp.bicep     Consumption Logic App: IP-restricted trigger, sanitize, MI blob write, diagnostics
modules/network.bicep      dedicated VNet + snet-appgw with Microsoft.Web service endpoint (only when deployWaf=true)
modules/waf.bicep          WAF policy (DRS 2.2 + Bot Manager 1.1, 2 custom rules, notes exclusion) + App Gateway WAF_v2 + resource-specific logs
modules/containerapp.bicep ACR (admin off) + UAMI AcrPull + consumption environment + app (only when deployContainerPlatform=true)
src/webapp, src/function   the same code used in the portal lab
```

It deploys into a **separate resource group** so it never overwrites your portal build, and teardown is a single command. The Web App goes to `appServiceLocation` (default **canadaeast**, because of the free-credit App Service quota). Everything else uses `location` (canadacentral).

### 9.1 Validate (free)
```bash
source ~/d13.env
cd ~/SC-500/IaC/day-13-app-platform
nano main.bicepparam   # fill apiClientId, keyVaultName, workspaceResourceId, your IP
az bicep build --file main.bicep
az deployment sub what-if -l $LOC -n d13-bicep -f main.bicep -p main.bicepparam
```

### 9.2 Deploy the free baseline (no WAF, no containers)
```bash
az deployment sub create -l $LOC -n d13-bicep -f main.bicep -p main.bicepparam
OUT=$(az deployment sub show -n d13-bicep --query properties.outputs -o json); echo $OUT | jq
```
Deploy code to the new apps with the same commands as 1.3 and 2.4, using the output names. Add the new Web App's outbound IPs to the Key Vault firewall if you want its reference to resolve.

> The Event Grid subscription is intentionally not in Bicep: Event Grid validates the endpoint when the subscription is created, so the function code must exist first. After deploying code:
> ```bash
> RGB=rg-sc500-app-bicep-cc; FN=$(echo $OUT | jq -r .functionAppName.value); STB=$(echo $OUT | jq -r .storageAccountName.value)
> az eventgrid system-topic create -g $RGB -n evgt-$STB --location $LOC --topic-type Microsoft.Storage.StorageAccounts --source $(az storage account show -g $RGB -n $STB --query id -o tsv)
> az eventgrid system-topic event-subscription create -g $RGB --system-topic-name evgt-$STB -n evgs-intake-to-func \
>   --endpoint-type azurefunction --endpoint $(az functionapp show -g $RGB -n $FN --query id -o tsv)/functions/intake_blob_created \
>   --included-event-types Microsoft.Storage.BlobCreated --subject-begins-with /blobServices/default/containers/intake/
> ```

### 9.3 Optional: WAF replay inside a 20-minute window (about US$0.20)
```bash
az deployment sub create -l $LOC -n d13-bicep-waf -f main.bicep -p main.bicepparam -p deployWaf=true wafMode=Prevention
AGW_IP=$(az deployment sub show -n d13-bicep-waf --query properties.outputs.wafPublicIp.value -o tsv)
# rerun the t() tests from 5.6 against $AGW_IP, then IMMEDIATELY:
az group delete -n rg-sc500-app-bicep-cc --yes --no-wait
```

### 9.4 Teardown
```bash
az group delete -n rg-sc500-app-bicep-cc --yes --no-wait
az group show -n rg-sc500-app-bicep-cc 2>/dev/null || echo "deleted"
```
Role assignments on the Day 10 secret are removed automatically when the identity is deleted. Check **Key Vault > secret > IAM** for an "Identity not found" entry and delete it.

---

## Part 10: Production notes for putting WAF in front of a real app

Use this as your checklist when you integrate WAF at work.

**Rollout: Detection, then Prevention**
1. Deploy in **Detection** with real traffic for **1–2 weeks**, longer if traffic is low or seasonal. Include every user journey: login, file upload, search, admin pages and API clients.
2. Run **Q3** daily. For each rule that fires on legitimate traffic, add the **narrowest exclusion**: a specific field and a specific rule ID. Use a rule group if needed, but never the whole rule set.
3. Switch to **Prevention**. Keep an eye on 403s with Q2 and alert on spikes.
4. Treat rule-set upgrades (for example DRS 2.1 → 2.2) like a code change: test in Detection on a staging policy first.

**Policy design**
- **Exclusions:** scope by field + rule (*per-rule exclusion*). Document each one with a ticket and a reason. Review them quarterly.
- **Custom rules:** IP allow-lists for admin paths, **geo-filtering** if you serve only some countries, **rate limiting** on login/OTP/search endpoints, and blocking known-bad user agents.
- **Per-site / per-URI policies:** attach a stricter policy to `/admin` or `/api` listeners or paths, and a lighter one to static content.
- **Body limits:** match them to your real upload sizes. Large file uploads usually need their own path rule and policy.
- **Bot Manager 1.1:** on by default; review "Bad bot" hits before blocking unknown bots.

**Architecture**
- **HTTPS everywhere:** HTTPS listener with a certificate from Key Vault (gateway user-assigned MI + Key Vault Secrets User), HTTP→HTTPS redirect rule, TLS policy `AppGwSslPolicy20220101S` or newer, HTTPS to the backend.
- **Preserve the host name:** use the same custom domain on App Gateway and App Service, so Easy Auth redirects, cookies and absolute links do not leak the `azurewebsites.net` name.
- **No bypass:** backend private endpoint (best), or access restriction to the gateway subnet, as in today's lab.
- **Availability:** availability zones, **minimum instance count ≥ 2** for production (each reserved instance = 10 capacity units billed), and an autoscale maximum sized to peak traffic.
- **DDoS:** DDoS IP Protection on the gateway's public IP for internet-facing production.
- **App Gateway vs Front Door:** App Gateway is regional, VNet-native and a good fit for a single-region app. Front Door is global edge with CDN, and needs **Premium** for managed rules. Many enterprises run Front Door WAF → private link → backend, or Front Door → App Gateway for multi-region.

**Operations and governance**
- **Logs:** resource-specific tables (`AGWFirewallLogs`, `AGWAccessLogs`) into the Sentinel workspace. Create analytics rules for blocked-request spikes, repeated hits from one IP, and the WAF being switched to Detection.
- **Azure Policy:** assign the built-ins *"Web Application Firewall (WAF) should be enabled for Application Gateway"* and *"…should use the specified mode for Application Gateway"* (Prevention) so nobody quietly turns it off.
- **IaC:** keep the WAF policy in Bicep (like `modules/waf.bicep`) and change exclusions through pull requests with `what-if` in CI. Optionally add PSRule for Azure to lint against the Well-Architected security rules.
- **Defense in depth:** WAF does not replace input validation, parameterized queries, output encoding or authentication in the app.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| Create fails: *Operation cannot be completed without additional quota... Current Limit (F1 App Service instances): 0* | Free/trial subscriptions often start with an App Service quota of 0 in a region | **Quotas > App Service >** region **Canada Central > F1 instances > New quota request** (limit 10; also B1 = 1). It is usually auto-approved in minutes. Otherwise create the plan and app in **Canada East** (still in Canada); App Gateway reaches it over its public hostname, so nothing else changes. |
| `az webapp deploy` sits at *Starting the site...* for minutes | F1 cold start: the container image is pulled and started on shared compute (often 3–5 min the first time) | Wait, then `curl -s -m 60 https://$APP_HOST/health`. If it still fails, enable container logging (`az webapp log config --docker-container-logging filesystem`) and run `az webapp log tail`. Check that Startup Command = `node server.js` and that the zip holds files, not a folder. |
| Reference stays `AccessToKeyVaultDenied` although every outbound IP is allowed | The platform resolves references from IPs outside the app's outbound list (ForbiddenByFirewall) | Confirm by setting the vault to `--default-action Allow` for 1 minute and refreshing. If it resolves, find the real caller IP in the KV AuditEvent logs (step 1.5 heads-up), add it, and set the vault back to Deny. The production fix is VNet integration + private endpoint. |
| `/health` suddenly returns 401 and the gateway backend goes Unhealthy | Editing the Microsoft provider in the portal rewrites authsettingsV2 and drops `excludedPaths` | Rerun `exclude_auth_paths $RG_APP $APP '["/health"]'` (step 1.7) after **any** portal edit to Authentication, then `az webapp restart` so Easy Auth reloads it |
| Key vault reference shows a red mark | Missing **Key Vault Secrets User**, the vault uses *access policies* instead of RBAC, or the firewall blocks the app's IPs | Check the secret's IAM, **Key Vault > Access configuration**, and the firewall IP list (1.5) |
| `get-access-token` error AADSTS65001 / consent | Azure CLI is not pre-authorized on the API | Step 0.4.3 |
| 401 even with a token | Audience or issuer mismatch (v1 token vs v2 issuer) | Step 0.4.4 (`requestedAccessTokenVersion: 2`); include both audiences in 1.6 |
| App Gateway backend **Unhealthy** | Probe hits `/` (401) or host-name override is off | Custom probe on `/health` with "pick host name from backend settings" (5.3) |
| 502 through the gateway after 5.5 | Service endpoint missing on `snet-appgw` | Add **Microsoft.Web** service endpoint to the subnet |
| No rows in `AGWFirewallLogs` | Logs take 5–15 minutes; or the destination table is AzureDiagnostics | Wait, or query `AzureDiagnostics \| where Category == "ApplicationGatewayFirewallLog"` |
| Function shows no invocations after 2.7 | A role is missing on storage, or `AzureWebJobsStorage` still holds a connection string | Recheck 2.3 roles and settings |
| Event subscription create fails "validation" | Function code not deployed, or Easy Auth is blocking the webhook | Deploy code first (2.4); run the `exclude_auth_paths` step in 2.5 |
| Logic App HTTP action 403 to storage | Role not yet propagated, or assigned to the wrong container | Wait 5 minutes; check IAM on `records` |

---

## Evidence checklist

Copy [`templates/evidence-log.md`](../../templates/evidence-log.md) to `labs/completed/day-13.md` and attach:

- [ ] Cost checkpoint at start and end, plus the App Gateway estimate from Review + create
- [ ] Web App general settings (HTTPS, TLS, FTP disabled, basic auth off)
- [ ] Key vault reference green status + `keyVaultReferenceResolved: true` (never the value)
- [ ] curl outputs: 401 / 200 / token 200 / 301
- [ ] Storage **Allow storage account key access: Disabled** + the AppTraces line after it
- [ ] Logic App sanitized blob (no email/notes), denied IP, old URL 401
- [ ] ACI vs ACA table + Container App deletion output
- [ ] WAF policy settings, backend health, Detection results (all 200) + Q1/Q2, Prevention results (403s) + Q2
- [ ] App Gateway and public IP deletion proof, with start and end times
- [ ] APIM design record
- [ ] Failure test matrix filled in

Redact tenant/subscription IDs, tokens, callback URLs and any still-active public IPs.

---

## Sources

- [Application Gateway pricing explained](https://learn.microsoft.com/azure/application-gateway/understanding-pricing) · [App Gateway pricing page](https://azure.microsoft.com/pricing/details/application-gateway/)
- [Front Door pricing tiers](https://learn.microsoft.com/azure/frontdoor/understanding-pricing)
- [WAF on Application Gateway: DRS/CRS rule groups](https://learn.microsoft.com/azure/web-application-firewall/ag/application-gateway-crs-rulegroups-rules) · [Upgrade rule set version](https://learn.microsoft.com/azure/web-application-firewall/ag/upgrade-ruleset-version)
- [WAF exclusion lists](https://learn.microsoft.com/azure/web-application-firewall/ag/application-gateway-waf-configuration) · [WAF custom rules](https://learn.microsoft.com/azure/web-application-firewall/ag/custom-waf-rules-overview) · [Rate limiting](https://learn.microsoft.com/azure/web-application-firewall/ag/rate-limiting-overview)
- [AGWFirewallLogs](https://learn.microsoft.com/azure/azure-monitor/reference/tables/agwfirewalllogs) · [AGWAccessLogs](https://learn.microsoft.com/azure/azure-monitor/reference/tables/agwaccesslogs)
- [App Service security](https://learn.microsoft.com/azure/app-service/overview-security) · [App Service authentication](https://learn.microsoft.com/azure/app-service/overview-authentication-authorization) · [Key Vault references](https://learn.microsoft.com/azure/app-service/app-service-key-vault-references) · [Access restrictions](https://learn.microsoft.com/azure/app-service/app-service-ip-restrictions)
- [Flex Consumption how-to](https://learn.microsoft.com/azure/azure-functions/flex-consumption-how-to) · [Functions security](https://learn.microsoft.com/azure/azure-functions/security-concepts) · [Identity-based connections](https://learn.microsoft.com/azure/azure-functions/functions-reference#connecting-to-host-storage-with-an-identity)
- [Secure Logic Apps](https://learn.microsoft.com/azure/logic-apps/logic-apps-securing-a-logic-app)
- [Container Apps ingress](https://learn.microsoft.com/azure/container-apps/ingress-overview) · [Container Apps managed identity image pull](https://learn.microsoft.com/azure/container-apps/managed-identity-image-pull)
- [APIM validate-azure-ad-token](https://learn.microsoft.com/azure/api-management/validate-azure-ad-token-policy) · [APIM authentication-managed-identity](https://learn.microsoft.com/azure/api-management/authentication-managed-identity-policy)
