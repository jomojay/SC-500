# SC-500 high-yield cheat sheet

Checked against Microsoft Learn on 2026-12-13. Items marked **(unverified)** are from memory or third-party sources and weren't confirmed on a current Learn page.

How to read it: every table's left column is the scenario or constraint the question gives you; the right column is the answer. Cover the right column and quiz yourself.

---

## 0. Renamed products and dates that matter

### Renamed (exam items may use either name)

| Old name | Current name |
|---|---|
| Azure AI Foundry / Azure AI Studio | Microsoft Foundry |
| Azure AI User / Azure AI Project Manager / Azure AI Account Owner / Azure AI Owner | Foundry User / Foundry Project Manager / Foundry Account Owner / Foundry Owner (role IDs unchanged). New: Foundry Agent Consumer |
| Content filters (Azure OpenAI) | Guardrails and controls (Foundry) |
| Azure AD | Microsoft Entra ID |
| Azure AD Application Proxy connector | Microsoft Entra private network connector |
| Guest Configuration | Azure Machine Configuration |
| Threat protection for AI workloads | Defender for AI Services |
| Microsoft Defender for Cloud "Data security dashboard" | Data and AI security dashboard |
| Purview "AI Hub" → "DSPM for AI" | DSPM for AI (classic); new unified **DSPM** under Solutions > DSPM |
| Microsoft Copilot for Security | Microsoft Security Copilot |
| NSG flow logs | VNet flow logs (no new NSG flow logs since 2025-06-30; NSG flow logs retire 2027-09-30) **(dates unverified this week)** |
| Entra Agent Registry / collections | Agent Registry in Microsoft 365 admin center (Agent 365) |

### Dates

| Date | What |
|---|---|
| 2025-10-01 | Mandatory Azure MFA phase 2: create/update/delete via Azure CLI, PowerShell, REST/ARM, SDK, IaC needs MFA for **user** identities. Managed identities and service principals aren't affected. Postponement was possible to 2026-07-01. |
| 2025-11-18 | Security Copilot inclusion for Microsoft 365 E5 began rolling out (E5 and E7). |
| 2026-12-23 | Copilot Studio onboarding through the old Defender experience retires; blocking rules must be re-created under Settings > Security for AI > Policies & rules, or agents fall back to audit. |
| 2027-02-27 | Key Vault control-plane API versions before 2026-02-01 retire. 2026-02-01 makes **Azure RBAC the default** for new vaults. |
| 2027-03-31 | Microsoft Sentinel no longer supported in the Azure portal; Defender portal only. |
| 2027-04-30 | Groundedness detection in Azure OpenAI retires. |
| 2028-09-15 | Azure Disk Encryption (ADE) retires. After it, ADE disks fail to unlock on reboot. Migrate to **encryption at host**. |

---

## 1. Manage identity, access, and governance (20-25%)

### Entra ID access

| Scenario | Answer |
|---|---|
| Admins should hold a role only when needed, with approval and MFA | **PIM** eligible assignment; role settings: require MFA (or auth strength), justification, ticket, approval, max activation duration (default 8 h, up to 24 h) |
| Just-in-time membership of a group that grants many roles/app access | **PIM for Groups** |
| Recertify who still needs a role | **Access reviews** (Entra ID Governance / P2) |
| License for PIM, risk-based CA, Identity Protection | **Entra ID P2** (or ID Governance). Plain CA needs **P1** |
| Test a CA policy without impact | **Report-only** mode + **What If** tool + sign-in logs |
| Security defaults on and you need CA | Turn security defaults **off**; they can't coexist with CA |
| Phishing-resistant MFA for admins | CA grant **Require authentication strength** = Phishing-resistant MFA (FIDO2/passkey, Windows Hello for Business, certificate-based auth) |
| Bootstrap passwordless for a new user with no methods | **Temporary Access Pass** (TAP) |
| Force reauth every 4 hours to an admin portal | CA **session control**: sign-in frequency |
| Revoke access within minutes when a user is disabled | **Continuous Access Evaluation** (CAE) |
| Break-glass accounts | Exclude from CA, cloud-only, FIDO2/passkey or certificate (must still satisfy mandatory Azure MFA), monitored with alerts |

### Apps, consent and workload identities

| Concept | Key fact |
|---|---|
| App registration (application object) | Global definition in the home tenant |
| Enterprise application (service principal) | Per-tenant instance; where you set assignment required, users, SSO, consent grants |
| Delegated permission | App acts **as the signed-in user**; effective access = intersection of app permission and user's rights |
| Application permission | App acts **as itself**, no user; **always needs admin consent** |
| Stop users consenting to risky apps | User consent settings: "Allow user consent for apps from verified publishers, for selected permissions" (low-impact) or "Do not allow" |
| Users need a way to ask for an app | **Admin consent workflow** (designated reviewers) |
| Revoke an existing grant | Enterprise app > Permissions > review/revoke, or remove `oauth2PermissionGrant` / app role assignment via Graph |
| Only assigned users may sign in | Enterprise app > Properties > **Assignment required = Yes** |
| Credential order of preference | Managed identity > **federated identity credential** (workload identity federation, no secret) > certificate > client secret |
| GitHub Actions deploys to Azure without a secret | Federated credential on app registration or user-assigned MI (OIDC) |

### Managed identities

| Need | Choose |
|---|---|
| One resource, identity dies with the resource | **System-assigned** |
| Same identity across many resources, pre-provisioned RBAC, survives redeploy, used by AKS workload identity | **User-assigned** |
| Grant MI access to Key Vault secrets (RBAC vault) | Role **Key Vault Secrets User** at vault or secret scope |

### Key Vault

| Fact | Value |
|---|---|
| SKUs | **Standard** (software keys), **Premium** (adds HSM-backed keys). **Managed HSM** = single-tenant, FIPS 140-3 Level 3 pool, own local RBAC |
| Permission model | **Azure RBAC** (recommended; default for new vaults with API 2026-02-01 and in the portal) or legacy **access policies** |
| Access-policy risk | Anyone with Contributor on the vault can edit access policies and grant themselves data access. RBAC fixes this. |
| RBAC data roles | Key Vault Administrator; Key Vault Purge Operator; Secrets Officer / **Secrets User** (read secret value); Crypto Officer / **Crypto User**; **Crypto Service Encryption User** (wrap/unwrap for CMK: Storage, SQL TDE, disks); Certificates Officer; Key Vault Reader (metadata only, no values); Key Vault Data Access Administrator (assign KV data roles only) |
| Soft delete | Always on; retention 7-90 days (default 90). Deleted vault name is reserved until purge |
| Purge protection | Optional but **irreversible once enabled**. Required for CMK scenarios (Storage, SQL TDE, disk encryption sets) |
| Firewall | Selected networks + **"Allow trusted Microsoft services to bypass"**; or disable public access + private endpoint (`privatelink.vaultcore.azure.net`) |
| Rotation | Key **rotation policy** (auto-rotate, notify before expiry); secrets: Event Grid `SecretNearExpiry` → Function/Logic App |
| Logging | Diagnostic setting `AuditEvent` → Log Analytics |
| Defender for Key Vault | Plan **per key vault** (fixed price), alerts on unusual access (Tor, anomalous volume, unusual app) |
| Secrets in code/VMs/deployments | **Defender CSPM** agentless secrets scanning (VMs, cloud deployments, code repos via DevOps security); results in recommendations and attack paths |

### Governance

| Scenario | Answer |
|---|---|
| Block creation of non-compliant resources | Policy effect **Deny** |
| Block deletion of a resource type but allow edits | **DenyAction** |
| Add/replace a tag or property on create/update and remediate existing | **Modify** (needs managed identity + role for remediation task) |
| Deploy a missing companion resource (diagnostic setting, extension) | **DeployIfNotExists** (managed identity + remediation task for existing) |
| Report missing related resource only | **AuditIfNotExists** |
| Group many policies, assign once | **Initiative** (policy set) |
| A resource is exempt for a reason | **Exemption** (category Waiver or Mitigated, optional expiry) |
| Evaluate now | `az policy state trigger-scan`; standard cycle every 24 h; also on create/update |
| Prevent accidental delete | Lock **CanNotDelete** (still allows modify) |
| Freeze configuration | Lock **ReadOnly**: blocks all writes, and also some **POST** operations (e.g. listing storage keys), which can break the portal |
| Who can create/delete locks | `Microsoft.Authorization/locks/*`: **Owner** or **User Access Administrator** |
| Who can assign Azure roles | Owner, User Access Administrator, **Role Based Access Control Administrator** (can be constrained with conditions) |
| Custom Azure role | JSON with `Actions`, `NotActions`, `DataActions`, `NotDataActions`, `AssignableScopes` |
| Custom Entra role | Needs **P1**; supports a limited set of directory permissions (e.g. app registrations, enterprise apps); scope tenant or single app |
| Find overprivileged access | Defender CSPM recommendations / permissions insights, access reviews, Azure RBAC "Access control (IAM) > Check access"; remove Owner where Contributor + scoped data role suffices |
| Regulatory compliance dashboard | Defender for Cloud. **MCSB** is free; adding other standards (ISO 27001, PCI DSS, NIST, Canada Federal PBMM…) needs a paid plan: any plan **except Servers Plan 1 or APIs Plan 1** (Defender CSPM is the usual answer) |

### Azure Backup security

| Feature | Fact |
|---|---|
| Soft delete | On by default, 14 days; enhanced soft delete can be **always-on** (irreversible) and 14-180 days |
| Immutable vault | Blocks operations that could lose recovery points; **locked** state is irreversible |
| Multi-user authorization (MUA) | **Resource Guard** in a **different subscription/tenant**, owned by a security admin; protects critical ops (disable soft delete, reduce retention, stop protection) |
| Encryption | CMK with Key Vault; infrastructure (double) encryption |
| Network | Private endpoints for Recovery Services vault |
| Least privilege | Backup Operator (no delete), Backup Reader |

### IaC

| Scenario | Answer |
|---|---|
| Preview the change before deploy | `az deployment group what-if` |
| Prevent manual edit/delete of resources a deployment manages | **Deployment stacks** with `denySettingsMode` (denyDelete / denyWriteAndDelete) |
| Scan Bicep/ARM/Terraform for misconfig in pipeline | Defender for Cloud **DevOps security** (Microsoft Security DevOps: Template Analyzer, Checkov, Trivy) |
| Policy as code | Store definitions/assignments in Git, deploy via Bicep/pipeline |

---

## 2. Secure storage, databases, and networking (25-30%)

### Storage

| Scenario | Answer |
|---|---|
| Delegated access backed by Entra credentials, best SAS | **User delegation SAS** (signed with a user delegation key from Entra; max 7 days) |
| Revoke a SAS you already handed out | Use a **stored access policy** (service SAS only; max **5** per container/share/queue/table); delete/change it. Otherwise rotate the account key |
| Force Entra-only data access | `AllowSharedKeyAccess = false` (also kills account SAS and service SAS; user delegation SAS still works) |
| Block anonymous blob reads | `allowBlobPublicAccess = false` |
| Transport | Secure transfer required, minimum TLS **1.2** |
| Write-once compliance | **Immutable storage**: time-based retention or legal hold (version-level or container-level) |
| Protect from accidental delete | Blob soft delete, container soft delete, versioning, point-in-time restore |
| Allow only one VNet subnet over public endpoint | Storage firewall + **service endpoint** (`Microsoft.Storage`) virtual network rule |
| Allow a specific Azure resource instance (e.g. a Synapse workspace) | **Resource instance rule** |
| Let Azure Backup / Event Grid etc. through | "Allow trusted Azure services" exception |
| Private IP for storage | **Private endpoint** per sub-resource (blob, file, dfs…) + `privatelink.blob.core.windows.net` |
| Azure Files with hybrid users and no DC line-of-sight | **Microsoft Entra Kerberos** for hybrid identities; share-level RBAC (Storage File Data SMB Share Reader/Contributor/Elevated Contributor) + NTFS ACLs |
| Data-plane roles | Storage Blob Data Reader / Contributor / Owner (Owner can set POSIX ACLs on ADLS Gen2). Contributor (management) does **not** read data via Entra |
| Defender for Storage | Per-storage-account pricing; **activity monitoring**, **sensitive data threat detection** (no extra cost), **malware scanning** on upload and on demand (per GB; default cap 10,000 GB/month per account; alerts at 75%); Event Grid to automate quarantine; can override/exclude per account |

### Azure SQL

| Scenario | Answer |
|---|---|
| No SQL logins at all | **Microsoft Entra-only authentication** (set an Entra admin first) |
| Encrypt at rest with your key | **TDE** with customer-managed key (TDE protector in Key Vault; vault needs soft delete + **purge protection**; server identity needs wrap/unwrap, e.g. Key Vault Crypto Service Encryption User) |
| DBAs must never see plaintext of a column | **Always Encrypted** (client-side; deterministic allows equality/joins, randomized is stronger; secure enclaves allow richer queries) |
| Hide part of a value from app users, cosmetic only | **Dynamic data masking** (not encryption) |
| Users see only their rows | **Row-level security** |
| Tamper-evidence for records | **Ledger** tables |
| Audit destinations | Storage account, Log Analytics, Event Hubs. **Server-level** audit applies to all DBs; DB-level adds to it |
| SQL Managed Instance auditing | `CREATE SERVER AUDIT ... TO URL` (storage) or `TO EXTERNAL_MONITOR` with diagnostic settings to Log Analytics / Event Hubs |
| "Allow Azure services and resources to access this server" | Firewall rule 0.0.0.0, allows **any** Azure tenant's resources; avoid |
| Private only | Deny public network access + private endpoint (`privatelink.database.windows.net`) |
| Restrict exfiltration | Outbound firewall rules (SQL Database) |
| Defender for Databases | Bundle: Azure SQL Databases, SQL servers on machines, open-source relational (PostgreSQL, MySQL), Cosmos DB. Vulnerability assessment **express configuration** (no storage account) + Advanced Threat Protection (SQL injection, anomalous login) |

### NSG and ASG

| Fact | Value |
|---|---|
| Priority | 100-4096, **lower number wins**, first match stops |
| Default inbound | 65000 AllowVnetInBound, 65001 AllowAzureLoadBalancerInBound, 65500 DenyAllInBound |
| Default outbound | 65000 AllowVnetOutBound, 65001 AllowInternetOutBound, 65500 DenyAllOutBound |
| Subnet + NIC NSG | **Inbound**: subnet NSG then NIC NSG. **Outbound**: NIC NSG then subnet NSG. Traffic must be allowed by both |
| ASG | Group NICs by role, use as source/destination. All NICs and ASGs in a rule must be in the **same VNet** |
| Service tags | `Internet`, `VirtualNetwork`, `AzureLoadBalancer`, `Storage.CanadaCentral`, `AzureFrontDoor.Backend`, etc. |
| Augmented rules | Multiple IPs/ports/tags in one rule |

### Azure Virtual Network Manager (AVNM)

| Fact | Value |
|---|---|
| Security admin rules | Evaluated **before** NSGs |
| Actions | **Allow** (then NSG evaluates), **Always Allow** (skips NSG), **Deny** (stops, NSG can't override) |
| Network groups | Static membership or **dynamic** via Azure Policy conditions |
| Make it take effect | **Deploy** the configuration to target regions |
| Use case | Org-wide guardrails a spoke owner can't override (e.g. deny RDP/SSH from Internet) |

### Virtual WAN and VPN

| Scenario | Answer |
|---|---|
| Inspect branch-to-branch, VNet-to-VNet and Internet traffic in vWAN | **Secured virtual hub** (Azure Firewall in the hub via Firewall Manager) + **routing intent** (Internet and/or private traffic policies) |
| vWAN with S2S only | Basic vWAN; anything else (P2S, ExpressRoute, VNet-to-VNet transit, firewall) needs **Standard** |
| P2S authentication | Certificate, RADIUS, or **Microsoft Entra ID** (OpenVPN protocol only, Azure VPN Client) |
| P2S protocols | OpenVPN (TLS, any OS), IKEv2 (Mac/Windows), SSTP (Windows only) |
| S2S hardening | Custom **IPsec/IKE policy** (IKEv2, AES256, SHA256, DH group 14+, PFS); disable older ciphers |
| Gateway subnet | Must be named `GatewaySubnet`; /27 or larger recommended |
| Send all Internet traffic on-prem | Forced tunneling (default site / UDR 0.0.0.0/0) |

### Microsoft Entra Private Access

| Fact | Value |
|---|---|
| What | Identity-centric ZTNA to private apps (replaces VPN). Part of Global Secure Access (SSE) |
| Components | Global Secure Access client on device, **private network connector** on-prem/in VNet (outbound only), apps defined as **Quick Access** (broad) or **per-app** enterprise apps |
| Controls | Conditional Access per app (MFA, compliant device), sign-in logs, traffic logs |
| License | Entra Suite or Entra Private Access standalone (requires Entra ID P1) |

### Private endpoints vs Private Link service vs service endpoints

| Need | Choose |
|---|---|
| Your VNet consumes a PaaS service over a private IP; disable public access | **Private endpoint** |
| You publish **your own** service (behind a Standard Load Balancer) to other tenants/VNets privately | **Private Link service** (consumers create private endpoints; you approve) |
| Keep the PaaS public endpoint but only allow your subnet, cheap, no DNS change | **Service endpoint** |
| On-prem resolves private endpoint names | Azure DNS Private Resolver inbound endpoint (or DNS forwarder) + private DNS zone linked to the VNet |
| Apply NSG/UDR to private endpoint traffic | Enable **network policies** on the PE subnet |
| DNS zones | Blob `privatelink.blob.core.windows.net`; Files `privatelink.file.core.windows.net`; Key Vault `privatelink.vaultcore.azure.net`; SQL `privatelink.database.windows.net`; ACR `privatelink.azurecr.io`; App Service `privatelink.azurewebsites.net`; Azure OpenAI `privatelink.openai.azure.com` |

### Azure Firewall

| Feature | Basic | Standard | Premium |
|---|---|---|---|
| Throughput | 250 Mbps | 30 Gbps | 100 Gbps |
| Threat intelligence | Alert only | Alert and deny | Alert and deny |
| DNS proxy / FQDN in network rules | No | Yes | Yes |
| Web categories | No | Yes (FQDN) | Yes (full URL) |
| TLS inspection | No | No | **Yes** (intermediate CA cert in Key Vault) |
| IDPS | No | No | **Yes** (signature-based, Alert or Alert and deny) |
| URL filtering (full path) | No | No | **Yes** |

| Fact | Value |
|---|---|
| Rule processing | **DNAT → Network → Application**, by rule collection group priority then collection priority. Network rules match first and stop |
| Subnet | `AzureFirewallSubnet` /26. Basic and forced-tunnel mode also need `AzureFirewallManagementSubnet` /26 |
| FQDN in network rules | Requires **DNS proxy** enabled and clients using the firewall as DNS |
| Central policy across firewalls | **Firewall Policy** with parent/child inheritance via Firewall Manager |
| Logs | Structured logs (resource-specific tables, e.g. `AZFWNetworkRule`, `AZFWApplicationRule`, `AZFWThreatIntel`, `AZFWIdpsSignature`) |

### Network Watcher

| Question | Tool |
|---|---|
| Is this 5-tuple allowed or denied, and by which rule? | **IP flow verify** |
| Which NSG rules actually apply to this NIC (merged subnet + NIC)? | **Effective security rules** |
| Evaluate traffic through multiple NSGs/AVNM admin rules for a source/destination | **NSG diagnostics** |
| Where does traffic go next (UDR, firewall, Internet)? | **Next hop** |
| End-to-end reachability and latency to a VM/FQDN/port | **Connection troubleshoot** |
| Capture packets | **Packet capture** |
| Record allowed/denied flows | **VNet flow logs** (+ Traffic analytics) |
| Which routes are effective on a NIC | **Effective routes** |

---

## 3. Secure compute (20-25%)

### AI security map (which tool for which AI risk)

| Scenario | Answer |
|---|---|
| Find SharePoint sites overshared before Copilot rollout | **SharePoint Advanced Management**: Data access governance reports (Everyone-except-external-users report = top 100 sites in last 28 days, sharing links, site permissions baseline), **Restricted Content Discovery** (hide site from Copilot and org search without changing permissions), **Restricted Access Control** (limit site to a group), site lifecycle policies; also Purview DSPM data risk assessments |
| See which users send sensitive data to Copilot and third-party AI apps; one-click policies | **Microsoft Purview DSPM** (DSPM for AI classic): AI observability, data risk assessments, recommended DLP/IRM policies. Setup role: Compliance Administrator / Purview Compliance Administrator role group |
| Block a Copilot Studio agent's tool call when it's being prompt-injected | **Real-time protection** for Copilot Studio agents. Classic setup: Entra app registration + **federated identity credential**, then Power Platform admin center > Security > Threat detection > **Additional threat detection**, per **environment**; if no decision within **1 second** the agent proceeds (unless error behaviour = Block). New Defender experience: Settings > Security for AI > Policies & rules > Real-time protection (logs in `BehaviorInfo`) |
| Require compliant network / block risky agents | **Conditional Access for Entra Agent ID**: target agent identities or **blueprints** (covers all agents created from it), or agent users. Delegated (OBO) access is evaluated against the **user**. Not applied when security defaults are on; agents using API keys bypass it. License: M365 E7, or Agent 365 + Entra P1 / M365 E3 |
| Who is accountable for an agent | Agent ID **sponsor** (required, business owner, can disable but not re-enable); **owner** (technical admin, optional); **manager** (org hierarchy) |
| Assess what a compromised agent could reach | Defender XDR **AI agent inventory** + **blast radius** / attack paths for the agent identity (permissions, knowledge sources, blueprint) |
| Centralize auth, token quotas and logging in front of Foundry models | **AI Gateway in Azure API Management**: `llm-token-limit` (TPM/quota per key), `llm-emit-token-metric`, `llm-semantic-cache-lookup/store`, `llm-content-safety`, backend pools with load balancing + circuit breaker, managed identity to backend (no API keys) |
| Detect jailbreak attempts, data leakage, suspicious access to AI apps at runtime | **Defender for AI Services** plan (Environment settings > Defender plans > AI services). Options: **user prompt evidence** (otherwise prompts masked in alerts), **data security for AI interactions** (needs separate Purview license), AI model security. Owner/Contributor to enable |
| Block harmful content, jailbreaks, indirect prompt injection, PII, off-task tool calls inline | **Foundry guardrails** (see below) |
| One view of data + AI posture, sensitive data used for grounding, internet-exposed AI | **Data and AI security dashboard** in Defender for Cloud; needs Defender CSPM (+ sensitive data discovery), Defender for Storage, Databases, AI; role **Security explorer** minimum per Learn |
| Block, remove or approve agents for users in Microsoft 365 | **Microsoft 365 admin center > Agents / Agent Registry** (block, remove, publish/reject requests, assign availability). Agent 365 is the control plane |

### Foundry guardrails

| Item | Value |
|---|---|
| Definition | Named collection of **controls**; each = risk + intervention points + action |
| Risks | Hate, Sexual, Violence, Self-harm; **User prompt attacks** (jailbreak, Prompt Shields) and **Indirect attacks** (document/tool injection); Protected material (text, code); PII (preview); Task adherence (preview); Spotlighting and Groundedness (preview, models only) |
| Intervention points | User input, Output (models and agents); **Tool call** and **Tool response** (preview, agents only) |
| Actions | Annotate (models only); **Annotate and block** |
| Blocking levels | Off, Low (blocks high only), Medium (blocks medium + high), High (blocks low+) |
| Default | Models get `Microsoft.DefaultV2`; an agent inherits its model deployment's guardrail unless it has its own, which fully overrides |
| Least-privilege roles | **Foundry User** (build/test agents), **Foundry Agent Consumer** (call agents only), Foundry Project Manager (publish agents), Foundry Account Owner (create projects/manage models, no data actions). Azure **Contributor has no data-plane access** |

### Servers and VMs

| Scenario | Answer |
|---|---|
| Encrypt temp disk and caches, no in-guest agent, recommended path | **Encryption at host** (PMK or CMK via disk encryption set) |
| Default at-rest encryption | **SSE** with platform keys (always on); CMK via **disk encryption set**. Doesn't cover temp disk/caches |
| In-guest BitLocker/DM-Crypt | **ADE**: retires **2028-09-15**, migrate to encryption at host |
| OS disk keys bound to the VM's TPM | **Confidential disk encryption** (confidential VMs) |
| HSM-backed CMK | Key Vault **Premium** or Managed HSM |
| Boot-kit/rootkit protection | **Trusted launch**: Secure Boot + **vTPM** + **integrity monitoring** (boot attestation via Guest Attestation extension) |
| Security type options | Standard, Trusted launch (default for Gen2), Confidential VM |
| RDP/SSH over TLS, no public IP on VM | **Azure Bastion** |
| Native client (az CLI), IP-based connect, shareable link | Bastion **Standard** or Premium |
| **Session recording** or **private-only** Bastion | Bastion **Premium** |
| Free dev/test, single VM, no subnet | Bastion **Developer** (no peering) |
| Bastion subnet | `AzureBastionSubnet` **/26 or larger**. Upgrade SKU OK, downgrade = delete and recreate |
| Open management ports only on request, time-boxed | **JIT VM access** (needs **Defender for Servers Plan 2**); programs NSG and/or Azure Firewall rules, default ports 22/3389/5985/5986, default max 3 h |
| Non-Azure servers (on-prem, AWS, GCP) managed like Azure VMs | **Azure Arc** Connected Machine agent → Azure Policy, Machine Configuration, Defender for Servers, AMA, Update Manager. AWS/GCP connectors can auto-provision Arc |
| Enforce OS settings (password policy, TLS registry) inside VMs | **Azure Machine Configuration** (policy + extension + **system-assigned managed identity** on Azure VMs; built into Arc agent). Modes: Audit, ApplyAndMonitor, ApplyAndAutoCorrect |

### Defender for Servers

| Capability | Plan 1 | Plan 2 |
|---|---|---|
| Defender for Endpoint (EDR) integration | Yes | Yes |
| Defender Vulnerability Management (core) | Yes | Yes |
| MDVM premium capabilities | No | Yes |
| Agentless scanning (vulns, secrets, malware) | No | Yes |
| JIT VM access | No | Yes |
| File integrity monitoring (via MDE, needs LA workspace) | No | Yes |
| OS configuration (MCSB baselines), OS updates assessment, network map | No | Yes |
| Free data ingestion benefit | No | Yes |
| Enable at resource level | **Yes** | **No** (subscription only; can disable per resource) |

Onboard non-Azure machines through **Arc** (recommended). Direct MDE onboarding works, but for Plan 2 then only premium MDVM features apply. Agentless scanning is also part of **Defender CSPM**.

### Containers

| Scenario | Answer |
|---|---|
| Runtime threat detection on AKS nodes | Defender for Containers **sensor** (DaemonSet) |
| Admission control / best-practice policy in cluster | **Azure Policy for Kubernetes** (Gatekeeper) |
| Image vulnerability assessment in ACR | Defender for Containers / Defender CSPM agentless registry scanning (MDVM) |
| Kubernetes posture without agents | Agentless discovery for Kubernetes (Defender CSPM / Containers) |
| Humans use Entra and Azure roles for kubectl | AKS-managed **Entra integration** + **Azure RBAC for Kubernetes**; **disable local accounts** |
| API server not on the Internet | **Private cluster** or **authorized IP ranges** |
| Pod-to-pod restrictions | **Network policy** (Azure NPM, Calico, Cilium) |
| Pod gets Azure tokens without secrets | **Workload identity** (OIDC issuer + user-assigned MI federated credential + service account annotation) |
| Mount Key Vault secrets in pods | **Secrets Store CSI driver** with Azure Key Vault provider |
| Restrict privileged pods | Pod Security Admission (baseline/restricted) or Azure Policy |
| ACR hardening | Admin user **off**; **AcrPull** for kubelet identity; anonymous pull off; **Premium** needed for private endpoints, firewall rules, CMK; tokens + scope maps for repo-scoped access |
| ACI | Deploy into VNet, managed identity, secure env vars/secret volumes; confidential containers |
| Container Apps | Ingress internal or external, IP restrictions, built-in auth, managed identity, Key Vault secret references, custom VNet environment, mTLS between apps |

### App platform

| Scenario | Answer |
|---|---|
| Add Entra sign-in to a web app or function with no code | **App Service Authentication** ("Easy Auth") |
| App reads secrets without storing them | Managed identity + **Key Vault references** `@Microsoft.KeyVault(SecretUri=...)` |
| Only Front Door may reach the app | Access restriction with service tag **AzureFrontDoor.Backend** + `X-Azure-FDID` header check |
| Inbound private only | **Private endpoint** (and disable public access) |
| Outbound into a VNet (reach private SQL) | **VNet integration** (outbound only; doesn't make the app private) |
| Harden publishing | Disable **basic auth** for FTP and SCM, FTPS only or disabled, HTTPS only, min TLS 1.2+ |
| Function key types | Function key, host key, master (`_master`) key; authorization level Anonymous/Function/Admin. Prefer Entra auth + APIM |
| Function storage without connection string | Identity-based connection `AzureWebJobsStorage__accountName` |
| Logic Apps trigger protection | SAS in callback URL; restrict **inbound IP** for triggers; Consumption: **OAuth with Entra ID** authorization policies; Standard: VNet integration + private endpoints |
| Hide secrets in run history | **Secure inputs/outputs** on actions |
| Logic App/Function calls Azure APIs | Managed identity |

### Web Application Firewall

| Scenario | Answer |
|---|---|
| Regional app behind Application Gateway | **WAF on Application Gateway v2**; per-site and per-URI policies possible |
| Global edge, multi-region, bot protection, managed rules | **WAF on Azure Front Door Premium** (Standard = custom rules only) |
| Test new rules without blocking | **Detection** mode, then **Prevention** |
| Rule evaluation | **Custom rules first** (by priority), then managed rule set (DRS, anomaly scoring) |
| False positive on one field | **Exclusion** for that request attribute, or disable the specific rule ID; don't switch the policy to Detection |
| Throttle abusive clients | Custom **rate limit** rule |
| Allow only one country | Custom rule with **geo-match** |

### API Management back-end protection

| Need | Policy |
|---|---|
| Validate caller's Entra token | `validate-azure-ad-token` (Entra-specific) or `validate-jwt` |
| Per-caller rate / quota | `rate-limit-by-key`, `quota-by-key` |
| Restrict caller IPs | `ip-filter` |
| APIM authenticates to backend with its identity | `authentication-managed-identity` |
| Mutual TLS to backend | `authentication-certificate` |
| Validate request schema | `validate-content`, `validate-parameters` |
| Store secrets | Named values referencing Key Vault |
| Backend reachable only from APIM | APIM in VNet (internal mode) or private endpoint to backend; backend validates APIM's token/IP |

---

## 4. Manage and monitor security posture (20-25%)

### Defender CSPM vs Foundational CSPM

| Capability | Foundational (free) | Defender CSPM (paid) |
|---|---|---|
| Secure score, recommendations, asset inventory, MCSB | Yes | Yes |
| Regulatory compliance standards beyond MCSB | No | Yes (also unlocked by other paid plans except Servers P1 / APIs P1) |
| Attack path analysis | No | Yes |
| Cloud security explorer (risk hunting) | No | Yes |
| Agentless VM vuln + **secrets** scanning | No | Yes |
| Agentless container/K8s posture, code-to-cloud | No | Yes |
| Sensitive data discovery (DSPM) | No | Yes |
| EASM insights (internet exposure in paths) | No | Yes (no separate EASM license) |
| Governance rules (owners, due dates at scale) | No | Yes |
| AI security posture, API security posture | No | Yes |
| Critical assets, custom recommendations, serverless protection | No | Yes |

Billed resources (Azure): VMs, VMSS, storage accounts, SQL servers, PostgreSQL/MySQL flexible, Synapse, **Function Apps and Web Apps** (since 2026-04-01), Container Apps/ACI (since 2026-07-01).

### Workload protection plans (which plan for which workload)

| Workload | Plan |
|---|---|
| VMs, Arc servers, AWS EC2, GCP VMs | Defender for Servers P1/P2 |
| Blob, Files, ADLS Gen2 | Defender for Storage |
| Azure SQL, SQL on machines, PostgreSQL/MySQL, Cosmos DB | Defender for Databases |
| AKS, EKS, GKE, ACR | Defender for Containers |
| App Service | Defender for App Service |
| Key Vault | Defender for Key Vault |
| Management-plane operations (ARM) | Defender for Resource Manager |
| APIM-published APIs | Defender for APIs |
| Foundry / Azure OpenAI | Defender for AI Services |
| DNS | Covered by Servers Plan 2 (Defender for DNS can't be newly enabled) |

### Multicloud

| Fact | Value |
|---|---|
| AWS | Connector at account or **management account (organization)** level; deploys a CloudFormation template that creates IAM roles trusted via OIDC |
| GCP | Connector at project or **organization** level; GCloud script creates workload identity federation + service accounts |
| Servers in AWS/GCP | Arc auto-provisioning from connector; Defender for Servers |
| DevOps | GitHub, Azure DevOps, GitLab connectors (DevOps security) |

### Defender Vulnerability Management for Azure VMs

| Fact | Value |
|---|---|
| Default VA solution | MDVM (built into Defender for Servers; Qualys BYOL retired) |
| Where to set | Defender plans > Servers > Settings > **Vulnerability assessment for machines** (MDVM) and **Agentless scanning** |
| Findings | Recommendation "Machines should have vulnerability findings resolved"; MDVM portal for premium features (P2) |

### Defender EASM

| Fact | Value |
|---|---|
| Purpose | Outside-in discovery of internet-facing assets you didn't know about (shadow IT) and their vulnerabilities |
| Seeds | Domains, IP blocks, hosts, email contacts, ASNs, WHOIS organizations |
| Billing | Only **Approved Inventory** assets are billable (approved host:IP pairs, IPs, domains); **30-day free trial** from first EASM resource |
| Other states | Candidate, Dependency, Monitor only, Requires investigation **(unverified on current Learn page)** |
| Dashboards | Attack surface summary, security posture, GDPR, OWASP Top 10, CWE Top 25, CISA KEV **(unverified on current Learn page)** |
| Vs Defender CSPM | CSPM includes EASM-derived internet exposure for attack paths and explorer, without an EASM resource |

### Microsoft Sentinel

| Item | Value |
|---|---|
| Where | Defender portal (unified SecOps). Azure portal support ends **2027-03-31** |
| Workspace | Sentinel enabled on a Log Analytics workspace; connect it in the Defender portal (one primary workspace) |
| Roles | **Sentinel Reader** (view); **Responder** (+ manage incidents); **Contributor** (+ create rules/workbooks, **install Content hub solutions**); **Playbook Operator** (list/run playbooks); **Automation Contributor** (for Sentinel's service account, not users, on the playbook RG); **Logic App Contributor** (create/edit playbooks) |
| Data lake roles | Entra roles: Security Reader / Global Reader read all; **Security Operator** / Security Administrator write and run jobs |
| Connect a data source | Write permission on the workspace + connector-specific permissions |
| Content hub | Solutions bundle connectors, analytics rules, workbooks, playbooks, parsers |

### Data connectors

| Source | Method | Table |
|---|---|---|
| Linux Syslog | **AMA** + DCR | `Syslog` |
| CEF appliances | Linux forwarder with rsyslog/syslog-ng + **AMA** + DCR (CEF via AMA) | `CommonSecurityLog` |
| Windows Security events | **AMA** + DCR (All / Common / Minimal / custom XPath) | `SecurityEvent` |
| Windows Event Forwarding (WEF) | Endpoints forward to **WEC server** running AMA; Windows Forwarded Events connector | `WindowsEvent` |
| Azure Activity | Diagnostic settings via **Azure Policy** assignment | `AzureActivity` |
| Entra ID | Diagnostic settings (sign-in logs need P1/P2) | `SigninLogs`, `AuditLogs` |
| Defender XDR | Defender XDR connector (incident sync, raw advanced hunting tables) | `SecurityIncident`, `Device*`, `Email*` |
| Defender for Cloud | Tenant-based or subscription-based connector | `SecurityAlert` |
| Custom app / API | **Logs Ingestion API** with **DCR** (+ DCE when needed); **DCR-based custom table** with `_CL` suffix; ingestion-time **transformation** in KQL | `MyApp_CL` |

### Retention and tiers

| Tier | Facts |
|---|---|
| Analytics | Real-time detections and hunting. Default 30 days in LA; Sentinel solution tables free to **90 days**; extend interactive retention up to **2 years** |
| Data lake | Low-cost long-term; analytics data mirrored by default; total retention up to **12 years**; query by KQL jobs/notebooks; not for real-time rules |
| Configure | Defender portal > Microsoft Sentinel > Configuration > **Tables** > Manage table. Basic logs are managed in the LA workspace |

### Automation

| Item | Fact |
|---|---|
| Automation rule triggers | Incident created, incident updated, alert created |
| Automation rule actions | Run playbook, change status/severity, assign owner, add tag, **add task**; ordered, optional expiration |
| Playbook | Logic App with Sentinel trigger (incident, alert, entity). Give its **managed identity** the **Sentinel Responder** role to update incidents |
| Let automation rules call a playbook | Grant the Sentinel service **Automation Contributor** on the playbook's **resource group** (needs Owner to grant) |

### Query Purview Audit in Defender XDR

Defender portal **Audit** page (security.microsoft.com/auditlogsearch) or Purview > Audit. Auditing must be **on** in Purview. Role: **View-Only Audit Logs** or **Audit Logs** (Exchange Online; in Compliance Management / Organization Management role groups). Export to CSV; `Search-UnifiedAuditLog` for scripting.

### Microsoft Security Copilot

| Item | Fact |
|---|---|
| Capacity | **Security Compute Units (SCUs)**: provisioned (hourly) plus optional overage; requires Azure Owner/Contributor on the subscription/RG **and** Security Administrator+ in the tenant |
| M365 E5/E7 inclusion | **400 SCUs per month per 1,000 paid licenses** (pro-rated), max 10,000/month, resets monthly, no rollover; overage pay-as-you-go **$6/SCU**. Auto-provisioned "Default Security Copilot Capacity" (can't be modified) |
| Workspaces | Each workspace has its own capacity (SCUs), **data storage geo**, data-sharing settings, roles, owner settings and plugins; segment teams/regions; assign workspaces to integrated agents |
| Roles | **Copilot owner** (plugins, capacity, data sharing, role assignment) and **Copilot contributor** (sessions, promptbooks, uploads). Security Copilot RBAC roles, not Entra roles. At least two owners enforced |
| Entra roles that inherit owner | Global Administrator, Security Administrator, Billing Administrator, Entra Compliance Administrator, Intune Administrator; Purview Compliance Admin / Data Governance Admin / Organization Management |
| Default contributor group | **Recommended Microsoft Security roles** (new tenants); older tenants may have **Everyone**: replace it (can't re-add once removed) |
| Data access | **On-behalf-of**: Copilot never exceeds the user's own permissions; user also needs the plugin's product role (e.g. Sentinel Reader) |
| Plugins | Microsoft (Defender XDR, Sentinel, Intune, Entra, Purview…), non-Microsoft, **custom** (API, KQL, GPT). Owners control whether contributors can add custom plugins or publish to tenant |
| Agents | Microsoft agents (e.g. Phishing Triage, Conditional Access Optimization, Vulnerability Remediation, Threat Intelligence Briefing) and partner agents from the **Security Store**; set up with an identity, scope and trigger; least privilege |
