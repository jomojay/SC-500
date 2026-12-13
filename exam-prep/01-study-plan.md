# SC-500 study plan: Sunday 2026-12-13 to Saturday 2026-12-19

Assumption: the exam is **Saturday 2026-12-19**. Budget **3.5 hours on weekdays**, 45 minutes tonight, and a light Friday evening. If you have more time, add it to the practice-question blocks, not to reading.

## Strategy in one paragraph

You already built most of this in Azure over 30 days, so the gap is not hands-on skill. It is (1) recall of exact names, SKUs, roles and limits, (2) "which service fits this constraint" judgement, and (3) the Microsoft 365 / AI / Security Copilot areas your labs could only simulate. So each day is: **cheat sheet → targeted Learn reading for gaps → timed questions → error log**. No new Azure deployments this week (they cost money and time, and the exam rewards recall, not building). Spend time in proportion to domain weight, and front-load the heaviest domain.

| Domain | Weight | Your days | Questions in bank |
|---|---:|---|---:|
| 2. Secure storage, databases, and networking | 25-30% | Mon | 30 |
| 1. Manage identity, access, and governance | 20-25% | Tue | 28 |
| 3. Secure compute (AI, VMs, app platform) | 20-25% | Wed | 34 |
| 4. Manage and monitor security posture | 20-25% | Thu | 24 |
| Case studies (mixed) | n/a | Fri | 8 |

## Daily block template (3.5 h)

| Block | Time | What |
|---|---:|---|
| A | 30 min | Read that domain's cheat-sheet section out loud. Cover the right column of each decision table and say the answer. |
| B | 75 min | Close the gaps listed for that day (Learn pages and modules below). Skim; stop when you can answer the "you must be able to say" bullets. |
| C | 60 min | That domain's practice questions, timed at about 1.5 minutes each, no peeking. |
| D | 30 min | Review every miss and every guess. Write it in [errors-log.md](errors-log.md) as "fact I lacked → correct fact". |
| E | 15 min | Re-answer yesterday's error-log items from memory (spaced repetition). |

---

## Sunday 12-13 (tonight, 45 min): baseline and logistics

1. Confirm your booking date and time in Pearson VUE, and whether it's online or at a test centre. Run the system test now if online (see [04-exam-day.md](04-exam-day.md)).
2. Take the **official free practice assessment** at http://aka.ms/SC500-PA, cold. Don't study first. Note the score per domain; it tells you which day to stretch.
3. Open https://aka.ms/examdemo for 5 minutes so the exam UI (review screen, case-study tabs, drag-and-drop) is familiar.

---

## Monday 12-14: Domain 2, Secure storage, databases, and networking (25-30%)

**Your labs that cover it:** Day 06 hub-spoke, Day 07 NSG/ASG/Network Watcher, Day 08 private endpoints and DNS, Day 09 storage authorization and Entra Kerberos, Day 11 SQL security, Day 12 enterprise network controls (AVNM, Firewall Basic burst), Day 20 Defender for Storage and Databases.

**Gaps your labs simulated or skipped (read these on Learn):**

| Gap | Why it's a gap | Read |
|---|---|---|
| Azure Virtual WAN security (secured hub, routing intent) | Day 12 was design-only | [Secured virtual hub](https://learn.microsoft.com/azure/firewall-manager/secured-virtual-hub), [Routing intent](https://learn.microsoft.com/azure/virtual-wan/how-to-routing-policies) |
| VPN security (S2S IPsec policy, P2S auth types) | Day 12 was design-only | [P2S about](https://learn.microsoft.com/azure/vpn-gateway/point-to-site-about), [IPsec/IKE policy](https://learn.microsoft.com/azure/vpn-gateway/ipsec-ike-policy-howto) |
| Microsoft Entra Private Access | Licensed; simulated | [What is Private Access](https://learn.microsoft.com/entra/global-secure-access/concept-private-access) |
| Private Link **service** (publishing your own service) | Simulated | [Private Link service overview](https://learn.microsoft.com/azure/private-link/private-link-service-overview) |
| Azure Firewall Premium (TLS inspection, IDPS) | You ran Basic only | [Premium features](https://learn.microsoft.com/azure/firewall/premium-features) |
| SQL Managed Instance auditing | Day 11 used SQL Database | [Auditing for SQL MI](https://learn.microsoft.com/azure/azure-sql/managed-instance/auditing-configure) |

**You must be able to say, without notes:**
- The three SAS types, which one uses Entra credentials, and how a stored access policy lets you revoke a SAS.
- What blocks Shared Key, and what breaks when you do.
- NSG rule evaluation order for subnet + NIC, inbound and outbound, and the default rule priorities.
- AVNM security admin rule actions (Allow, Always Allow, Deny) and how each interacts with NSGs.
- Private endpoint vs service endpoint vs Private Link service, and the private DNS zone names for blob, Key Vault and SQL.
- Firewall SKU differences (Basic / Standard / Premium) and rule processing order (DNAT → network → application).
- Which Network Watcher tool answers which question.
- SQL: Entra-only auth, TDE with customer-managed key prerequisites, Always Encrypted vs dynamic data masking, audit destinations.

**Questions:** Domain 2 block (Q1-Q30).

---

## Tuesday 12-15: Domain 1, Manage identity, access, and governance (20-25%)

**Your labs:** Day 01 landing zone and budgets, Day 02 Entra foundation and auth methods, Day 03 PIM/RBAC/custom roles, Day 04 Conditional Access, apps and consent, Day 05 Policy/locks/Backup/IaC, Day 10 Key Vault, Day 19 secrets scanning, Day 20 Defender for Key Vault.

**Gaps:**

| Gap | Read |
|---|---|
| Microsoft Entra custom roles (not Azure custom roles) | [Entra custom roles overview](https://learn.microsoft.com/entra/identity/role-based-access-control/custom-overview) |
| Azure Backup multi-user authorization (Resource Guard), immutable vaults | [MUA](https://learn.microsoft.com/azure/backup/multi-user-authorization-concept), [Immutable vault](https://learn.microsoft.com/azure/backup/backup-azure-immutable-vault-concept) |
| Key Vault API 2026-02-01 default-RBAC change | [Access control default](https://learn.microsoft.com/azure/key-vault/general/access-control-default) |
| Mandatory Azure MFA (phase 2 on CLI/PowerShell/ARM) | [Mandatory MFA](https://learn.microsoft.com/entra/identity/authentication/concept-mandatory-multifactor-authentication) |
| Deployment stacks deny settings (IaC guardrail) | [Deployment stacks](https://learn.microsoft.com/azure/azure-resource-manager/bicep/deployment-stacks) |

**You must be able to say:**
- PIM: eligible vs active, activation settings (MFA, justification, approval, max duration), PIM for Groups, access reviews, license.
- Conditional Access: assignments, conditions, grant vs session controls, report-only, What If, why security defaults and CA can't coexist.
- Consent: user consent settings, admin consent workflow, delegated vs application permissions, how to revoke a grant.
- App registration vs enterprise app (service principal); secret vs certificate vs federated credential.
- System-assigned vs user-assigned managed identity, and when each wins.
- Key Vault: RBAC data roles by name, soft delete and purge protection behaviour, firewall "trusted services" bypass, rotation policy, Premium vs Managed HSM.
- Policy effects (Deny, Audit, Modify, DeployIfNotExists, AuditIfNotExists, DenyAction) and which need a managed identity for remediation.
- Lock types and the ReadOnly surprises.
- Which role can assign roles (Owner, User Access Administrator, Role Based Access Control Administrator).

**Questions:** Domain 1 block (Q31-Q58).

---

## Wednesday 12-16: Domain 3, Secure compute (20-25%)

This is the newest material and the most likely place to lose points. Split it: 90 minutes AI, 60 minutes VMs, 60 minutes app platform.

**Your labs:** Day 13 App Service/Functions/Logic Apps/WAF, Day 14 Trusted Launch VM/Bastion/encryption/JIT, Day 15 Defender for Servers/MDVM/Arc/Machine Configuration, Days 16-18 AKS/ACR/Defender for Containers, Days 21-26 Foundry/guardrails/evaluations/red teaming/AI Gateway/Defender for AI, Day 27 Purview DSPM/Copilot Studio/Agent ID.

**Gaps:**

| Gap | Read |
|---|---|
| Copilot Studio real-time protection (both the PPAC "Additional threat detection" setup and the new Defender "Policies & rules" experience) | [External security provider](https://learn.microsoft.com/microsoft-copilot-studio/external-security-provider), [Real-time agent protection](https://learn.microsoft.com/defender-cloud-apps/real-time-agent-protection-during-runtime) |
| Conditional Access for Entra Agent ID | [CA for agents](https://learn.microsoft.com/entra/identity/conditional-access/agent-id) |
| Agent ID owners, sponsors, managers, blueprints | [Owners/sponsors/managers](https://learn.microsoft.com/entra/agent-id/agent-owners-sponsors-managers) |
| Blast radius of agent identities in Defender XDR | [Learn module](https://learn.microsoft.com/training/modules/analyze-ai-identity-risks-defender-xdr/) |
| SharePoint oversharing (SharePoint Advanced Management) | [SAM for Copilot](https://learn.microsoft.com/sharepoint/get-ready-copilot-sharepoint-advanced-management) |
| Purview DSPM (new) and DSPM for AI (classic) | [DSPM](https://learn.microsoft.com/purview/data-security-posture-management-learn-about) |
| Agents in Microsoft 365 admin center | [Manage agents](https://learn.microsoft.com/microsoft-365/admin/manage/manage-copilot-agents-integrated-apps) |
| ACI and Container Apps security | [Container Apps security](https://learn.microsoft.com/azure/container-apps/security) |
| Disk encryption options and ADE retirement | [Disk encryption overview](https://learn.microsoft.com/azure/virtual-machines/disk-encryption-overview) |

**You must be able to say:**
- Foundry guardrails: risks, intervention points (user input, tool call, tool response, output), actions, and the default `Microsoft.DefaultV2`.
- AI Gateway policy names (`llm-token-limit`, `llm-emit-token-metric`, `llm-content-safety`, semantic cache lookup/store) and backend auth by managed identity.
- Defender for AI Services settings: user prompt evidence, data security for AI interactions (needs Purview).
- Data and AI security dashboard prerequisites.
- Disk encryption options and what each covers (temp disk, caches); ADE retires 2028-09-15.
- Bastion SKU features; JIT prerequisites (Defender for Servers Plan 2).
- Defender for Servers Plan 1 vs Plan 2; agentless scanning; Arc for hybrid/multicloud.
- AKS: Entra + Azure RBAC, disable local accounts, private cluster, network policy, workload identity, Key Vault CSI driver.
- ACR: admin user off, AcrPull, Premium needed for private endpoints and firewall.
- App Service / Functions: Easy Auth, managed identity, Key Vault references, access restrictions vs private endpoints vs VNet integration, disable basic publishing auth.
- WAF placement (App Gateway vs Front Door), Detection vs Prevention, custom rules before managed rules.
- APIM: `validate-jwt` / `validate-azure-ad-token`, `rate-limit-by-key`, `quota-by-key`, `authentication-managed-identity`, `ip-filter`.

**Questions:** Domain 3 block (Q59-Q92).

---

## Thursday 12-17: Domain 4, Manage and monitor security posture (20-25%)

**Your labs:** Day 15 MDVM, Day 19 Defender CSPM and regulatory compliance, Day 20 workload plans, Day 26 AI dashboard, Day 28 Sentinel onboarding/connectors/data tiers, Day 29 detections/Syslog/CEF/WEF/playbooks, Day 30 Security Copilot (simulated).

**Gaps:**

| Gap | Read |
|---|---|
| AWS and GCP connectors (you didn't connect real accounts) | [Connect AWS](https://learn.microsoft.com/azure/defender-for-cloud/quickstart-onboard-aws), [Connect GCP](https://learn.microsoft.com/azure/defender-for-cloud/quickstart-onboard-gcp) |
| Defender EASM | [EASM overview](https://learn.microsoft.com/azure/external-attack-surface-management/overview), [Billable assets](https://learn.microsoft.com/azure/external-attack-surface-management/understanding-billable-assets) |
| Security Copilot workspaces, roles, plugins, agents (no SCUs in your lab) | [Authentication and roles](https://learn.microsoft.com/copilot/security/authentication), [Workspaces module](https://learn.microsoft.com/training/modules/configure-security-copilot-workspaces/), [E5 inclusion](https://learn.microsoft.com/copilot/security/security-copilot-inclusion), [Agents](https://learn.microsoft.com/copilot/security/agents-security-copilot) |
| Sentinel roles for data lake (Entra roles) | [Sentinel roles](https://learn.microsoft.com/azure/sentinel/roles) |
| Query Purview Audit from the Defender portal | [Audit search in Defender](https://learn.microsoft.com/defender-xdr/microsoft-xdr-auditing) |

**You must be able to say:**
- Foundational CSPM vs Defender CSPM features; what needs Defender CSPM (attack paths, explorer, regulatory standards beyond MCSB, agentless scanning, EASM insights, AI-SPM).
- Plan-to-workload map (Servers P1/P2, Storage, Databases, Containers, App Service, Key Vault, Resource Manager, APIs, AI Services).
- Sentinel: role names and what each does, Automation Contributor for the Sentinel service on the playbook RG, Content hub needs Sentinel Contributor.
- Data connectors: Syslog via AMA → `Syslog`, CEF via AMA → `CommonSecurityLog`, Windows Security Events via AMA → `SecurityEvent`, Windows Forwarded Events (WEF) → `WindowsEvent`.
- Custom tables (`_CL`, DCR-based, Logs Ingestion API with DCR + DCE).
- Retention: analytics tier default 90 days for Sentinel tables, up to 2 years; data lake up to 12 years total.
- Security Copilot: SCUs, Copilot owner vs contributor, which Entra roles inherit owner, on-behalf-of plugin access, E5 inclusion (400 SCU / 1,000 users / month).

**Questions:** Domain 4 block (Q93-Q116).

---

## Friday 12-18: full rehearsal, then rest

| Time | What |
|---|---|
| 60 min | Retake the official practice assessment (aka.ms/SC500-PA) in "practice mode off" style: no notes, timed. Target 85%+ before you sit the real exam. |
| 45 min | Case studies Q117-Q124 in one sitting, 25 minutes max. |
| 45 min | Redo every question in your error log. |
| 30 min | Read the "Renamed products", "Dates that matter" and "Decision tables" sections of the cheat sheet one last time. |
| Evening | Stop by 20:00. Lay out ID, test the room/webcam if online. Sleep matters more than one more hour. |

## Saturday 12-19: exam day

Follow [04-exam-day.md](04-exam-day.md). 20 minutes on the "Decision tables" section over breakfast, nothing new.

---

## If the exam is actually Saturday 12-26

Keep the same order and add a second pass:

| Day | What |
|---|---|
| Sat 12-19 | Practice assessment #2, error-log review |
| Sun 12-20 to Tue 12-22 | Second pass of Domains 2, 3, 4 (the three weakest by practice-assessment score), Learn modules end to end for the gaps tables above |
| Wed 12-23 | Free hands-on: Exam sandbox, the Defender portal tours, Sentinel content hub browse (no paid resources) |
| Thu 12-24 / Fri 12-25 | Light, error log only |
| Sat 12-26 | Exam |

## Lab-to-objective map (quick lookup)

Full detail is in [docs/coverage-matrix.md](../docs/coverage-matrix.md). This is the "what to re-skim from your own labs" view.

| Your lab day | Objectives it proves | Re-skim this week? |
|---|---|---|
| 01 | IaC, budgets | Light |
| 02 | Auth methods, passwordless, TAP | Yes (Tue) |
| 03 | PIM, RBAC, custom roles, overprivilege | Yes (Tue) |
| 04 | Conditional Access, app registrations, consent | Yes (Tue) |
| 05 | Policy, compliance, locks, Backup, Bicep | Yes (Tue) |
| 06-08 | VNets, NSG/ASG, Network Watcher, private endpoints/DNS | Yes (Mon) |
| 09 | Storage auth, SAS, Shared Key, Entra Kerberos | Yes (Mon) |
| 10 | Key Vault | Yes (Tue) |
| 11 | Azure SQL | Yes (Mon) |
| 12 | AVNM, Firewall, VPN/vWAN/PLS design | Yes (Mon) |
| 13 | App Service, Functions, Logic Apps, WAF | Yes (Wed) |
| 14-15 | Trusted Launch, Bastion, JIT, encryption, Defender for Servers, Arc, Machine Configuration | Yes (Wed) |
| 16-18 | AKS, ACR, Defender for Containers | Yes (Wed) |
| 19-20 | Defender CSPM, regulatory compliance, workload plans | Yes (Thu) |
| 21-26 | Foundry, guardrails, evaluation, red teaming, AI Gateway, Defender for AI | Yes (Wed) |
| 27 | DSPM, Copilot Studio, Agent ID, M365 agents | Yes (Wed) |
| 28-29 | Sentinel | Yes (Thu) |
| 30 | Security Copilot | Yes (Thu) |

Not directly examined, so skip this week: Foundry evaluations (Day 23) and AI red teaming (Day 24) aren't named in the skills outline. Spend that time on guardrails and AI Gateway instead.
