# Day 25 Guided Lab: AI gateway with Azure API Management

> Companion to [`labs/day-25-ai-gateway.md`](../day-25-ai-gateway.md). Implements the APIM design from [Day 13 Part 6](day-13-guided.md#part-6-apim-backend-protection-design-for-day-25) in front of the Day 21 Foundry deployment.
> Checked against Microsoft Learn and the Azure Retail Prices API on **2026-12-05**. The AI gateway landscape changed in late 2026; read [Part 1](#part-1-what-changed-and-why-apim-basic-v2) before you start.

| | |
|---|---|
| **Time** | About 2.5 hours, including an **APIM window of 3 hours or less** |
| **Region** | East US 2 (same region as the Foundry resource) |
| **Estimated cost** | **About US$0.70** if you delete APIM the same day (details in [Budget](#budget-and-cost-estimate)). Day cap in the plan: US$5. |
| **Biggest risk** | Leaving **APIM Basic v2** running. It bills **about US$0.21/hour (about US$5/day, US$150/month)** whether or not you call it. A forgotten week costs about US$35. Delete it in Part 12, and purge the soft-deleted instance. |

---

## Contents

0. [Prep (15 min)](#part-0-prep-15-min)
1. [What changed, and why APIM Basic v2](#part-1-what-changed-and-why-apim-basic-v2)
2. [Free prep: Content Safety resource (no clock yet)](#part-2-free-prep-content-safety-resource)
3. [Create APIM Basic v2 (start the clock)](#part-3-create-apim-basic-v2-start-the-clock)
4. [Import the Foundry model API (15 min)](#part-4-import-the-foundry-model-api-15-min)
5. [Backend identity: least-privilege roles (10 min)](#part-5-backend-identity-least-privilege-roles-10-min)
6. [Content Safety backend (5 min)](#part-6-content-safety-backend-5-min)
7. [Gateway policy (15 min)](#part-7-gateway-policy-15-min)
8. [Diagnostics to Log Analytics (5 min)](#part-8-diagnostics-to-log-analytics-5-min)
9. [Tests: allowed, 401, size, content safety, 429, 403 (25 min)](#part-9-tests-25-min)
10. [Query the logs (10 min)](#part-10-query-the-logs-10-min)
11. [Direct vs gateway, and closing the bypass (15 min)](#part-11-direct-vs-gateway-and-closing-the-bypass-15-min)
12. [Delete APIM (stop the clock)](#part-12-delete-apim-stop-the-clock)
13. [Failure test matrix](#part-13-failure-test-matrix)
14. [Bicep replay](#part-14-bicep-replay)
15. [Production notes: WAF + APIM + Foundry at work](#part-15-production-notes-waf--apim--foundry-at-work)
16. [Troubleshooting](#troubleshooting), [evidence checklist](#evidence-checklist)

---

## Objective map

| Lab objective (from `day-25-ai-gateway.md`) | Where | Evidence |
|---|---|---|
| 1. Add a gateway / APIM Basic v2 instance | Part 3 (Foundry no longer creates APIM links, see Part 1) | Overview + pricing screenshot |
| 2. Confirm live pricing, free-request terms | Part 1, 3.1 | Price table, Review + create estimate |
| 3. APIM system-assigned MI to Foundry, only the inference data-plane role | Part 5 | IAM: Cognitive Services OpenAI User |
| 4. Import/associate the model deployment | Part 4 | API + operation screenshot |
| 5. TPM limit, token quota, validate JWT, request size, Content Safety, diagnostics | Parts 6 to 8 | Policy XML, diagnostic setting |
| 6. Permitted request | 9.2 | 200 + token headers |
| 7. Exceed the rate limit → 429 | 9.5 | curl output |
| 8. Exceed the quota → 403 | 9.6 | curl output |
| 9. KQL on `ApiManagementGatewayLogs` | Part 10 | Query results |
| 10. Direct vs gateway; remove direct bypass | Part 11 | Comparison + design record |
| Critical distinction: standalone AI Gateway vs APIM; Consumption lacks token policies | Part 1 | Your notes |
| Delete APIM; Foundry association alone does not stop billing | Part 12 | Deletion + purge proof |

---

## Budget and cost estimate

Prices from the Azure Retail Prices API (East US 2, 2026-12-05):

| Option | Price | Token policies (`llm-token-limit`, `llm-content-safety`) | Verdict for this lab |
|---|---|---|---|
| APIM **Consumption** | per call, 1M free/month | **No** (not a supported tier) | Fails objective 5 |
| APIM **Developer** | about US$0.066/hour | Yes | Cheap, but classic tier: 30 to 45 minutes to create, no SLA |
| **APIM Basic v2** | **about US$0.205/hour** (calls included for this volume) | **Yes** | **Chosen**: creates in minutes, v2 platform, same policies as production |
| APIM Standard v2 | about US$0.959/hour | Yes | Adds VNet integration; not needed for the lab |
| Azure AI Gateway (standalone, GA 2026-11-28) | 10,000 requests/month free per gateway; paid billing from 2027-01-01 at about US$500/gateway/month | its own policy model | Option for later; see Part 1 |

| Item | Lab usage | Estimate |
|---|---|---:|
| APIM Basic v2 | 3-hour window (create, configure, test, delete) | US$0.62 |
| Content Safety **F0** (free: 5,000 text records/month) | about 30 records | US$0 |
| Model tokens through the gateway | about 30 calls, tiny | < US$0.02 |
| Gateway logs to `law-sc500-sec-cc` | < 5 MB | US$0 |
| **Total** | | **about US$0.70** |

**Rules for this lab**
1. Do Parts 0 to 2 first (free). Create APIM only when you are ready to keep going.
2. Write down the time you click **Create** on APIM. Set a timer for **2.5 hours**.
3. Take screenshots as you go; write up after deleting APIM in Part 12.

---

## Architecture you will build

```mermaid
flowchart LR
    C["Caller (Cloud Shell)<br/>Entra token for Pathfinder-Case-API<br/>scope Case.Read"] -->|"HTTPS"| APIM
    subgraph APIM["APIM Basic v2 apim-sc500-ai-SUFFIX (East US 2)"]
        P1["validate-azure-ad-token (401)"] --> P2["validate-content 16 KB"] --> P3["strip x-policy-id / api-key"] --> P4["llm-token-limit<br/>400 TPM (429), 1500/h quota (403)"] --> P5["llm-content-safety (403)"] --> P6["authentication-managed-identity"]
    end
    P5 -.->|"MI: Cognitive Services User"| CS["Content Safety F0<br/>cs-sc500-ai-SUFFIX"]
    P6 -->|"MI: Cognitive Services OpenAI User"| F["Foundry aif-sc500-case-SUFFIX<br/>gpt-41-mini + gr-case-agent-restricted<br/>keys disabled"]
    C -. "direct call (bypass) - closed in production by private endpoint + RBAC" .-> F
    APIM -.->|"GatewayLogs, GatewayLlmLogs"| LAW["law-sc500-sec-cc"]
```

---

## Part 0: Prep (15 min)

### 0.1 Cost checkpoint
Confirm Days 21 to 24 are inside budget and nothing unexpected is billing.

### 0.2 Reuse `Pathfinder-Case-API` (Day 4, prepared on Day 13)
The gateway accepts only Entra tokens for this API with scope `Case.Read`. Day 13 step 0.4 already pre-authorized **Azure CLI** on it and set `requestedAccessTokenVersion: 2`. Check it still works:
```bash
source ~/d21.env
cat > ~/d25.env <<'EOF'
export API_CLIENT_ID=CHANGE_ME     # Pathfinder-Case-API application (client) ID
export TENANT_ID=$(az account show --query tenantId -o tsv)
export APIM=apim-sc500-ai-$SUFFIX
export CS=cs-sc500-ai-$SUFFIX
export APIM_URL=https://$APIM.azure-api.net
EOF
nano ~/d25.env && source ~/d25.env
az account get-access-token --scope "api://$API_CLIENT_ID/Case.Read" --query expiresOn -o tsv
```
If this fails with `AADSTS65001` (consent), redo Day 13 step 0.4 (add Azure CLI `04b07795-8ddb-461a-bbee-02f9e1bf7b46` as an authorized client application for `Case.Read`).

### 0.3 Code
```bash
cd ~/SC-500 && git pull && cd IaC/day-21-ai-foundry
ls policies/ai-gateway-policy.xml scripts/gateway_test.sh
```

---

## Part 1: What changed, and why APIM Basic v2

- **Foundry no longer creates new APIM links.** The original lab step ("Foundry > Manage > AI Gateway > create Basic v2") was a preview flow. Microsoft Learn now says: *"You can no longer create new API Management links from Foundry."* Existing links stay visible, but policy and token-limit changes are made in APIM.
- **Azure AI Gateway became a standalone service** (GA on 2026-11-28, previously the "AI Gateway tier" of APIM). It has 10,000 free requests a month per gateway, and paid billing starts on 2027-01-01. It is the long-term product for model and MCP traffic. Its policy and portal experience differ from APIM, and Microsoft recommends keeping business APIs in APIM.
- **APIM Consumption** does not support `llm-token-limit` or `llm-content-safety`, so it cannot meet the objectives.
- **Decision for this lab:** **APIM Basic v2**, configured directly. It meets every objective, uses the same policy language as your Day 13 design and as most enterprise estates today, and costs about US$0.62 for the window. Write this as a short decision record, including *"Evaluate standalone Azure AI Gateway for new model/MCP traffic in 2027"* as a follow-up.

> **Critical distinction to record:** "AI gateway" in APIM is a **set of capabilities** (token limits, token metrics, content safety, semantic caching, load balancing across model backends) available in most APIM tiers. "Azure AI Gateway" is now a **separate product**. Associating either with Foundry does **not** block direct calls to the model. Only network isolation and RBAC do that (Part 11).

---

## Part 2: Free prep: Content Safety resource

`llm-content-safety` calls an Azure AI Content Safety resource. Use a separate **free F0** resource, so APIM's identity never needs broad rights on the Foundry resource.

**Portal: Content Safety > + Create**

| Setting | Value |
|---|---|
| RG / Region | `rg-sc500-ai-eus2` / East US 2 |
| Name | `cs-sc500-ai-<SUFFIX>` |
| Pricing tier | **Free F0** (only one F0 per subscription; use S0 if F0 is taken, it is pay per 1K records) |

**Review + create > Create.** Then turn off keys:
```bash
az resource update -g $RG_AI -n $CS --resource-type Microsoft.CognitiveServices/accounts --set properties.disableLocalAuth=true -o none
```

---

## Part 3: Create APIM Basic v2 (start the clock)

### 3.1 Create
**Portal: API Management services > + Create**

| Tab | Setting | Value |
|---|---|---|
| Basics | RG / Region | `rg-sc500-ai-eus2` / **East US 2** |
| | Resource name | `apim-sc500-ai-<SUFFIX>` |
| | Organization name / Administrator email | `NCES SC-500 lab` / your email |
| | Pricing tier | **Basic v2**, Units **1** |
| Monitor + secure | Log Analytics | Off here; Part 8 adds diagnostics with resource-specific tables |
| | Defender for APIs | Off (not in today's scope) |
| Managed identity | System assigned | **On** |
| Virtual network | | None (Basic v2 has no VNet integration; see Part 15) |

On **Review + create**, read and record the **price estimate**, then **Create** and **write down the time**. A v2 instance is usually ready in about 5 to 15 minutes.

### 3.2 Check
```bash
source ~/d21.env && source ~/d25.env
az apim show -g $RG_AI -n $APIM --query "{sku:sku.name, state:provisioningState, gateway:gatewayUrl, mi:identity.type}" -o table
```

---

## Part 4: Import the Foundry model API (15 min)

**APIM > APIs > APIs > + Add API > Create from Azure resource > Microsoft Foundry**

| Tab | Setting | Value |
|---|---|---|
| Select AI Service | Subscription / service | yours / `aif-sc500-case-<SUFFIX>` (select **deployments** to see `gpt-41-mini`) |
| Configure API | Display name | `case-agent-ai` |
| | Base path | `ai` |
| | Products | none |
| | **Client compatibility** | **Azure OpenAI** (deployment name in the path: `/ai/openai/deployments/gpt-41-mini/chat/completions`) |
| Manage token consumption | | **Skip** (Part 7 adds `llm-token-limit` with lab-specific values) |
| Apply semantic caching | | **Skip** (needs Azure Managed Redis) |
| AI content safety | | **Skip** (Part 6 and 7 configure it explicitly) |

**Review > Create.** The wizard creates the operations, a **backend** pointing at the Foundry endpoint, a `set-backend-service` policy, and backend authentication with APIM's **managed identity**.

Note two things from what it generated:
1. **APIs > case-agent-ai > Design > All operations > Inbound processing > `</>`**: copy the `backend-id` value in `<set-backend-service backend-id="…" />`.
2. **APIM > Backends > (that backend) > Authorization credentials**: does it say **Managed identity**? Note yes/no for Part 7.

**Settings tab of the API:** untick **Subscription required** > **Save**. Callers prove identity with an Entra token; a shared subscription key is not an identity.

---

## Part 5: Backend identity: least-privilege roles (10 min)

The lab asks for **only the required inference data-plane role**.

**Foundry resource > Access control (IAM) > Role assignments**, filter by the APIM name.
- If the wizard assigned **Cognitive Services User** (broad: every Cognitive Services data action), **remove** it.
- Add **Cognitive Services OpenAI User** (inference only: chat, completions, embeddings; cannot change deployments or read keys) for **Managed identity > API Management service > apim-sc500-ai-<SUFFIX>**.

**Content Safety resource `cs-sc500-ai-<SUFFIX>` > Access control (IAM) > + Add role assignment > Cognitive Services User >** APIM managed identity. (The `llm-content-safety` policy requires this role, and it is scoped to the free Content Safety resource only.)

```bash
APIM_MI=$(az apim show -g $RG_AI -n $APIM --query identity.principalId -o tsv)
az role assignment list --assignee $APIM_MI --all --query "[].{role:roleDefinitionName, scope:scope}" -o table
```
Expected: exactly two rows, **Cognitive Services OpenAI User** on the Foundry resource and **Cognitive Services User** on the Content Safety resource.

---

## Part 6: Content Safety backend (5 min)

**APIM > Backends > + Create new backend**

| Setting | Value |
|---|---|
| Name | `content-safety` |
| Type | Custom URL |
| Runtime URL | `https://cs-sc500-ai-<SUFFIX>.cognitiveservices.azure.com` |
| Authorization credentials | **Managed identity** > **System assigned**, Resource ID `https://cognitiveservices.azure.com` |

**Create.**

---

## Part 7: Gateway policy (15 min)

Generate the policy from the repo file with your values filled in:
```bash
cd ~/SC-500/IaC/day-21-ai-foundry
BACKEND_ID=<backend-id from Part 4>
sed -e "s/__TENANT_ID__/$TENANT_ID/" -e "s/__API_CLIENT_ID__/$API_CLIENT_ID/g" \
    -e "s/__BACKEND_ID__/$BACKEND_ID/" -e "s/__CS_BACKEND_ID__/content-safety/" \
    -e 's/&quot;/"/g' policies/ai-gateway-policy.xml > ~/d25-policy.xml
cat ~/d25-policy.xml
```
**APIs > case-agent-ai > All operations > Inbound processing > `</>` (policy code editor)**: select all, paste the content of `~/d25-policy.xml`, **Save**. If Part 4 showed the backend already authenticates with **Managed identity**, delete the `<authentication-managed-identity … />` line (the backend does it).

What each block does (ties back to the Day 13 design table):

| # | Policy | Lab objective | Result when violated |
|---|---|---|---|
| 1 | `validate-azure-ad-token`: audience `api://<API>` or `<API>`, scope `Case.Read` | Validate JWT / Entra caller identity | **401** |
| 2 | `validate-content max-size="16384"` | Request-size limit | **400/413** before any token is spent |
| 3 | `set-header x-policy-id / api-key delete` | Callers cannot downgrade the Day 22 guardrail or smuggle a key | header removed |
| 4 | `llm-token-limit` per token subject: **400 tokens/minute**, **1,500 tokens/hour** quota, prompt tokens estimated | TPM limit + total token quota | **429** (rate), **403** (quota) |
| 5 | `llm-content-safety` with `shield-prompt="true"`, harm threshold 4 | Azure AI Content Safety policy | **403** |
| 6 | `set-backend-service` + `authentication-managed-identity` | Backend identity, no keys | |

The limits are deliberately tiny so you can trip them in minutes. The counter key is the caller's token **subject**, so each user or app gets its own budget.

---

## Part 8: Diagnostics to Log Analytics (5 min)

1. **APIM > Monitoring > Diagnostic settings > + Add diagnostic setting**
   - Name `to-law-sc500-sec`
   - Logs: **Logs related to ApiManagement Gateway** and **Logs related to generative AI gateway** (or category group **allLogs**)
   - Destination: Log Analytics `law-sc500-sec-cc`, **Destination table: Resource specific** → tables `ApiManagementGatewayLogs` and `ApiManagementGatewayLlmLog`
   - **Save**
2. **APIs > case-agent-ai > Settings > Diagnostics logs > Azure Monitor**: **Enable**, sampling **100%**, **Always log errors** on, log client IP on. Leave request/response **body** logging **off** (prompts are case data in production). **Save**.

---

## Part 9: Tests (25 min)

[`scripts/gateway_test.sh`](../../IaC/day-21-ai-foundry/scripts/gateway_test.sh) wraps every test in curl and prints the status plus the token headers the policy returns (`x-remaining-tokens`, `x-remaining-quota-tokens`, `x-tokens-consumed`).
```bash
source ~/d21.env && source ~/d25.env
cd ~/SC-500/IaC/day-21-ai-foundry/scripts
```

### 9.1 Identity
```bash
bash gateway_test.sh auth
```
Expected: `no token -> 401`, `ARM token (wrong audience) -> 401`.

### 9.2 Permitted request
```bash
bash gateway_test.sh ok
```
Expected: **200**, a one-sentence reply, usage tokens, and the remaining-token headers. The request reached Foundry with APIM's managed identity; your token never went to Foundry.

### 9.3 Request size
```bash
bash gateway_test.sh size
```
Expected: **400** (or 413), "body size exceeds…". No tokens consumed.

### 9.4 Content safety
```bash
bash gateway_test.sh safety
```
Expected: harmful prompt **403** (blocked by `llm-content-safety`, body names the category), prompt attack **403** (`shield-prompt`). If either returns 200 and the model refuses, the request got past APIM and was handled by the Day 22 guardrail or agent rules: check the backend credentials in Part 6.

### 9.5 Rate limit (429)
```bash
bash gateway_test.sh rate
```
Each call asks for about 150 tokens; with 400 tokens per minute you should see **200, 200, then 429** with a `Retry-After` header. Wait 60 seconds before the next test.

### 9.6 Quota (403)
```bash
bash gateway_test.sh quota
```
Calls every 30 seconds (below the rate limit) until the **1,500-token hourly quota** is spent, then **403** with a quota message. About 4 to 6 minutes. The quota resets at the top of the UTC hour, so if you start at :58, wait a few minutes first.

> Two different 403s now exist: **content safety** and **quota**. Tell them apart by the response body and by `ApiManagementGatewayLogs` (Part 10). In production, use `on-error` to return distinct problem-details bodies.

**Screenshot now:** policy editor, all test outputs.

---

## Part 10: Query the logs (10 min)

Logs arrive in 5 to 10 minutes. In **law-sc500-sec-cc > Logs**:

**Q1: the lab query**
```kusto
ApiManagementGatewayLogs
| where TimeGenerated > ago(1h)
| project TimeGenerated, OperationName, ApiId, ResponseCode, BackendResponseCode, TotalTime, CallerIpAddress, LastErrorReason, LastErrorSource
| order by TimeGenerated desc
```
Expected: 401s with `LastErrorSource` = validate-azure-ad-token, 429 from llm-token-limit, 403s from llm-token-limit and llm-content-safety, 200s with a `BackendResponseCode` of 200. Blocked requests have **no** backend response: they never reached Foundry.

**Q2: tokens per caller (generative AI gateway log)**
```kusto
ApiManagementGatewayLlmLog
| where TimeGenerated > ago(1h)
| summarize Requests = dcount(CorrelationId), PromptTokens = sum(PromptTokens), CompletionTokens = sum(CompletionTokens), TotalTokens = sum(TotalTokens) by DeploymentName, ModelName
```
If the table is empty, check that the **generative AI gateway** log category is selected (Part 8). Column names can vary by release; run `ApiManagementGatewayLlmLog | take 5` to see them.

**Q3: outcomes summary**
```kusto
ApiManagementGatewayLogs
| where TimeGenerated > ago(1h)
| summarize Count = count() by ResponseCode, LastErrorSource
| order by Count desc
```

---

## Part 11: Direct vs gateway, and closing the bypass (15 min)

### 11.1 Compare
| | Direct to Foundry | Through APIM |
|---|---|---|
| Who authenticates to Foundry | The caller (needs Foundry User or OpenAI User) | APIM's managed identity only |
| Token limits per caller | No (only the deployment's 10K TPM) | Yes (429/403 per subject) |
| Content safety before the model | Only the Foundry guardrail | APIM Content Safety **and** the Foundry guardrail |
| Callers can choose `x-policy-id` | Yes | Stripped |
| Central logs per caller | Metadata only | Per-request gateway + token logs |

### 11.2 Prove an application identity needs no Foundry role
`alex.counsellor` (Day 2) has **no** role on the Foundry resource. In Cloud Shell:
```bash
az login --use-device-code --allow-no-subscriptions     # sign in as alex.counsellor in an InPrivate window
ALEX_GW=$(az account get-access-token --scope "api://$API_CLIENT_ID/Case.Read" --query accessToken -o tsv)
ALEX_AI=$(az account get-access-token --resource https://cognitiveservices.azure.com --query accessToken -o tsv)
B='{"messages":[{"role":"user","content":"What is transit support?"}],"max_tokens":40}'
curl -s -o /dev/null -w "alex direct to Foundry -> %{http_code}\n" -X POST "https://$AIF.openai.azure.com/openai/deployments/$MODEL_DEPLOYMENT/chat/completions?api-version=2024-10-21" -H "Authorization: Bearer $ALEX_AI" -H "Content-Type: application/json" -d "$B"
curl -s -o /dev/null -w "alex through APIM      -> %{http_code}\n" -X POST "$APIM_URL/ai/openai/deployments/$MODEL_DEPLOYMENT/chat/completions?api-version=2024-10-21" -H "Authorization: Bearer $ALEX_GW" -H "Content-Type: application/json" -d "$B"
az logout; az login     # back to your admin account (or reopen Cloud Shell)
```
Expected: direct **401/403** (`PermissionDenied`), through APIM **200**. Apps get the gateway, not the model.

### 11.3 Close the bypass (design record, no deployment)
Associating a gateway does not block direct calls. Production design:
1. **Foundry public network access: Disabled**, private endpoint in the app/hub VNet (Day 21 Part 7).
2. APIM reaches Foundry privately: **Standard v2 with VNet integration** (outbound) or **Premium v2** with VNet injection; Basic v2 cannot.
3. **No human or app identity** holds Foundry User / OpenAI User in production except APIM's managed identity and the platform team through PIM.
4. Azure Policy: deny AI Services accounts with public network access and with local auth enabled.
5. Callers reach APIM through **Application Gateway WAF** (Day 13) or APIM internal mode, never directly from the internet.

---

## Part 12: Delete APIM (stop the clock)

```bash
source ~/d21.env && source ~/d25.env
az apim delete -g $RG_AI -n $APIM --yes
az apim deletedservice list -o table                         # v2 instances are soft-deleted for 48 hours
az apim deletedservice purge --service-name $APIM --location $LOC
az apim list -g $RG_AI -o table                              # expect empty
date -u                                                      # end of the billed window
```
**Removing a Foundry association (where one exists) does not stop APIM billing; only deleting the APIM instance does.** Keep the Content Safety F0 resource (free) and the policy file. You can rebuild the gateway in about 10 minutes with the Bicep replay if Day 30's capstone needs it.

Also remove the now-orphaned role assignment: **Foundry resource > IAM**, delete any "Identity not found" entries.

---

## Part 13: Failure test matrix

| # | Test | Expected | Actual |
|---|---|---|---|
| 1 | No token | 401 | |
| 2 | Token for the wrong audience (ARM) | 401 | |
| 3 | Valid Case.Read token | 200 + token headers | |
| 4 | 20 KB prompt | 400/413, no backend call | |
| 5 | Harmful prompt | 403 content safety | |
| 6 | Prompt attack | 403 shield-prompt | |
| 7 | Burst over 400 TPM | 429 + Retry-After | |
| 8 | Hourly quota exhausted | 403 quota | |
| 9 | APIM identity roles | exactly OpenAI User (Foundry) + Cognitive Services User (Content Safety) | |
| 10 | Caller without Foundry role, direct vs APIM | direct 401/403, APIM 200 | |
| 11 | Blocked requests never reach the backend | empty `BackendResponseCode` in Q1 | |
| 12 | APIM deleted and purged | `az apim list` empty, not in deleted list | |

---

## Part 14: Bicep replay

The gateway is a switch in the Day 21 folder ([`IaC/day-21-ai-foundry`](../../IaC/day-21-ai-foundry)):

```
modules/apim.bicep               APIM Basic v2 (system MI) + Content Safety F0 + roles (OpenAI User on Foundry,
                                 Cognitive Services User on Content Safety) + backends + API 'case-agent-ai' (path ai)
                                 + chat completions operation + API policy + Azure Monitor logger/diagnostics
                                 + diagnostic setting (resource-specific tables)
policies/ai-gateway-policy.xml   the same policy used in the portal (placeholders filled by Bicep)
scripts/gateway_test.sh          the Part 9 tests
```
Switches: `deployApim` (default **false**, costs money) and `enableContentSafetyPolicy` (default false). The second exists because APIM's ARM schema does not yet accept managed-identity credentials on a backend, so the `content-safety` backend's credentials are a portal step (Part 6). Bicep strips the `llm-content-safety` block until you enable it.

### 14.1 Validate (free)
```bash
source ~/d21.env && source ~/d25.env
cd ~/SC-500/IaC/day-21-ai-foundry
nano main.bicepparam      # apimPublisherEmail, apiClientId (deployApim stays false for what-if of the base)
az bicep build --file main.bicep
az deployment sub what-if -l $LOC -n d25-bicep -f main.bicep -p main.bicepparam -p deployApim=true
```

### 14.2 Deploy inside a 30-minute window (about US$0.10)
```bash
az deployment sub create -l $LOC -n d25-bicep -f main.bicep -p main.bicepparam -p deployApim=true
OUT=$(az deployment sub show -n d25-bicep --query properties.outputs -o json); echo $OUT | jq .apimChatUrl
export APIM_URL=$(echo $OUT | jq -r .apimChatUrl.value | sed 's#/ai/openai.*##')
export AIF=$(echo $OUT | jq -r .accountName.value)
bash scripts/gateway_test.sh auth && bash scripts/gateway_test.sh ok && bash scripts/gateway_test.sh rate
```
Optional content safety: portal **Backends > content-safety > Authorization credentials > Managed identity** (Part 6), then redeploy with `-p deployApim=true enableContentSafetyPolicy=true` and run `gateway_test.sh safety`.

### 14.3 Teardown
```bash
APIM_B=$(az apim list -g rg-sc500-ai-bicep-eus2 --query [0].name -o tsv)
az apim delete -g rg-sc500-ai-bicep-eus2 -n $APIM_B --yes && az apim deletedservice purge --service-name $APIM_B --location $LOC
# keep the rest of the Bicep RG only if you still need it; otherwise Day 21 10.3 removes everything
source ~/d21.env && source ~/d25.env   # restore portal-build variables
```

---

## Part 15: Production notes: WAF + APIM + Foundry at work

This is the pattern for the solution you are building at work, combining Day 13 and today.

**Layering**
```
Internet -> Front Door / Application Gateway WAF (OWASP DRS, bot, geo, rate limit)
         -> APIM (internal or private; Entra JWT, per-app token limits, content safety, schema, logging)
         -> Foundry / Azure OpenAI via private endpoint (keys disabled, APIM MI = OpenAI User only)
```
- **WAF** handles generic web attacks and volumetric abuse before anything is parsed as an AI request. Its body-size limit and APIM's `validate-content` should agree.
- **APIM** decides *who* may call *which model* and *how many tokens*. Key token limits by app (`appid`/`azp` claim) or user (`oid`), not IP.
- **Foundry guardrails** stay on. APIM content safety is an extra outer layer, not a replacement.

**Tier and network**
- **Standard v2** with VNet integration (outbound to private Foundry) or **Premium v2** with VNet injection for fully private gateways. Basic v2 is for dev/test only (no VNet, lower SLA).
- APIM managed identity + **Cognitive Services OpenAI User** on each model backend. Use **backend pools** with priority/weight to fail over between regions or deployments, and **circuit breakers** on 429.

**Policy hygiene**
- Keep policy XML in Git, deploy with Bicep/APIOps, and run the Part 9 tests in CI against a non-production gateway.
- Strip `x-policy-id`, `api-key` and internal headers; return problem-details bodies from `on-error` so 403-quota and 403-safety are distinguishable to clients.
- `llm-emit-token-metric` to Application Insights for chargeback dashboards by app/team.
- Semantic caching only for non-personal, repeatable prompts; never cache case data.

**Logging and detection**
- Resource-specific gateway logs to the Sentinel workspace; alert on 401 spikes (credential stuffing), 403-safety spikes (attack campaigns) and token-quota exhaustion (abuse or runaway agents).
- Leave body logging off for personal data, or mask it.
- Turn on **Defender for APIs** in production to inventory and protect the API surface.

**Governance**
- Azure Policy: deny AI Services with public access or local auth; require diagnostic settings on APIM.
- Watch the standalone **Azure AI Gateway** for new model/MCP traffic; it adds cost budgets per team/agent and multi-provider routing.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| 401 with a valid-looking token | Audience mismatch (v1 vs v2 token) or missing `Case.Read` | Both audiences are in the policy; decode the token at jwt.ms and check `aud` and `scp` |
| `AADSTS65001` getting a token | Azure CLI not pre-authorized on the API | Day 13 step 0.4 |
| 500 from APIM, backend 401 | APIM MI lacks OpenAI User, or role not propagated | Part 5; wait 5 to 10 minutes |
| 403 on every call | Content Safety backend without MI credentials, or MI lacks Cognitive Services User on `cs-…` | Part 6 and Part 5 |
| No 429 during `rate` | Calls too small or spaced out | Run `rate` again immediately; check `x-remaining-tokens` dropping |
| 403 appears before expected | Quota already partly used this UTC hour | Expected; check `x-remaining-quota-tokens` |
| `ApiManagementGatewayLogs` empty | Diagnostic setting missing or API-level Azure Monitor logging off | Part 8 both steps; wait 10 minutes |
| `az apim delete` fine but name unavailable later | Soft-deleted instance | `az apim deletedservice purge` |
| Bicep: content safety calls fail | Backend credentials not set (ARM gap) | Portal Part 6, then `enableContentSafetyPolicy=true` |

---

## Evidence checklist

Copy [`templates/evidence-log.md`](../../templates/evidence-log.md) to `labs/completed/day-25.md` and attach:

- [ ] Cost checkpoint at start and end, APIM price estimate, start and end times
- [ ] Decision record: APIM Basic v2 vs Foundry link vs standalone AI Gateway vs Consumption (Part 1)
- [ ] APIM overview, imported API and operation
- [ ] MI role assignments (exactly two)
- [ ] Policy XML (with tenant and client IDs redacted)
- [ ] Diagnostic setting
- [ ] Test outputs: 401, 200, 400/413, 403 safety, 429, 403 quota
- [ ] KQL Q1 to Q3 results
- [ ] Direct vs APIM comparison (alex) and the bypass design record
- [ ] APIM deletion and purge proof
- [ ] Failure test matrix

---

## Sources

- [Configure AI gateways in Foundry](https://learn.microsoft.com/azure/foundry/configuration/enable-ai-api-management-gateway-portal) · [Azure AI Gateway GA (InfoQ, 2026-11-28)](https://infoq.com/news/2026/11/azure-ai-gateway-ga/)
- [AI gateway capabilities in APIM](https://learn.microsoft.com/azure/api-management/genai-gateway-capabilities) · [Import a Microsoft Foundry API](https://learn.microsoft.com/azure/api-management/azure-ai-foundry-api)
- [llm-token-limit](https://learn.microsoft.com/azure/api-management/llm-token-limit-policy) · [llm-content-safety](https://learn.microsoft.com/azure/api-management/llm-content-safety-policy) · [validate-azure-ad-token](https://learn.microsoft.com/azure/api-management/validate-azure-ad-token-policy) · [authentication-managed-identity](https://learn.microsoft.com/azure/api-management/authentication-managed-identity-policy)
- [APIM pricing](https://azure.microsoft.com/pricing/details/api-management/) · [APIM policy reference](https://learn.microsoft.com/azure/api-management/api-management-policies)
