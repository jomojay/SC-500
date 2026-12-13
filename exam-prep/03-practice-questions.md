# SC-500 practice question bank

Original questions written for this repo in the style of the exam (single answer, multi-select, ordering, and case studies). They are **not** real exam questions. Every answer cites the Microsoft Learn page that backs it, checked on 2026-12-13.

How to use: cover the answer, commit to a choice and a confidence level, then open the answer. Log every miss or guess in [errors-log.md](errors-log.md).

| Block | Questions | Day |
|---|---|---|
| Domain 2: Storage, databases, networking | Q1-Q30 | Monday |
| Domain 1: Identity, access, governance | Q31-Q58 | Tuesday |
| Domain 3: Compute, AI, app platform | Q59-Q92 | Wednesday |
| Domain 4: Posture and monitoring | Q93-Q116 | Thursday |
| Case studies | Q117-Q124 | Friday |

---

## Domain 2: Secure storage, databases, and networking (25-30%)

### Q1
*Storage · single answer*

You gave an external contractor a service SAS for container `intake` that is valid for 30 days. Several internal apps use the storage account keys. You must be able to revoke the contractor's access at any time without affecting the internal apps. What should you do when you issue the SAS?

- A. Regenerate key1 and issue the SAS with key2.
- B. Create a stored access policy on the container and issue a service SAS that references it.
- C. Enable blob versioning on the container.
- D. Issue an account SAS with a 1-day expiry and renew it daily.

<details markdown="1"><summary>Answer</summary>

**Answer: B.** A service SAS tied to a stored access policy can be revoked by deleting or changing the policy (up to 5 policies per container). Regenerating a key (A) would break the apps that use it. Account SAS (D) can't use stored access policies.
Source: [Create a stored access policy](https://learn.microsoft.com/rest/api/storageservices/define-stored-access-policy)
</details>

### Q2
*Storage · select two*

You set `AllowSharedKeyAccess` to `false` on a storage account. Which two access methods continue to work?

- A. Microsoft Entra ID (OAuth) with Storage Blob Data Reader
- B. User delegation SAS
- C. Account SAS
- D. Service SAS signed with the account key
- E. Azure Storage Explorer connected with the account key

<details markdown="1"><summary>Answer</summary>

**Answer: A and B.** Disallowing Shared Key blocks every request signed with the account key, including account and service SAS. User delegation SAS is signed with an Entra-issued key, so it still works, as does direct Entra authorization.
Source: [Prevent Shared Key authorization](https://learn.microsoft.com/azure/storage/common/shared-key-authorization-prevent)
</details>

### Q3
*Storage · single answer*

A user has the **Contributor** role on a storage account. After you disallow Shared Key access, the user can no longer view blobs in the portal. You must grant read access to blob data using least privilege. Which role should you assign?

- A. Storage Blob Data Reader
- B. Storage Blob Data Owner
- C. Reader
- D. Storage Account Contributor

<details markdown="1"><summary>Answer</summary>

**Answer: A.** Contributor is a management-plane role. It could read data only by listing account keys, which is now blocked. Data-plane access through Entra needs a data role such as Storage Blob Data Reader.
Source: [Assign an Azure role for access to blob data](https://learn.microsoft.com/azure/storage/blobs/assign-azure-role-data-access)
</details>

### Q4
*Storage · single answer*

Users with hybrid identities sign in to Microsoft Entra joined Windows devices. The devices have no network line of sight to on-premises domain controllers. Users must access an Azure Files SMB share with their own identity and NTFS permissions. Which identity source should you enable on the storage account?

- A. On-premises AD DS authentication
- B. Microsoft Entra Domain Services authentication
- C. Microsoft Entra Kerberos
- D. Storage account key with a mapped drive

<details markdown="1"><summary>Answer</summary>

**Answer: C.** Microsoft Entra Kerberos issues the Kerberos tickets for hybrid identities from Entra ID, so clients don't need to reach a domain controller. AD DS auth needs DC line of sight; Entra Domain Services needs domain-joined clients in its managed domain.
Source: [Entra Kerberos for Azure Files](https://learn.microsoft.com/azure/storage/files/storage-files-identity-auth-hybrid-identities-enable)
</details>

### Q5
*Storage · select three*

Storage account `stcases` must accept requests only from subnet `snet-app` in `vnet-app` over its public endpoint, and Azure Backup must still be able to reach it. Which three actions should you perform?

- A. Enable the `Microsoft.Storage` service endpoint on `snet-app`.
- B. Create a private endpoint for the blob sub-resource.
- C. Add the service tag `AzureBackup` as an IP rule.
- D. Enable the exception Allow Azure services on the trusted services list to access this storage account.
- E. Set public network access to Enabled from selected virtual networks and IP addresses and add a virtual network rule for `snet-app`.

<details markdown="1"><summary>Answer</summary>

**Answer: A, D and E.** VNet rules over the public endpoint need a service endpoint on the subnet. Trusted services (which include Azure Backup) get through with the exception. Storage IP rules take public IPs only, not service tags (C). A private endpoint (B) works but isn't "over its public endpoint".
Source: [Configure Azure Storage firewalls and virtual networks](https://learn.microsoft.com/azure/storage/common/storage-network-security)
</details>

### Q6
*Storage · single answer*

Defender for Storage malware scanning is enabled. When a malicious blob is uploaded, it must be moved automatically to a quarantine container. What should you configure?

- A. A lifecycle management rule
- B. Blob soft delete with 1-day retention
- C. An Event Grid custom topic for scan results that triggers a Function or Logic App
- D. A Sentinel scheduled analytics rule

<details markdown="1"><summary>Answer</summary>

**Answer: C.** Defender for Storage sends scan results to Event Grid, which can trigger a Function or Logic App to delete or quarantine the blob. That's the event-driven response pattern Learn describes.
Source: [What is Defender for Storage](https://learn.microsoft.com/azure/defender-for-cloud/defender-for-storage-introduction)
</details>

### Q7
*Storage · single answer*

You enable Defender for Storage malware scanning with default settings on a storage account that receives 15,000 GB of uploads a month. What happens after 10,000 GB has been scanned in a month?

- A. Scanning stops for the remaining blobs that month, and an alert is raised.
- B. Uploads are blocked until the next month.
- C. Scanning continues and is billed at a higher rate.
- D. Defender for Storage is disabled on the account.

<details markdown="1"><summary>Answer</summary>

**Answer: A.** The default cap is 10,000 GB scanned per account per month. When it's reached, scanning stops for the rest of the month (uploads still succeed). Alerts fire at 75% of the cap and when scanning stops. You can change the cap per subscription or per account.
Source: [What is Defender for Storage](https://learn.microsoft.com/azure/defender-for-cloud/defender-for-storage-introduction)
</details>

### Q8
*Storage · single answer*

Case documents must be kept unmodifiable for seven years, and even subscription Owners must not be able to shorten that period. What should you configure?

- A. Blob soft delete with 365-day retention
- B. A legal hold on the container
- C. A locked time-based retention policy
- D. A CanNotDelete lock on the storage account

<details markdown="1"><summary>Answer</summary>

**Answer: C.** A time-based retention policy in the **locked** state can be extended but never shortened or removed, which meets WORM compliance. A legal hold has no fixed period and can be cleared. Soft delete and locks don't stop modification by Owners.
Source: [Time-based retention policies for immutable blob data](https://learn.microsoft.com/azure/storage/blobs/immutable-time-based-retention-policy-overview)
</details>

### Q9
*Databases · single answer*

You must ensure that no SQL authentication logins can be used against Azure SQL logical server `sql-pathfinder`. What should you do?

- A. Set a Microsoft Entra admin, then enable Support only Microsoft Entra authentication for this server.
- B. Deny public network access.
- C. Disable the `sa` login with T-SQL.
- D. Enable Defender for Azure SQL.

<details markdown="1"><summary>Answer</summary>

**Answer: A.** Entra-only authentication disables SQL authentication at the server level, including the server admin. An Entra admin must be set first.
Source: [Microsoft Entra-only authentication with Azure SQL](https://learn.microsoft.com/azure/azure-sql/database/authentication-azure-ad-only-authentication)
</details>

### Q10
*Databases · select two*

You will configure TDE with a customer-managed key for an Azure SQL logical server. Which two prerequisites must you meet?

- A. The key vault has soft delete and purge protection enabled.
- B. The server has public network access disabled.
- C. The key vault uses the Premium SKU.
- D. The server's managed identity can get, wrap and unwrap the key (for example, Key Vault Crypto Service Encryption User).
- E. The key is a 256-bit AES symmetric key.

<details markdown="1"><summary>Answer</summary>

**Answer: A and D.** The TDE protector's vault needs soft delete and purge protection, and the server identity needs get, wrapKey and unwrapKey. The key must be RSA or RSA-HSM (not AES), and Standard SKU vaults work for software RSA keys.
Source: [TDE with customer-managed keys](https://learn.microsoft.com/azure/azure-sql/database/transparent-data-encryption-byok-overview)
</details>

### Q11
*Databases · single answer*

Database administrators with sysadmin rights must never see plaintext Social Insurance Numbers. The application must still look up rows by exact SIN value. What should you implement?

- A. Always Encrypted with randomized encryption
- B. TDE with a customer-managed key
- C. Always Encrypted with deterministic encryption
- D. Dynamic data masking on the column

<details markdown="1"><summary>Answer</summary>

**Answer: C.** Always Encrypted keeps keys on the client, so DBAs see ciphertext. Deterministic encryption allows equality lookups; randomized doesn't (without secure enclaves). Masking is cosmetic and sysadmins bypass it. TDE protects data at rest only.
Source: [Always Encrypted](https://learn.microsoft.com/sql/relational-databases/security/encryption/always-encrypted-database-engine)
</details>

### Q12
*Databases · single answer*

All current and future databases on a logical server must be audited, and the logs must be queryable with KQL alongside other security data. What should you configure?

- A. Defender for Azure SQL
- B. SQL Vulnerability Assessment
- C. Server-level auditing to a Log Analytics workspace
- D. Database-level auditing on each database to a storage account

<details markdown="1"><summary>Answer</summary>

**Answer: C.** Server-level auditing applies to every existing and new database on the server. Sending it to Log Analytics makes it queryable with KQL (and usable by Sentinel).
Source: [Auditing for Azure SQL Database](https://learn.microsoft.com/azure/azure-sql/database/auditing-overview)
</details>

### Q13
*Databases · select two*

You need SQL Managed Instance audit events in a Log Analytics workspace. Which two actions should you perform?

- A. Install the Azure Monitor Agent on the managed instance.
- B. Enable server-level auditing in the portal blade used by Azure SQL Database.
- C. Create a server audit with `TO URL` pointing at the workspace.
- D. Create a diagnostic setting on the managed instance that sends the `SQLSecurityAuditEvents` category to the workspace.
- E. Create a server audit with `TO EXTERNAL_MONITOR` and enable it with T-SQL.

<details markdown="1"><summary>Answer</summary>

**Answer: D and E.** For SQL MI, you create the audit in T-SQL with `TO EXTERNAL_MONITOR`, plus a server audit specification, and route it with a diagnostic setting to Log Analytics or Event Hubs. `TO URL` targets a storage account.
Source: [Get started with SQL Managed Instance auditing](https://learn.microsoft.com/azure/azure-sql/managed-instance/auditing-configure)
</details>

### Q14
*Databases · single answer*

A security review flags that **Allow Azure services and resources to access this server** is enabled on an Azure SQL server. What is the risk?

- A. It allows connections from any Azure resource, including resources in other customers' subscriptions.
- B. It bypasses Entra-only authentication.
- C. It exposes the server to the whole Internet.
- D. It disables TDE.

<details markdown="1"><summary>Answer</summary>

**Answer: A.** The setting creates a 0.0.0.0 firewall rule that admits traffic from any Azure IP, not just your tenant. Authentication still applies, but the network layer is wide open to Azure. Use private endpoints or specific rules instead.
Source: [Azure SQL network access controls](https://learn.microsoft.com/azure/azure-sql/database/network-access-controls-overview)
</details>

### Q15
*Databases · single answer*

You want SQL vulnerability assessment on Azure SQL Database without managing a storage account for scan results. What should you choose?

- A. Classic configuration
- B. Defender for SQL servers on machines
- C. Microsoft Defender Vulnerability Management
- D. Express configuration

<details markdown="1"><summary>Answer</summary>

**Answer: D.** Express configuration stores results internally and is the default when you enable Defender for Azure SQL. Classic needs a storage account.
Source: [SQL vulnerability assessment express configuration](https://learn.microsoft.com/azure/defender-for-cloud/sql-azure-vulnerability-assessment-overview)
</details>

### Q16
*Networking · single answer*

VM1's NIC has an NSG with a rule that allows TCP 3389 from `Internet` at priority 100. VM1's subnet has an NSG with only the default rules. Can a user on the Internet RDP to VM1's public IP?

- A. No, because public IPs can't be used for RDP.
- B. Yes, because NIC rules override subnet rules.
- C. No, because the subnet NSG's DenyAllInBound default rule blocks it.
- D. Yes, because priority 100 is evaluated first.

<details markdown="1"><summary>Answer</summary>

**Answer: C.** Inbound traffic is evaluated by the subnet NSG first, then the NIC NSG, and must be allowed by both. The subnet NSG's default rules allow only VirtualNetwork and AzureLoadBalancer inbound, so Internet traffic hits DenyAllInBound (65500).
Source: [How network security groups filter traffic](https://learn.microsoft.com/azure/virtual-network/network-security-group-how-it-works)
</details>

### Q17
*Networking · single answer*

An NSG on `snet-app` has: priority 100 Allow TCP 22 from ASG `asg-admins`; priority 200 Deny TCP 22 from `VirtualNetwork`. VM-A (NIC in `asg-admins`) and VM-B (not in any ASG) are in the same VNet. Which statement is true?

- A. Both VMs can SSH into the subnet.
- B. Only VM-A can SSH into the subnet.
- C. Neither VM can SSH, because Deny rules win.
- D. Only VM-B can SSH, because ASG rules apply only to outbound traffic.

<details markdown="1"><summary>Answer</summary>

**Answer: B.** Rules are processed by priority; the first match stops processing. VM-A matches 100 (allow). VM-B skips 100 and matches 200 (deny).
Source: [Network security groups overview](https://learn.microsoft.com/azure/virtual-network/network-security-groups-overview)
</details>

### Q18
*Networking · single answer*

You try to add the NIC of a VM in `vnet-aks` to ASG `asg-web`, which is already used by NICs in `vnet-app`. The operation fails. Why?

- A. ASGs support a maximum of 10 NICs.
- B. All NICs in an ASG must be in the same virtual network as the first NIC added.
- C. The VNets aren't peered.
- D. ASGs can only be used in NIC-level NSGs.

<details markdown="1"><summary>Answer</summary>

**Answer: B.** An ASG's network interfaces must all be in the same VNet, and peering doesn't change that. Use separate ASGs per VNet or address prefixes.
Source: [Application security groups](https://learn.microsoft.com/azure/virtual-network/application-security-groups)
</details>

### Q19
*Networking · single answer*

The central network team must block inbound RDP from the Internet on 200 VNets across three regions, and application teams must not be able to override it with their own NSGs. What should you implement?

- A. An Azure Firewall in each region with a DNAT rule
- B. An Azure Virtual Network Manager security admin rule with action Deny, deployed to all three regions
- C. An Azure Policy that appends a deny rule to every NSG
- D. A security admin rule with action Allow

<details markdown="1"><summary>Answer</summary>

**Answer: B.** Security admin rules are evaluated before NSGs, and a Deny can't be overridden by an NSG. The configuration only takes effect after you deploy it to each target region. **Allow** would hand the decision back to the NSG.
Source: [Security admin rules in AVNM](https://learn.microsoft.com/azure/virtual-network-manager/concept-security-admins)
</details>

### Q20
*Networking · single answer*

A vulnerability scanner must reach TCP 443 on every VM in all spokes, even when an application team's NSG denies it. Which AVNM security admin rule action should you use?

- A. Deny
- B. Always Allow
- C. Allow with priority 4096
- D. Allow

<details markdown="1"><summary>Answer</summary>

**Answer: B.** Always Allow terminates evaluation and skips the NSG. Allow lets the NSG decide.
Source: [Security admin rules in AVNM](https://learn.microsoft.com/azure/virtual-network-manager/concept-security-admins)
</details>

### Q21
*Networking · single answer*

You use a Standard Virtual WAN with two hubs. All Internet-bound traffic and all private traffic (VNet-to-VNet and branch-to-VNet) must be inspected by Azure Firewall. What should you configure?

- A. NSG flow logs on all spokes
- B. Azure Firewall in each hub (secured virtual hub) and routing intent with Internet and private traffic policies
- C. A VPN gateway with forced tunneling
- D. A UDR with 0.0.0.0/0 on every spoke subnet

<details markdown="1"><summary>Answer</summary>

**Answer: B.** A secured virtual hub plus routing intent sends Internet and private traffic through the hub firewall without hand-managed route tables.
Source: [Virtual WAN routing intent and routing policies](https://learn.microsoft.com/azure/virtual-wan/how-to-routing-policies)
</details>

### Q22
*Networking · single answer*

Remote staff must connect with point-to-site VPN using their Microsoft Entra ID accounts, so Conditional Access MFA applies. Which configuration is required?

- A. SSTP tunnel type with certificate authentication
- B. OpenVPN tunnel type with Microsoft Entra ID authentication and the Azure VPN Client
- C. IKEv2 tunnel type with Microsoft Entra ID authentication
- D. IKEv2 tunnel type with RADIUS authentication

<details markdown="1"><summary>Answer</summary>

**Answer: B.** Entra ID authentication for P2S is supported only with the OpenVPN protocol and the Azure VPN Client.
Source: [About point-to-site VPN](https://learn.microsoft.com/azure/vpn-gateway/point-to-site-about)
</details>

### Q23
*Networking · single answer*

A compliance standard requires that a site-to-site VPN use IKEv2 with AES256, SHA256, DH Group 14 and PFS. The default proposals include weaker algorithms. What should you configure?

- A. A custom IPsec/IKE policy on the connection
- B. A different gateway SKU
- C. BGP on the local network gateway
- D. An NSG on GatewaySubnet

<details markdown="1"><summary>Answer</summary>

**Answer: A.** A custom IPsec/IKE policy on the connection restricts negotiation to exactly the algorithms you choose.
Source: [Configure custom IPsec/IKE connection policies](https://learn.microsoft.com/azure/vpn-gateway/ipsec-ike-policy-howto)
</details>

### Q24
*Networking · select three*

You'll replace a legacy VPN with Microsoft Entra Private Access so users reach an on-premises file server (SMB) and an RDP host, with MFA enforced per app. Which three actions should you perform?

- A. Publish both apps with Microsoft Entra application proxy only.
- B. Deploy an Azure VPN gateway in a hub VNet.
- C. Create per-app access (an enterprise application) for the file server and RDP host and target it with a Conditional Access policy.
- D. Install a Microsoft Entra private network connector on an on-premises server.
- E. Deploy the Global Secure Access client to user devices.

<details markdown="1"><summary>Answer</summary>

**Answer: C, D and E.** Private Access tunnels any TCP/UDP traffic from the GSA client through the connector, and per-app access lets Conditional Access apply per application. Application proxy alone only publishes web (HTTP/S) apps.
Source: [Learn about Microsoft Entra Private Access](https://learn.microsoft.com/entra/global-secure-access/concept-private-access)
</details>

### Q25
*Networking · single answer*

You run a case-search API behind a Standard Load Balancer in your subscription. Partner agencies in other tenants must reach it privately from their own VNets, without VNet peering. What should you deploy?

- A. Service endpoints on the partners' subnets
- B. VNet peering with each partner
- C. An Azure Private Link service on your load balancer; partners create private endpoints to it
- D. A private endpoint in your VNet

<details markdown="1"><summary>Answer</summary>

**Answer: C.** Private Link service publishes your own service; consumers create private endpoints that you approve (or auto-approve by subscription). Private endpoints alone are for consuming services.
Source: [What is Azure Private Link service](https://learn.microsoft.com/azure/private-link/private-link-service-overview)
</details>

### Q26
*Networking · single answer*

You created a private endpoint for a storage account and a `privatelink.blob.core.windows.net` zone linked to the hub VNet. Azure VMs resolve the private IP, but on-premises clients still resolve the public IP. What should you do?

- A. Enable the service endpoint on the GatewaySubnet.
- B. Create a public DNS A record pointing to the private IP.
- C. Add a hosts file entry on the storage account.
- D. Deploy an Azure DNS Private Resolver inbound endpoint and conditionally forward `blob.core.windows.net` from on-premises DNS to it.

<details markdown="1"><summary>Answer</summary>

**Answer: D.** On-premises DNS must forward the public zone (`blob.core.windows.net`) to a resolver inside Azure that can see the linked private zone. The private resolver's inbound endpoint is the managed way to do that.
Source: [Private endpoint DNS integration](https://learn.microsoft.com/azure/private-link/private-endpoint-dns-integration)
</details>

### Q27
*Networking · single answer*

You need outbound TLS inspection and signature-based intrusion detection and prevention for traffic leaving your hub. Which Azure Firewall SKU is the minimum?

- A. Premium
- B. Basic
- C. Standard
- D. Any SKU with Firewall Manager

<details markdown="1"><summary>Answer</summary>

**Answer: A.** TLS inspection, IDPS and full URL filtering are Premium-only. Standard has threat intelligence (alert and deny) and FQDN-based web categories. Basic has threat intelligence in alert mode only.
Source: [Azure Firewall features by SKU](https://learn.microsoft.com/azure/firewall/features-by-sku)
</details>

### Q28
*Networking · single answer*

You want an Azure Firewall **network** rule that allows TCP 1433 to `sql-partner.example.com` by FQDN. The rule never matches. What should you do?

- A. Move the rule to an application rule collection with protocol MSSQL.
- B. Enable DNS proxy on the firewall and set the VNets' DNS server to the firewall's private IP.
- C. Use the `Sql` service tag.
- D. Convert it to a DNAT rule.

<details markdown="1"><summary>Answer</summary>

**Answer: B.** FQDN filtering in network rules needs DNS proxy so the firewall resolves the same IPs as the clients. (Application rules do support MSSQL for Azure SQL FQDNs, but the question is about a network rule to a non-Azure host.)
Source: [Azure Firewall DNS settings](https://learn.microsoft.com/azure/firewall/dns-settings)
</details>

### Q29
*Networking · single answer*

An Azure Firewall policy has a network rule that allows TCP 443 from `10.21.0.0/16` to `*`, and an application rule that denies `*.badsite.example`. A VM in 10.21.1.0/24 browses to `https://www.badsite.example`. What happens?

- A. Denied, because deny rules always win
- B. Denied by the application rule
- C. Denied by threat intelligence by default
- D. Allowed by the network rule

<details markdown="1"><summary>Answer</summary>

**Answer: D.** Rule processing is DNAT, then network, then application. A network rule match stops processing, so the application rule is never evaluated. Use application rules for HTTP/S filtering.
Source: [Azure Firewall rule processing logic](https://learn.microsoft.com/azure/firewall/rule-processing)
</details>

### Q30
*Networking · single answer*

VM1 can't reach an on-premises server. You suspect a user-defined route is sending the traffic to an NVA that is down. Which Network Watcher tool confirms where the traffic is routed?

- A. Next hop
- B. Packet capture
- C. IP flow verify
- D. Effective security rules

<details markdown="1"><summary>Answer</summary>

**Answer: A.** Next hop shows the next hop type and IP (for example, VirtualAppliance 10.20.0.4) and the route table that set it. IP flow verify answers NSG allow/deny questions.
Source: [Network Watcher next hop](https://learn.microsoft.com/azure/network-watcher/next-hop-overview)
</details>

---

## Domain 1: Manage identity, access, and governance (20-25%)

### Q31
*PIM · single answer*

Global Administrator activations must require approval by two security leads, MFA, and a justification, and must last no more than 2 hours. Where do you configure this?

- A. Conditional Access policy targeting the Global Administrator role
- B. An access review for the Global Administrator role
- C. Entra ID > Roles and administrators > Global Administrator > Assignments
- D. PIM > Microsoft Entra roles > Settings > Global Administrator role settings

<details markdown="1"><summary>Answer</summary>

**Answer: D.** Activation requirements (max duration, MFA or auth context, justification, ticket, approval and approvers) are per-role PIM settings.
Source: [Configure Microsoft Entra role settings in PIM](https://learn.microsoft.com/entra/id-governance/privileged-identity-management/pim-how-to-change-default-settings)
</details>

### Q32
*PIM · single answer*

A team needs just-in-time access to Owner on two subscriptions **and** to a set of enterprise apps through one activation. What should you configure?

- A. An access package with no expiry
- B. PIM eligible assignment of Owner on each subscription
- C. A dynamic group based on department
- D. A security group assigned Owner and the apps, with members made eligible through PIM for Groups

<details markdown="1"><summary>Answer</summary>

**Answer: D.** PIM for Groups makes group membership (or ownership) eligible, so one activation grants everything the group has.
Source: [PIM for Groups](https://learn.microsoft.com/entra/id-governance/privileged-identity-management/concept-pim-for-groups)
</details>

### Q33
*Conditional Access · single answer*

You must enforce Conditional Access in a tenant that currently has security defaults enabled. What must you do first?

- A. Create the CA policies in report-only mode; security defaults are disabled automatically.
- B. Disable security defaults.
- C. Nothing; CA policies override security defaults.
- D. Purchase Entra ID P2.

<details markdown="1"><summary>Answer</summary>

**Answer: B.** Security defaults and Conditional Access can't be used together. You must turn security defaults off before enabling CA policies (CA needs P1).
Source: [Security defaults](https://learn.microsoft.com/entra/fundamentals/security-defaults)
</details>

### Q34
*Conditional Access · single answer*

You wrote a policy that blocks legacy authentication. You must measure its impact on real sign-ins for two weeks before enforcing it. What should you do?

- A. Set the policy state to Report-only and review sign-in logs and the insights workbook.
- B. Enable the policy for a pilot group.
- C. Use the What If tool daily.
- D. Turn on security defaults.

<details markdown="1"><summary>Answer</summary>

**Answer: A.** Report-only evaluates every real sign-in and logs the result without enforcing it. What If simulates one hypothetical sign-in at a time.
Source: [Report-only mode](https://learn.microsoft.com/entra/identity/conditional-access/concept-conditional-access-report-only)
</details>

### Q35
*Authentication · select three*

A CA policy requires the built-in **Phishing-resistant MFA** authentication strength for admins. Which three methods satisfy it?

- A. FIDO2 security key / passkey
- B. Microsoft Authenticator push with number matching
- C. SMS one-time code
- D. Certificate-based authentication (multifactor)
- E. Windows Hello for Business

<details markdown="1"><summary>Answer</summary>

**Answer: A, D and E.** Authenticator push is MFA but not phishing-resistant. SMS is neither phishing-resistant nor recommended.
Source: [Authentication strengths](https://learn.microsoft.com/entra/identity/authentication/concept-authentication-strengths)
</details>

### Q36
*Authentication · single answer*

A new hire must register a passkey on day one but has no password and no other method. What should the helpdesk issue?

- A. A FIDO2 key with a PIN set by IT
- B. A one-time SMS code
- C. A password reset link
- D. A Temporary Access Pass

<details markdown="1"><summary>Answer</summary>

**Answer: D.** A Temporary Access Pass is a time-limited passcode that satisfies strong auth so the user can register passwordless methods.
Source: [Temporary Access Pass](https://learn.microsoft.com/entra/identity/authentication/howto-authentication-temporary-access-pass)
</details>

### Q37
*Conditional Access · single answer*

Admins signed in to the Azure portal must reauthenticate every 4 hours. Which CA control do you use?

- A. Session: sign-in frequency
- B. Session: persistent browser session = Never
- C. Grant: require MFA
- D. Grant: require compliant device

<details markdown="1"><summary>Answer</summary>

**Answer: A.** Sign-in frequency sets how long before the user must sign in again.
Source: [Configure adaptive session lifetime](https://learn.microsoft.com/entra/identity/conditional-access/howto-conditional-access-session-lifetime)
</details>

### Q38
*Apps · single answer*

A background service with no signed-in user must read every user's calendar through Microsoft Graph. What permission type and consent are needed?

- A. Application `User.Read`, user consent
- B. Delegated `Calendars.Read`, user consent
- C. Application `Calendars.Read`, admin consent
- D. Delegated `Calendars.Read.Shared`, admin consent

<details markdown="1"><summary>Answer</summary>

**Answer: C.** No user means application permissions, and application permissions always need admin consent.
Source: [Permissions and consent overview](https://learn.microsoft.com/entra/identity-platform/permissions-consent-overview)
</details>

### Q39
*Consent · select two*

Users should be able to consent only to apps from verified publishers that request low-impact permissions. For anything else, users must be able to request access and have security staff approve it. Which two settings do you configure?

- A. Set every enterprise app to Assignment required = Yes
- B. User consent settings: Allow user consent for apps from verified publishers, for selected permissions, and classify low-impact permissions
- C. Disable app registration by users
- D. Admin consent workflow with designated reviewers
- E. User consent settings: Do not allow user consent

<details markdown="1"><summary>Answer</summary>

**Answer: B and D.** The consent policy allows the low-risk case, and the admin consent workflow gives users a request path for everything else.
Source: [Configure user consent](https://learn.microsoft.com/entra/identity/enterprise-apps/configure-user-consent), [Admin consent workflow](https://learn.microsoft.com/entra/identity/enterprise-apps/configure-admin-consent-workflow)
</details>

### Q40
*Apps · single answer*

A user consented to a malicious multi-tenant app. You must immediately stop the app from getting new tokens in your tenant, then review its grants. What should you do first?

- A. Rotate the app's client secret.
- B. In Enterprise applications, set Enabled for users to sign in? to No on the app's service principal.
- C. Delete the app registration.
- D. Reset the user's password.

<details markdown="1"><summary>Answer</summary>

**Answer: B.** You don't own a multi-tenant app's registration (it lives in the publisher's tenant). Disabling the service principal in your tenant blocks token issuance for it; then revoke its permission grants.
Source: [Disable how a user signs in for an application](https://learn.microsoft.com/entra/identity/enterprise-apps/disable-user-sign-in-portal), [Review permissions granted](https://learn.microsoft.com/entra/identity/enterprise-apps/manage-application-permissions)
</details>

### Q41
*Workload identity · single answer*

A GitHub Actions workflow deploys Bicep to Azure. You must remove the stored client secret. What should you configure?

- A. A certificate stored in the repo
- B. A federated identity credential on the app registration (or user-assigned managed identity) that trusts the repo and branch
- C. A longer-lived client secret stored in GitHub secrets
- D. A system-assigned managed identity on the GitHub runner

<details markdown="1"><summary>Answer</summary>

**Answer: B.** Workload identity federation lets GitHub's OIDC token be exchanged for an Entra token, with no secret to leak or rotate. GitHub-hosted runners can't have Azure managed identities.
Source: [Workload identity federation](https://learn.microsoft.com/entra/workload-id/workload-identity-federation)
</details>

### Q42
*Managed identities · single answer*

Twelve Function Apps and an AKS workload must use the same identity, which needs RBAC on a Key Vault before the apps are deployed. Apps are redeployed often. Which identity type?

- A. A user-assigned managed identity
- B. A service principal with a client secret
- C. System-assigned managed identity on each app
- D. The AKS kubelet identity

<details markdown="1"><summary>Answer</summary>

**Answer: A.** User-assigned identities are standalone resources: you pre-assign roles, share them across resources, and they survive redeployments. AKS workload identity also uses user-assigned identities.
Source: [Managed identity types](https://learn.microsoft.com/entra/identity/managed-identities-azure-resources/overview)
</details>

### Q43
*Key Vault · single answer*

A developer with **Contributor** on a key vault that uses the access policy model was able to read production secrets. How do you prevent this?

- A. Enable purge protection.
- B. Add a ReadOnly lock.
- C. Remove the developer's access policy.
- D. Switch the vault to the Azure RBAC permission model and grant data roles explicitly.

<details markdown="1"><summary>Answer</summary>

**Answer: D.** With access policies, anyone who can write the vault (Contributor) can add themselves an access policy. In the RBAC model, Contributor has no data-plane access and only role assigners can grant it.
Source: [Azure RBAC vs access policies](https://learn.microsoft.com/azure/key-vault/general/rbac-access-policy)
</details>

### Q44
*Key Vault · single answer*

A web app's managed identity must read secret values from an RBAC-enabled vault and nothing else. Which role?

- A. Key Vault Contributor
- B. Key Vault Secrets User
- C. Key Vault Reader
- D. Key Vault Secrets Officer

<details markdown="1"><summary>Answer</summary>

**Answer: B.** Secrets User reads secret contents. Key Vault Reader reads metadata only. Secrets Officer can create and delete. Key Vault Contributor is management plane only.
Source: [Key Vault RBAC built-in roles](https://learn.microsoft.com/azure/key-vault/general/rbac-guide)
</details>

### Q45
*Key Vault · single answer*

You enable customer-managed keys for a storage account using its system-assigned identity. Which role does the identity need on the key?

- A. Key Vault Administrator
- B. Key Vault Crypto Officer
- C. Key Vault Secrets User
- D. Key Vault Crypto Service Encryption User

<details markdown="1"><summary>Answer</summary>

**Answer: D.** It grants get, wrap and unwrap on keys, exactly what CMK for Storage, SQL TDE and disk encryption sets needs.
Source: [Customer-managed keys for Azure Storage](https://learn.microsoft.com/azure/storage/common/customer-managed-keys-configure-existing-account)
</details>

### Q46
*Key Vault · single answer*

A vault holds keys used for CMK encryption. You must ensure that a malicious admin who deletes the vault can't permanently destroy it during the retention period. What should you enable?

- A. Key rotation policy
- B. A CanNotDelete lock
- C. Purge protection
- D. Soft delete

<details markdown="1"><summary>Answer</summary>

**Answer: C.** Soft delete is always on, but anyone with purge permission could purge. Purge protection blocks purging until the retention period ends, and once enabled it can't be turned off.
Source: [Key Vault soft-delete and purge protection](https://learn.microsoft.com/azure/key-vault/general/soft-delete-overview)
</details>

### Q47
*Key Vault · single answer*

A vault allows access only from selected networks. Azure Backup must still back up VMs whose disks use keys from it. What should you enable?

- A. Public access from all networks
- B. Allow trusted Microsoft services to bypass this firewall
- C. The `enabledForTemplateDeployment` property
- D. A private endpoint for Azure Backup

<details markdown="1"><summary>Answer</summary>

**Answer: B.** Azure Backup is on the Key Vault trusted services list. `enabledForTemplateDeployment` is for ARM template secret retrieval, not backup.
Source: [Key Vault trusted services](https://learn.microsoft.com/azure/key-vault/general/overview-vnet-service-endpoints)
</details>

### Q48
*Key Vault · single answer*

You will create a new vault with Bicep using Key Vault API version `2026-02-01` and you don't set `enableRbacAuthorization`. Which permission model does the vault use?

- A. Azure RBAC
- B. None until set
- C. The model of the last vault created in the subscription
- D. Access policies

<details markdown="1"><summary>Answer</summary>

**Answer: A.** From API 2026-02-01, new vaults default to Azure RBAC. Set `enableRbacAuthorization: false` explicitly to use access policies. Older API versions retire on 2027-02-27.
Source: [Key Vault access control default](https://learn.microsoft.com/azure/key-vault/general/access-control-default)
</details>

### Q49
*Secrets · single answer*

You must find plaintext SSH private keys and connection strings left on Azure VMs and in cloud deployments, without installing agents, and see them in attack paths. What should you enable?

- A. Foundational CSPM
- B. Defender for Key Vault
- C. Microsoft Purview DSPM
- D. Defender CSPM (agentless scanning, including secrets)

<details markdown="1"><summary>Answer</summary>

**Answer: D.** Agentless secrets scanning for VMs and cloud deployments is a Defender CSPM capability (also in Defender for Servers Plan 2), and findings feed attack paths and security explorer.
Source: [Protect cloud deployment secrets](https://learn.microsoft.com/azure/defender-for-cloud/secrets-scanning-cloud-deployment)
</details>

### Q50
*Azure Policy · single answer*

Every storage account, including existing ones, must have a diagnostic setting that sends logs to `law-sc500-sec-cc`. Which policy effect, and what else is needed for existing accounts?

- A. Modify; a resource lock
- B. Audit; nothing else
- C. DeployIfNotExists; a managed identity on the assignment and a remediation task
- D. Deny; an exemption

<details markdown="1"><summary>Answer</summary>

**Answer: C.** DeployIfNotExists deploys the missing related resource. New resources are handled automatically; existing ones need a remediation task, which runs as the assignment's managed identity with the needed roles.
Source: [Remediate non-compliant resources](https://learn.microsoft.com/azure/governance/policy/how-to/remediate-resources)
</details>

### Q51
*Azure Policy · single answer*

Resources must inherit the `CostCenter` tag from their resource group, including existing resources. Which effect?

- A. DenyAction
- B. AuditIfNotExists
- C. Append
- D. Modify

<details markdown="1"><summary>Answer</summary>

**Answer: D.** Modify adds, replaces or removes tags and some properties and supports remediation tasks. Append can't remediate existing resources.
Source: [Azure Policy effects: Modify](https://learn.microsoft.com/azure/governance/policy/concepts/effect-modify)
</details>

### Q52
*Azure Policy · single answer*

Across 40 subscriptions, no one may delete a Log Analytics workspace, but configuration changes must still be allowed. New workspaces must be covered automatically. What should you use?

- A. An Azure Policy with the DenyAction effect on delete for `Microsoft.OperationalInsights/workspaces`, assigned at a management group
- B. A custom role without delete permission
- C. A ReadOnly lock on each workspace
- D. A CanNotDelete lock on each subscription

<details markdown="1"><summary>Answer</summary>

**Answer: A.** DenyAction blocks the delete action for matching resources at scale, while allowing writes. A subscription lock would block deleting everything.
Source: [Azure Policy effects: DenyAction](https://learn.microsoft.com/azure/governance/policy/concepts/effect-deny-action)
</details>

### Q53
*Locks · single answer*

After you apply a **ReadOnly** lock to a storage account, users report that the portal storage browser fails for account-key users. Why?

- A. ReadOnly disables the storage firewall.
- B. ReadOnly blocks the POST operation that lists account keys.
- C. ReadOnly locks block all reads.
- D. ReadOnly removes RBAC assignments.

<details markdown="1"><summary>Answer</summary>

**Answer: B.** Listing keys is a POST, which a ReadOnly lock blocks. Users relying on keys fail; Entra-authorized data access still works.
Source: [Lock resources: considerations](https://learn.microsoft.com/azure/azure-resource-manager/management/lock-resources)
</details>

### Q54
*Locks · single answer*

A user with **Contributor** on a resource group can't remove a CanNotDelete lock. Which built-in role could, with least privilege?

- A. Security Admin
- B. User Access Administrator
- C. Owner
- D. Storage Account Contributor

<details markdown="1"><summary>Answer</summary>

**Answer: B.** Managing locks needs `Microsoft.Authorization/locks/*`, held by Owner and User Access Administrator. UAA is less privileged than Owner over resources.
Source: [Lock resources](https://learn.microsoft.com/azure/azure-resource-manager/management/lock-resources)
</details>

### Q55
*RBAC · single answer*

Team leads must be able to grant **only** Storage Blob Data Reader to their team, and only on their resource group. What should you assign?

- A. Role Based Access Control Administrator on the resource group, with a condition that constrains the roles they can assign
- B. Owner on the resource group
- C. Storage Blob Data Owner
- D. User Access Administrator on the resource group

<details markdown="1"><summary>Answer</summary>

**Answer: A.** RBAC Administrator can manage role assignments, and conditions can restrict which roles and principals. Owner and UAA can assign any role.
Source: [Delegate Azure role assignment management with conditions](https://learn.microsoft.com/azure/role-based-access-control/delegate-role-assignments-overview)
</details>

### Q56
*Custom roles · single answer*

A custom Azure role must be usable in two specific subscriptions only. Which property controls that?

- A. `AssignableScopes`
- B. `NotActions`
- C. `Actions`
- D. `DataActions`

<details markdown="1"><summary>Answer</summary>

**Answer: A.** AssignableScopes lists the management groups, subscriptions or resource groups where the role can be assigned.
Source: [Azure custom roles](https://learn.microsoft.com/azure/role-based-access-control/custom-roles)
</details>

### Q57
*Backup · single answer*

A compromised Backup Contributor must not be able to disable soft delete or reduce retention on a Recovery Services vault without a second person's approval. What should you implement?

- A. Multi-user authorization with a Resource Guard in a separate subscription owned by the security team
- B. Cross-region restore
- C. A CanNotDelete lock on the vault
- D. Immutable vault in unlocked state

<details markdown="1"><summary>Answer</summary>

**Answer: A.** MUA requires permission on a Resource Guard (ideally in another subscription or tenant) for critical operations. Locks don't stop reducing retention.
Source: [Multi-user authorization for Azure Backup](https://learn.microsoft.com/azure/backup/multi-user-authorization-concept)
</details>

### Q58
*Regulatory compliance · single answer*

You want to assess subscriptions against PCI DSS v4 in Defender for Cloud. Only the Microsoft cloud security benchmark appears today, and only Foundational CSPM is on. What should you do?

- A. Enable Defender for Resource Manager.
- B. Assign the PCI DSS initiative in Azure Policy; it appears automatically under Foundational CSPM.
- C. Enable Defender CSPM, then add PCI DSS v4 in Environment settings > Security policies.
- D. Create a custom recommendation.

<details markdown="1"><summary>Answer</summary>

**Answer: C.** Adding standards beyond MCSB needs a paid Defender plan: Learn says any plan except Defender for Servers Plan 1 or Defender for APIs Plan 1, and Defender CSPM is the posture plan built for it. Foundational CSPM alone shows only MCSB.
Source: [Foundational vs Defender CSPM](https://learn.microsoft.com/azure/defender-for-cloud/concept-cloud-security-posture-management), [Assign regulatory compliance standards](https://learn.microsoft.com/azure/defender-for-cloud/update-regulatory-compliance-packages)
</details>

---

## Domain 3: Secure compute (20-25%)

### Q59
*AI · select two*

Before rolling out Microsoft 365 Copilot, you must find SharePoint sites shared with the whole organization and keep the riskiest ones out of Copilot answers immediately, without changing their permissions. Which two SharePoint Advanced Management features do you use?

- A. Site lifecycle inactive site policy
- B. Restricted Access Control on the risky sites
- C. Restricted Content Discovery on the risky sites
- D. Sensitivity label auto-labeling
- E. Data access governance report: Everyone except external users

<details markdown="1"><summary>Answer</summary>

**Answer: C and E.** The EEEU report lists the top sites shared org-wide in the last 28 days. Restricted Content Discovery hides a site from Copilot and org-wide search without touching permissions. Restricted Access Control *does* change who can access the site.
Source: [SAM features for Copilot readiness](https://learn.microsoft.com/sharepoint/get-ready-copilot-sharepoint-advanced-management)
</details>

### Q60
*AI · single answer*

You must identify which users paste sensitive information into Microsoft 365 Copilot and third-party generative AI sites, and deploy recommended policies in one click. Which tool?

- A. Foundry guardrails
- B. Defender for AI Services
- C. Microsoft Purview Data Security Posture Management (DSPM / DSPM for AI)
- D. Defender for Cloud Data and AI security dashboard

<details markdown="1"><summary>Answer</summary>

**Answer: C.** Purview DSPM covers Microsoft 365 and AI-app data risk, with AI observability, data risk assessments and one-click remediation policies. The Defender dashboard is for Azure data and AI resources.
Source: [Learn about Purview DSPM](https://learn.microsoft.com/purview/data-security-posture-management-learn-about)
</details>

### Q61
*AI · ordering*

You'll enable real-time protection for Copilot Studio agents in environment `Prod` using the Power Platform admin center flow. Put the steps in order.

1. In Power Platform admin center, go to Security > Threat detection > Additional threat detection, select `Prod`, and choose Set up.
2. Create a single-tenant Microsoft Entra app registration.
3. Add a federated identity credential to the app, with the issuer and the encoded subject for the provider endpoint.
4. Enter the app ID and the provider's endpoint URL, choose the error behaviour, and save.
5. Get the endpoint URL from the security provider (for Microsoft Defender, from the Defender portal).

<details markdown="1"><summary>Answer</summary>

**Answer: 5, 2, 3, 1, 4.** You need the endpoint first, because the federated credential's subject encodes it. Then register the app, add the FIC, and finally configure the environment in PPAC with the app ID and endpoint. Save fails if the app or FIC isn't set up.
Source: [Enable an external threat detection provider for Copilot Studio](https://learn.microsoft.com/microsoft-copilot-studio/external-security-provider)
</details>

### Q62
*AI · single answer*

Real-time protection is configured for a Copilot Studio environment. The threat detection endpoint doesn't respond within the time limit during an outage. With default settings, what happens to the agent's tool call?

- A. The tool call proceeds.
- B. The tool call is blocked.
- C. The agent is disabled.
- D. The agent retries for 30 seconds.

<details markdown="1"><summary>Answer</summary>

**Answer: A.** If no decision arrives within 1 second, the agent allows the action by default. Set error behaviour to **Block the query** to fail closed.
Source: [External threat detection provider](https://learn.microsoft.com/microsoft-copilot-studio/external-security-provider)
</details>

### Q63
*AI · single answer*

Your tenant used the original Microsoft Defender onboarding for Copilot Studio agent protection, with blocking enabled. What must you do to keep blocking after that onboarding retires on 2026-12-23?

- A. Re-create blocking rules under Settings > Security for AI > Policies & rules > Real-time protection, after disabling the old onboarding.
- B. Nothing; settings migrate automatically.
- C. Assign Conditional Access to every agent.
- D. Move the agents to a new environment.

<details markdown="1"><summary>Answer</summary>

**Answer: A.** Blocking settings don't migrate. Without an enabled blocking rule, agents run in audit mode after retirement.
Source: [Real-time agent protection during runtime](https://learn.microsoft.com/defender-cloud-apps/real-time-agent-protection-during-runtime)
</details>

### Q64
*AI · single answer*

All current and future agents created from the blueprint `bp-case-summarizer` must be blocked from accessing resources from outside compliant networks. What should the Conditional Access policy target?

- A. The Foundry project's managed identity
- B. The agent identity blueprint
- C. All users
- D. Each agent's user account

<details markdown="1"><summary>Answer</summary>

**Answer: B.** A policy that targets a blueprint applies to every agent identity created from it, including future ones. It doesn't cover the agents' user accounts.
Source: [Conditional Access for agents](https://learn.microsoft.com/entra/identity/conditional-access/agent-id)
</details>

### Q65
*AI · single answer*

A CA policy targets agent identity `agent-intake` and blocks high-risk sign-ins. The agent calls Microsoft Graph **on behalf of** a signed-in user. The policy doesn't apply. Why?

- A. Security defaults are on.
- B. CA doesn't support Microsoft Graph.
- C. Delegated (on-behalf-of) requests are evaluated against the user, not the agent identity.
- D. The agent uses a client secret.

<details markdown="1"><summary>Answer</summary>

**Answer: C.** For delegated access, CA evaluates the signed-in user. Agent identity policies apply to app-only access. (If security defaults were on, no CA would apply at all, but that's not the scenario.)
Source: [Conditional Access for agents](https://learn.microsoft.com/entra/identity/conditional-access/agent-id)
</details>

### Q66
*AI · single answer*

A business manager must be accountable for an agent identity's lifecycle and be able to disable it during an incident, but must not be able to change its credentials or settings. Which relationship should you assign?

- A. Owner
- B. Sponsor
- C. Manager
- D. Agent ID Administrator role

<details markdown="1"><summary>Answer</summary>

**Answer: B.** Sponsors hold business accountability (required for agent identities and blueprints), can disable and soft-delete, but can't modify settings or re-enable. Owners are technical admins.
Source: [Owners, sponsors, and managers](https://learn.microsoft.com/entra/agent-id/agent-owners-sponsors-managers)
</details>

### Q67
*AI · single answer*

You need to know which data and permissions an attacker would gain if the agent identity for the HR assistant were compromised. Where do you look?

- A. Entra sign-in logs
- B. Purview Activity Explorer
- C. Azure Advisor
- D. Microsoft Defender XDR AI agent inventory, then the agent's blast radius and attack paths

<details markdown="1"><summary>Answer</summary>

**Answer: D.** Defender XDR's AI agent inventory lets you assess an agent identity's blast radius (permissions, knowledge sources, blueprint) and the attack paths that a compromise opens.
Source: [Analyze AI identity risks using Defender XDR](https://learn.microsoft.com/training/modules/analyze-ai-identity-risks-defender-xdr/)
</details>

### Q68
*AI · select two*

In Azure API Management in front of Foundry model deployments, each subscription key must be limited to 5,000 tokens per minute, and token usage per caller must be charted in Azure Monitor. Which two policies?

- A. `llm-semantic-cache-store`
- B. `llm-emit-token-metric` with a dimension for subscription ID
- C. `rate-limit-by-key` with `calls="5000"`
- D. `quota-by-key` with `bandwidth="5000"`
- E. `llm-token-limit` with `counter-key="@(context.Subscription.Id)"`

<details markdown="1"><summary>Answer</summary>

**Answer: B and E.** `llm-token-limit` counts tokens (not calls) per key; `llm-emit-token-metric` sends token metrics with custom dimensions to Azure Monitor. `rate-limit-by-key` counts calls, and `quota-by-key` bandwidth is in kilobytes.
Source: [AI gateway capabilities in APIM](https://learn.microsoft.com/azure/api-management/genai-gateway-capabilities)
</details>

### Q69
*AI · single answer*

APIM must call a Foundry (Azure OpenAI) deployment without API keys. What should you configure?

- A. A client certificate on the Foundry resource
- B. IP filtering on the Foundry resource only
- C. APIM's managed identity with a data-plane role on the Foundry resource (for example, Cognitive Services OpenAI User), and the `authentication-managed-identity` policy
- D. A named value holding the API key

<details markdown="1"><summary>Answer</summary>

**Answer: C.** The import wizard for Foundry APIs sets up managed identity auth to the backend. The identity needs a data-plane role on the AI resource.
Source: [AI gateway capabilities](https://learn.microsoft.com/azure/api-management/genai-gateway-capabilities), [Authenticate with managed identity policy](https://learn.microsoft.com/azure/api-management/authentication-managed-identity-policy)
</details>

### Q70
*AI · single answer*

Defender for AI Services is on. SOC analysts complain that alerts about jailbreak attempts show masked prompt text. What should you change?

- A. In the AI services plan settings, turn on Enable user prompt evidence.
- B. Assign the analysts Foundry Owner.
- C. Enable diagnostic settings on the Foundry resource.
- D. Enable Defender CSPM.

<details markdown="1"><summary>Answer</summary>

**Answer: A.** Without prompt evidence, detection still runs but prompt content is masked in alerts.
Source: [Enable threat protection for AI services](https://learn.microsoft.com/azure/defender-for-cloud/ai-onboarding)
</details>

### Q71
*AI · single answer*

You want Foundry AI interactions to appear in Microsoft Purview for DLP and auditing by turning on **Enable data security for AI interactions** in the Defender for AI Services plan. What else is required?

- A. Defender for Storage
- B. Nothing; it's included in the plan.
- C. A Sentinel workspace
- D. A Microsoft Purview license, and calls that carry Entra user context

<details markdown="1"><summary>Answer</summary>

**Answer: D.** The Purview integration needs a separate Purview license. Learn says only calls with Entra ID user-context tokens (or explicit user context) are fully supported, and Foundry agent data isn't included.
Source: [Enable threat protection for AI services](https://learn.microsoft.com/azure/defender-for-cloud/ai-onboarding)
</details>

### Q72
*AI · single answer*

A Foundry agent calls a web search tool. Attackers plant instructions in web pages that the tool returns. Which guardrail control best addresses this?

- A. Hate/violence filter on user input
- B. Protected material (code) on output
- C. Groundedness on output
- D. Indirect attacks risk at the Tool response intervention point, with Annotate and block

<details markdown="1"><summary>Answer</summary>

**Answer: D.** Indirect prompt injection arrives in content the model ingests, here the tool response. Tool call and tool response intervention points apply to agents (preview).
Source: [Guardrails and controls overview](https://learn.microsoft.com/azure/foundry/guardrails/guardrails-overview)
</details>

### Q73
*AI · single answer*

An agent has no guardrail of its own. Its model deployment uses a custom guardrail `gr-strict`. Which guardrail protects the agent?

- A. `gr-strict`
- B. The project's default content filter
- C. `Microsoft.DefaultV2`
- D. None

<details markdown="1"><summary>Answer</summary>

**Answer: A.** An agent inherits its model deployment's guardrail unless it has its own; an agent guardrail fully overrides the model's.
Source: [Guardrails and controls overview](https://learn.microsoft.com/azure/foundry/guardrails/guardrails-overview)
</details>

### Q74
*AI · single answer*

A developer must build and test agents in an existing Foundry project. They must not create projects, deploy models or assign roles. Which built-in role?

- A. Foundry User (formerly Azure AI User)
- B. Contributor
- C. Foundry Owner
- D. Foundry Account Owner

<details markdown="1"><summary>Answer</summary>

**Answer: A.** Foundry User grants data actions to build in a project. Contributor has no data-plane access. Account Owner can create projects and manage models but has no data actions.
Source: [RBAC for Microsoft Foundry](https://learn.microsoft.com/azure/foundry/concepts/rbac-foundry)
</details>

### Q75
*AI · single answer*

The SOC wants one Defender for Cloud view of storage, databases and AI services, with sensitive data used for grounding and internet-exposed AI resources. Which prerequisite set gives full coverage?

- A. Defender CSPM with sensitive data discovery, Defender for Storage, Defender for Databases, and Defender for AI Services
- B. Foundational CSPM only
- C. Purview DSPM
- D. Defender for Servers Plan 2

<details markdown="1"><summary>Answer</summary>

**Answer: A.** That's the prerequisite list for full Data and AI security dashboard access.
Source: [Data and AI security dashboard](https://learn.microsoft.com/azure/defender-for-cloud/data-aware-security-dashboard-overview)
</details>

### Q76
*AI · single answer*

A Copilot Studio agent shared by an employee is found to expose confidential data. You must stop all users in the organization from using it. Where?

- A. Microsoft 365 admin center > Agents (Agent Registry): select the agent and Block
- B. Power Platform admin center > Data policies
- C. Entra admin center > Enterprise applications
- D. Defender for Cloud > Recommendations

<details markdown="1"><summary>Answer</summary>

**Answer: A.** Admins manage the agent lifecycle in the Microsoft 365 admin center: block, remove, and approve or reject publish requests.
Source: [Manage agents in the Microsoft 365 admin center](https://learn.microsoft.com/microsoft-365/admin/manage/manage-copilot-agents-integrated-apps)
</details>

### Q77
*VMs · single answer*

A Linux VM's temp disk and disk caches must be encrypted at rest, data between compute and storage must be encrypted, and you don't want any in-guest encryption agent. What should you enable?

- A. Server-side encryption with a customer-managed key only
- B. Azure Disk Encryption
- C. Encryption at host
- D. Confidential disk encryption on the data disks

<details markdown="1"><summary>Answer</summary>

**Answer: C.** Encryption at host covers temp disks and caches and encrypts the data flow, with no guest agent. SSE alone doesn't cover temp disks or caches. Confidential disk encryption is OS-disk only.
Source: [Disk encryption overview](https://learn.microsoft.com/azure/virtual-machines/disk-encryption-overview)
</details>

### Q78
*VMs · single answer*

A team plans to standardize on Azure Disk Encryption for new VMs in 2027. What should you advise?

- A. Use SSE with platform keys only; it covers temp disks.
- B. Use encryption at host instead; ADE retires on 2028-09-15, after which ADE disks fail to unlock on reboot.
- C. Proceed; ADE is the recommended option.
- D. Use BitLocker without Key Vault.

<details markdown="1"><summary>Answer</summary>

**Answer: B.** Learn announces ADE retirement on 2028-09-15 and recommends migrating to encryption at host.
Source: [Disk encryption overview](https://learn.microsoft.com/azure/virtual-machines/disk-encryption-overview)
</details>

### Q79
*VMs · select three*

Which three features make up Trusted launch for Azure VMs?

- A. Encryption at host
- B. Secure Boot
- C. vTPM
- D. Memory encryption with AMD SEV-SNP
- E. Integrity monitoring (boot attestation)

<details markdown="1"><summary>Answer</summary>

**Answer: B, C and E.** Hardware memory encryption is a confidential VM feature. Encryption at host is a separate disk option.
Source: [Trusted launch for Azure VMs](https://learn.microsoft.com/azure/virtual-machines/trusted-launch)
</details>

### Q80
*VMs · single answer*

Auditors require recordings of every administrative RDP/SSH session to VMs, and the jump service must have no public IP. Which Bastion SKU is the minimum?

- A. Premium
- B. Basic
- C. Developer
- D. Standard

<details markdown="1"><summary>Answer</summary>

**Answer: A.** Session recording and private-only deployment are Premium-only.
Source: [Bastion SKU comparison](https://learn.microsoft.com/azure/bastion/bastion-sku-comparison)
</details>

### Q81
*VMs · single answer*

Engineers want to use `az network bastion ssh` from their laptops' native SSH client and connect to VMs by IP address. You currently run Bastion Basic. What should you do?

- A. Downgrade to Developer.
- B. Upgrade to Standard (or Premium).
- C. Recreate the AzureBastionSubnet as /27.
- D. Nothing; Basic supports native client.

<details markdown="1"><summary>Answer</summary>

**Answer: B.** Native client and IP-based connection need Standard or Premium. Upgrades are in place; downgrades need delete and recreate; the subnet must be /26 or larger.
Source: [Bastion SKU comparison](https://learn.microsoft.com/azure/bastion/bastion-sku-comparison)
</details>

### Q82
*VMs · single answer*

You enabled Defender for Servers **Plan 1** on a single VM at resource level. The JIT VM access option is unavailable. Why?

- A. The VM must be deallocated first.
- B. JIT requires Bastion.
- C. JIT requires an Azure Firewall.
- D. JIT is a Plan 2 feature, and Plan 2 can only be enabled at subscription level.

<details markdown="1"><summary>Answer</summary>

**Answer: D.** JIT is in Plan 2. Plan 1 can be enabled per resource; Plan 2 can't (only disabled per resource).
Source: [Select a Defender for Servers plan](https://learn.microsoft.com/azure/defender-for-cloud/plan-defender-for-servers-select-plan)
</details>

### Q83
*VMs · single answer*

You must apply the same Azure Policy guest configuration baselines and Defender for Servers protection to EC2 instances in AWS. What is the foundation?

- A. Peer the AWS VPC to Azure.
- B. Deploy Azure Bastion into AWS.
- C. Connect the AWS account to Defender for Cloud and onboard the instances to Azure Arc (auto-provisioned by the connector).
- D. Install the Log Analytics agent on each EC2 instance.

<details markdown="1"><summary>Answer</summary>

**Answer: C.** Arc-enabled servers get Azure Policy, Machine Configuration and Defender for Servers. The AWS connector can auto-provision Arc. The Log Analytics agent is retired.
Source: [Connect AWS to Defender for Cloud](https://learn.microsoft.com/azure/defender-for-cloud/quickstart-onboard-aws), [Azure Arc-enabled servers](https://learn.microsoft.com/azure/azure-arc/servers/overview)
</details>

### Q84
*VMs · single answer*

A Machine Configuration policy that audits Windows password settings reports **not started** on Azure VMs. What is the most likely missing prerequisite?

- A. The Machine Configuration extension and a system-assigned managed identity on the VMs
- B. A Log Analytics workspace
- C. Defender for Servers Plan 2
- D. Azure Bastion

<details markdown="1"><summary>Answer</summary>

**Answer: A.** Azure VMs need the guest configuration extension and a system-assigned identity (there's a built-in initiative to deploy both). Arc servers have it built in.
Source: [Azure Machine Configuration overview](https://learn.microsoft.com/azure/governance/machine-configuration/overview)
</details>

### Q85
*Containers · select three*

Cluster administrators must use Entra ID accounts and Azure roles for `kubectl`, and nobody may use the static admin kubeconfig. Which three settings?

- A. Azure RBAC for Kubernetes authorization
- B. Kubenet network plugin
- C. Disable local accounts
- D. Enable the ACR admin user
- E. AKS-managed Microsoft Entra integration

<details markdown="1"><summary>Answer</summary>

**Answer: A, C and E.** Disabling local accounts removes the cluster-admin certificate path, so all access goes through Entra and Azure RBAC.
Source: [Disable local accounts in AKS](https://learn.microsoft.com/azure/aks/manage-local-accounts-managed-azure-ad), [Azure RBAC for Kubernetes](https://learn.microsoft.com/azure/aks/manage-azure-rbac)
</details>

### Q86
*Containers · ordering*

A pod must read a Key Vault secret with no credentials in the cluster, using workload identity. Put the steps in order.

1. Create a federated identity credential on the user-assigned identity for the cluster's OIDC issuer and the service account subject.
2. Enable the OIDC issuer and workload identity on the cluster.
3. Create a user-assigned managed identity and grant it Key Vault Secrets User.
4. Create a Kubernetes service account annotated with the identity's client ID, and label the pod to use workload identity.

<details markdown="1"><summary>Answer</summary>

**Answer: 2, 3, 1, 4.** The federated credential needs the OIDC issuer URL and the service account name/namespace, so the issuer must exist first. (Creating the identity in step 3 before step 2 is also fine; the fixed points are that step 1 comes after both, and step 4 comes last.)
Source: [Deploy and configure workload identity on AKS](https://learn.microsoft.com/azure/aks/workload-identity-deploy-cluster)
</details>

### Q87
*Containers · single answer*

You must reach ACR only through a private endpoint and disable public access. The registry is Standard tier. What is required?

- A. Create a service endpoint.
- B. Upgrade the registry to Premium.
- C. Enable the admin user.
- D. Enable anonymous pull.

<details markdown="1"><summary>Answer</summary>

**Answer: B.** Private endpoints and network rules for ACR need the Premium tier.
Source: [Connect privately to ACR](https://learn.microsoft.com/azure/container-registry/container-registry-private-link)
</details>

### Q88
*Containers · single answer*

Defender for Containers is enabled. You see posture recommendations, but no runtime threat alerts from AKS nodes. Which component is most likely missing?

- A. Agentless discovery for Kubernetes
- B. Azure Policy for Kubernetes
- C. The Defender sensor (DaemonSet)
- D. Registry vulnerability scanning

<details markdown="1"><summary>Answer</summary>

**Answer: C.** Runtime threat detection on nodes comes from the Defender sensor. Azure Policy for Kubernetes provides admission control and posture; agentless discovery gives inventory and posture.
Source: [Defender for Containers architecture](https://learn.microsoft.com/azure/defender-for-cloud/defender-for-containers-architecture)
</details>

### Q89
*App platform · single answer*

A web app sits behind your Azure Front Door profile. Requests must be accepted only from **your** Front Door instance. What should you configure on the app?

- A. VNet integration
- B. Client certificates
- C. An access restriction for service tag `AzureFrontDoor.Backend` only
- D. An access restriction for service tag `AzureFrontDoor.Backend` with an `X-Azure-FDID` header filter set to your Front Door ID

<details markdown="1"><summary>Answer</summary>

**Answer: D.** The service tag alone admits every customer's Front Door. The FDID header check pins it to your profile.
Source: [App Service access restrictions](https://learn.microsoft.com/azure/app-service/overview-access-restrictions)
</details>

### Q90
*App platform · single answer*

A web app must be reachable only from your VNet, and it must also call a SQL database over its private endpoint. Which pair of features?

- A. Service endpoints for both
- B. A private endpoint for inbound, and VNet integration for outbound
- C. Access restrictions for both
- D. VNet integration for both

<details markdown="1"><summary>Answer</summary>

**Answer: B.** Private endpoints control inbound; VNet integration controls outbound. VNet integration alone doesn't make the app private.
Source: [App Service networking features](https://learn.microsoft.com/azure/app-service/networking-features)
</details>

### Q91
*App platform · single answer*

A Logic App's HTTP action passes a partner API key. Anyone with Reader on the Logic App can see the key in run history. What should you do?

- A. Add a CanNotDelete lock.
- B. Enable Secure inputs and Secure outputs on the action, and store the key in Key Vault read with managed identity.
- C. Remove the trigger SAS.
- D. Enable diagnostic logs.

<details markdown="1"><summary>Answer</summary>

**Answer: B.** Secure inputs/outputs hide values in run history. Keeping the key in Key Vault removes it from the workflow definition.
Source: [Secure access and data in Logic Apps](https://learn.microsoft.com/azure/logic-apps/logic-apps-securing-a-logic-app)
</details>

### Q92
*App platform · single answer*

After enabling WAF on Application Gateway in Prevention mode, one managed rule blocks legitimate requests because of a specific form field. You must keep protection on for everything else. What should you do?

- A. Disable the whole OWASP rule group.
- B. Move the app to Front Door Standard.
- C. Add an exclusion for that request field (scoped to the rule if possible).
- D. Switch the policy to Detection mode.

<details markdown="1"><summary>Answer</summary>

**Answer: C.** Exclusions (or disabling one rule ID) remove the false positive while everything else stays in Prevention.
Source: [WAF exclusion lists](https://learn.microsoft.com/azure/web-application-firewall/ag/application-gateway-waf-configuration)
</details>

---

## Domain 4: Manage and monitor security posture (20-25%)

### Q93
*Defender CSPM · single answer*

You must see how an attacker could move from an internet-exposed VM with a critical vulnerability to a storage account holding sensitive data. Foundational CSPM is on. What do you need?

- A. Secure score
- B. Azure Advisor
- C. Defender CSPM attack path analysis
- D. Defender for Storage

<details markdown="1"><summary>Answer</summary>

**Answer: C.** Attack path analysis (and cloud security explorer) are Defender CSPM features, not Foundational.
Source: [Foundational vs Defender CSPM](https://learn.microsoft.com/azure/defender-for-cloud/concept-cloud-security-posture-management)
</details>

### Q94
*Defender CSPM · single answer*

You want an ad-hoc query: "VMs exposed to the internet that have high-severity vulnerabilities and a managed identity with access to a key vault." Which tool?

- A. Regulatory compliance dashboard
- B. Azure Resource Graph Explorer
- C. Workbook gallery
- D. Cloud security explorer

<details markdown="1"><summary>Answer</summary>

**Answer: D.** Cloud security explorer queries the security graph across exposure, vulnerabilities, identities and data (Defender CSPM).
Source: [Cloud security explorer](https://learn.microsoft.com/azure/defender-for-cloud/how-to-manage-cloud-security-explorer)
</details>

### Q95
*Defender CSPM · single answer*

Hundreds of recommendations have no owner. Every high-severity recommendation on resources tagged `env=prod` must be assigned to the resource owner tag value with a 14-day due date and email reminders. What should you configure?

- A. A Logic App workflow automation
- B. A security alert suppression rule
- C. A governance rule
- D. An Azure Policy exemption

<details markdown="1"><summary>Answer</summary>

**Answer: C.** Governance rules assign owners and due dates at scale, with notifications (Defender CSPM).
Source: [Drive remediation with governance rules](https://learn.microsoft.com/azure/defender-for-cloud/governance-rules)
</details>

### Q96
*Multicloud · single answer*

You must onboard all current and future accounts in an AWS Organization to Defender for Cloud. What do you connect, and what does AWS run?

- A. The AWS management account as an organization connector, which deploys CloudFormation stacks (StackSet) that create IAM roles trusted by Defender for Cloud
- B. AWS Security Hub only
- C. Each account individually, with an IAM user's access keys
- D. An Arc gateway in the AWS VPC

<details markdown="1"><summary>Answer</summary>

**Answer: A.** An organization-level connector on the management account auto-onboards member accounts. CloudFormation creates the roles, with no long-lived keys.
Source: [Connect AWS to Defender for Cloud](https://learn.microsoft.com/azure/defender-for-cloud/quickstart-onboard-aws)
</details>

### Q97
*Multicloud · single answer*

You must protect every GCP project in your organization, including new ones. What do you onboard?

- A. GKE clusters only
- B. The GCP organization, running the provided GCloud script to set up workload identity federation and service accounts
- C. A GCP service account key uploaded to Key Vault
- D. Each project separately

<details markdown="1"><summary>Answer</summary>

**Answer: B.** An organization-level GCP connector covers current and future projects, authenticating through workload identity federation.
Source: [Connect GCP to Defender for Cloud](https://learn.microsoft.com/azure/defender-for-cloud/quickstart-onboard-gcp)
</details>

### Q98
*Workload plans · single answer*

Which plan provides threat detection for unusual management operations such as mass role assignments or operations from a Tor exit node across a subscription?

- A. Defender CSPM
- B. Defender for Resource Manager
- C. Defender for Servers Plan 2
- D. Defender for Key Vault

<details markdown="1"><summary>Answer</summary>

**Answer: B.** Defender for Resource Manager monitors ARM management operations.
Source: [Defender for Resource Manager](https://learn.microsoft.com/azure/defender-for-cloud/defender-for-resource-manager-introduction)
</details>

### Q99
*Workload plans · select two*

Which two Defender for Servers capabilities require **Plan 2**?

- A. Core Defender Vulnerability Management
- B. File integrity monitoring
- C. Enabling the plan on a single VM at resource level
- D. Agentless scanning for machines
- E. Defender for Endpoint EDR integration

<details markdown="1"><summary>Answer</summary>

**Answer: B and D.** EDR and core MDVM are in both plans. Resource-level enablement is a Plan 1 capability.
Source: [Select a Defender for Servers plan](https://learn.microsoft.com/azure/defender-for-cloud/plan-defender-for-servers-select-plan)
</details>

### Q100
*MDVM · single answer*

Some Azure VMs show "Machines should have a vulnerability assessment solution" in Defender for Cloud, with Defender for Servers on. What is the built-in fix?

- A. Deploy the Qualys BYOL scanner.
- B. Enable Defender for Resource Manager.
- C. Make sure Defender for Servers settings have Vulnerability assessment for machines set to Microsoft Defender Vulnerability Management (and/or agentless scanning on), then remediate the recommendation.
- D. Install the Log Analytics agent.

<details markdown="1"><summary>Answer</summary>

**Answer: C.** MDVM is the integrated vulnerability scanner in Defender for Servers, delivered through Defender for Endpoint or agentless scanning.
Source: [Vulnerability scanning in Defender for Servers](https://learn.microsoft.com/azure/defender-for-cloud/auto-deploy-vulnerability-assessment)
</details>

### Q101
*EASM · single answer*

You start Defender EASM discovery with your domains as seeds. Which assets are billable?

- A. Nothing for the first year
- B. Every discovered asset
- C. Only assets marked Requires investigation
- D. Only assets in the Approved Inventory state

<details markdown="1"><summary>Answer</summary>

**Answer: D.** Only Approved Inventory assets (approved host:IP pairs, IPs and domains) are billable, after a 30-day free trial from the first EASM resource.
Source: [Understand billable assets](https://learn.microsoft.com/azure/external-attack-surface-management/understanding-billable-assets)
</details>

### Q102
*EASM · single answer*

You have Defender CSPM. Do you need a separate Defender EASM resource to include internet exposure in attack paths for your Azure resources?

- A. Only for AWS.
- B. No; Defender CSPM includes EASM-derived outside-in data for discovery, attack paths and cloud security explorer.
- C. Yes, always.
- D. Only if Sentinel is enabled.

<details markdown="1"><summary>Answer</summary>

**Answer: B.** The EASM integration is included in Defender CSPM with no extra license. You'd deploy standalone EASM to inventory your wider internet footprint (domains, shadow IT) and its dashboards.
Source: [EASM in Defender for Cloud](https://learn.microsoft.com/azure/defender-for-cloud/concept-easm)
</details>

### Q103
*Sentinel · single answer*

Tier-1 analysts must change incident status, assign incidents and add comments, but must not create analytics rules. Which role at the workspace's resource group?

- A. Microsoft Sentinel Reader
- B. Log Analytics Contributor
- C. Microsoft Sentinel Contributor
- D. Microsoft Sentinel Responder

<details markdown="1"><summary>Answer</summary>

**Answer: D.** Responder = Reader + manage incidents. Contributor adds content creation.
Source: [Roles and permissions in Sentinel](https://learn.microsoft.com/azure/sentinel/roles)
</details>

### Q104
*Sentinel · single answer*

An engineer must install Content hub solutions for Sentinel. Which role at the resource group level is required?

- A. Microsoft Sentinel Playbook Operator
- B. Microsoft Sentinel Contributor
- C. Security Reader
- D. Microsoft Sentinel Responder

<details markdown="1"><summary>Answer</summary>

**Answer: B.** Installing or updating Content hub solutions needs Sentinel Contributor at the resource group.
Source: [Roles and permissions in Sentinel](https://learn.microsoft.com/azure/sentinel/roles)
</details>

### Q105
*Sentinel automation · single answer*

When you create an automation rule, the playbook you want is greyed out with a permissions message. The playbook is in resource group `rg-sec-playbooks`. What fixes it?

- A. Assign yourself Logic App Contributor.
- B. Enable the playbook's system-assigned identity.
- C. Move the playbook into the workspace.
- D. Grant Microsoft Sentinel permissions on `rg-sec-playbooks` (the Sentinel service gets Microsoft Sentinel Automation Contributor), which needs Owner on that RG.

<details markdown="1"><summary>Answer</summary>

**Answer: D.** Automation rules run playbooks as the Sentinel service account, which needs explicit permission on the playbook's resource group. Automation Contributor is the role for that, not for users.
Source: [Roles and permissions in Sentinel](https://learn.microsoft.com/azure/sentinel/roles), [Automate and run playbooks](https://learn.microsoft.com/azure/sentinel/automation/run-playbooks)
</details>

### Q106
*Sentinel automation · single answer*

A playbook uses its system-assigned managed identity to add a comment and close incidents. Which role should the identity have on the Sentinel workspace?

- A. Logic App Operator
- B. Microsoft Sentinel Automation Contributor
- C. Microsoft Sentinel Responder
- D. Microsoft Sentinel Reader

<details markdown="1"><summary>Answer</summary>

**Answer: C.** Updating incidents needs Responder. Automation Contributor is for the Sentinel service account, not for playbook identities.
Source: [Authenticate playbooks to Sentinel](https://learn.microsoft.com/azure/sentinel/automation/authenticate-playbooks-to-sentinel)
</details>

### Q107
*Data connectors · single answer*

A firewall appliance can only send CEF over syslog. How do you get its events into Sentinel, and which table do they land in?

- A. Send to a Linux forwarder running rsyslog/syslog-ng with the Azure Monitor Agent and a DCR from the CEF via AMA connector; `CommonSecurityLog`
- B. Send directly to the Logs Ingestion API; `CEF_CL`
- C. Use the Log Analytics agent; `SecurityEvent`
- D. Install AMA on the appliance; `Syslog`

<details markdown="1"><summary>Answer</summary>

**Answer: A.** Appliances that can't run agents send to a Linux log forwarder with AMA. CEF lands in `CommonSecurityLog`; plain syslog lands in `Syslog`.
Source: [Ingest syslog and CEF with AMA](https://learn.microsoft.com/azure/sentinel/connect-cef-syslog-ama)
</details>

### Q108
*Data connectors · single answer*

2,000 domain-joined workstations already forward events to a Windows Event Collector (WEC) server with Windows Event Forwarding. You want those events in Sentinel with the least effort. What should you do?

- A. Install the Log Analytics agent on the WEC server.
- B. Install AMA on every workstation.
- C. Use the Windows Security Events via AMA connector on the WEC server; events land in `SecurityEvent`.
- D. Install AMA on the WEC server and use the Windows Forwarded Events connector with a DCR; events land in `WindowsEvent`.

<details markdown="1"><summary>Answer</summary>

**Answer: D.** Forwarded events are collected from the WEC server with AMA and stored in `WindowsEvent`.
Source: [Sentinel tables and connectors reference](https://learn.microsoft.com/azure/sentinel/sentinel-tables-connectors-reference), [Collect Windows events with AMA](https://learn.microsoft.com/azure/azure-monitor/vm/data-collection-windows-events)
</details>

### Q109
*Data connectors · single answer*

You must collect Windows security events from domain controllers with a balanced audit set that covers common investigation needs, using a DCR. Which event set?

- A. Common
- B. None; use Sysmon only
- C. All events
- D. Minimal

<details markdown="1"><summary>Answer</summary>

**Answer: A.** Common gives a standard audit trail at moderate volume. Minimal covers fewer scenarios; All is highest cost. Custom XPath queries are also possible.
Source: [Windows security event sets](https://learn.microsoft.com/azure/sentinel/windows-security-event-id-reference)
</details>

### Q110
*Custom logs · ordering*

An internal app must send JSON security events to Sentinel through the Logs Ingestion API into table `PathfinderAudit_CL`. Put the steps in order.

1. Create a data collection rule that maps the incoming stream (with an optional KQL transformation) to `PathfinderAudit_CL`.
2. Create the DCR-based custom table `PathfinderAudit_CL` in the workspace.
3. Assign the app's identity the **Monitoring Metrics Publisher** role on the DCR.
4. The app posts to the DCR's ingestion endpoint (or a DCE) with an Entra token.

<details markdown="1"><summary>Answer</summary>

**Answer: 2, 1, 3, 4.** The DCR references the table, the identity needs Monitoring Metrics Publisher on the DCR to send data, and then the app sends.
Source: [Logs Ingestion API tutorial](https://learn.microsoft.com/azure/azure-monitor/logs/tutorial-logs-ingestion-portal)
</details>

### Q111
*Retention · single answer*

Firewall logs must support real-time detections for 90 days and be kept for 7 years for compliance at the lowest cost. What should you configure for the table?

- A. Analytics (interactive) retention 90 days, with total retention of 7 years in the data lake tier
- B. Analytics retention 7 years
- C. Export to a storage account only
- D. Basic logs with 90 days

<details markdown="1"><summary>Answer</summary>

**Answer: A.** Analytics tier serves detections; total retention up to 12 years in the lake tier is low-cost and still queryable with KQL jobs. Analytics retention maxes out at 2 years.
Source: [Manage tables, tiers and retention](https://learn.microsoft.com/azure/sentinel/manage-table-tiers-retention)
</details>

### Q112
*Purview Audit · select two*

An analyst must search Microsoft Purview audit records for Copilot and SharePoint activity from the Defender portal. Which two are required?

- A. Security Copilot owner
- B. Auditing turned on in Microsoft Purview
- C. Microsoft Sentinel Contributor
- D. Defender for Cloud Apps license
- E. The View-Only Audit Logs or Audit Logs role

<details markdown="1"><summary>Answer</summary>

**Answer: B and E.** The Defender portal Audit page needs auditing enabled in Purview and an audit role (in Compliance Management or Organization Management by default).
Source: [Search the audit log in Defender XDR](https://learn.microsoft.com/defender-xdr/microsoft-xdr-auditing)
</details>

### Q113
*Security Copilot · single answer*

An older Security Copilot tenant still has the **Everyone** group as Copilot contributor. You must restrict use to the SOC team. What should you do, and what is the side effect?

- A. Remove Everyone; Security Copilot automatically assigns all Security Readers.
- B. Use Conditional Access to block non-SOC users.
- C. Add the SOC group as contributor and remove Everyone; once removed, Everyone can't be reassigned.
- D. Make the SOC team Copilot owners.

<details markdown="1"><summary>Answer</summary>

**Answer: C.** Learn recommends replacing Everyone with a scoped group; after removal, Everyone can't be re-added. Making everyone owners violates least privilege.
Source: [Understand authentication in Security Copilot](https://learn.microsoft.com/copilot/security/authentication)
</details>

### Q114
*Security Copilot · single answer*

An analyst is a Copilot contributor. Prompts about Sentinel incidents return nothing, while Defender XDR prompts work. What is the most likely cause?

- A. The analyst lacks a Sentinel role (such as Microsoft Sentinel Reader) on the workspace; Copilot uses on-behalf-of access.
- B. The workspace has insufficient SCUs.
- C. The Sentinel plugin needs Copilot owner.
- D. Sentinel isn't supported by Security Copilot.

<details markdown="1"><summary>Answer</summary>

**Answer: A.** Security Copilot never exceeds the user's own permissions. The user needs the plugin's product role. Sentinel's plugin is also configured per user.
Source: [Understand authentication in Security Copilot](https://learn.microsoft.com/copilot/security/authentication)
</details>

### Q115
*Security Copilot · single answer*

Your organization has 2,500 paid Microsoft 365 E5 licenses and receives the Security Copilot inclusion. How many SCUs per month are included?

- A. 2,500
- B. 400
- C. 10,000
- D. 1,000

<details markdown="1"><summary>Answer</summary>

**Answer: D.** 400 SCUs per 1,000 paid licenses, prorated: 2,500 / 1,000 × 400 = 1,000. The cap is 10,000 per month, it resets monthly with no rollover, and overage is pay-as-you-go at $6 per SCU.
Source: [Security Copilot for M365 E5 and E7](https://learn.microsoft.com/copilot/security/security-copilot-inclusion)
</details>

### Q116
*Security Copilot · single answer*

A non-E5 organization will provision Security Copilot capacity. The engineer is Security Administrator in Entra ID but only Reader on the subscription. What else does the engineer need?

- A. Copilot owner
- B. Contributor or Owner on the subscription or resource group for the capacity resource
- C. Global Administrator
- D. Nothing

<details markdown="1"><summary>Answer</summary>

**Answer: B.** Capacity is an Azure resource: provisioning needs Azure Contributor or Owner plus Security Administrator or higher in the tenant.
Source: [Understand authentication in Security Copilot](https://learn.microsoft.com/copilot/security/authentication)
</details>

---

## Case studies (mixed domains)

Give yourself 25 minutes for both. On the real exam, case studies come in their own section, and you can't go back to them after you leave.

### Case study 1: Harbourline Community Services

**Overview.** Harbourline is a fictional nonprofit with 900 staff in Canada. It runs a case-management app on Azure App Service (Canada Central), an Azure SQL Database, a storage account for scanned documents, and a hub-spoke network with Azure Firewall Standard in the hub. Staff use Microsoft 365 E5. Administrators use Entra ID P2.

**Requirements.**

- R1. The App Service app must be reachable only from staff on the corporate network or the Global Secure Access client. It must read SQL and storage only over private IPs.
- R2. No credentials may be stored in app settings.
- R3. Database administrators must not be able to read client health numbers. Reports must still filter by exact health number.
- R4. Uploaded documents must be scanned for malware, and infected files moved automatically.
- R5. All admin access to Azure must be just-in-time with approval.
- R6. Security events from the firewall, SQL and Entra ID must be in Microsoft Sentinel, with 2 years of searchable data and 7 years of retained data.

### Q117
*Case 1 · select two*

Which two features meet R1 and R2 for the App Service app?

- A. A private endpoint for the app, plus VNet integration for outbound calls to SQL and storage private endpoints
- B. Access restrictions allowing the `AzureCloud` service tag
- C. A system-assigned managed identity with Key Vault references and Entra auth to SQL and storage
- D. Service endpoints from the app to SQL
- E. Storing the SQL connection string in a slot setting

<details markdown="1"><summary>Answer</summary>

**Answer: A and C.** Private endpoint covers private inbound and VNet integration covers private outbound (R1). Managed identity removes stored credentials (R2). Service endpoints don't give private IPs, and the `AzureCloud` tag would admit all of Azure.
Source: [App Service networking features](https://learn.microsoft.com/azure/app-service/networking-features), [Key Vault references](https://learn.microsoft.com/azure/app-service/app-service-key-vault-references)
</details>

### Q118
*Case 1 · single answer*

Which feature meets R3?

- A. Row-level security
- B. Dynamic data masking
- C. Always Encrypted with deterministic encryption on the health number column
- D. TDE with customer-managed key

<details markdown="1"><summary>Answer</summary>

**Answer: C.** Only Always Encrypted hides plaintext from DBAs; deterministic encryption allows exact-match filtering.
Source: [Always Encrypted](https://learn.microsoft.com/sql/relational-databases/security/encryption/always-encrypted-database-engine)
</details>

### Q119
*Case 1 · single answer*

Which combination meets R4 with the least custom code?

- A. Defender for Servers on the App Service plan
- B. Microsoft Purview DLP on the storage account
- C. A Function that downloads every blob and scans it with an open-source engine
- D. Defender for Storage with malware scanning on upload, and an Event Grid subscription to scan results that triggers a Logic App to move infected blobs

<details markdown="1"><summary>Answer</summary>

**Answer: D.** Built-in on-upload scanning plus event-driven response is the documented pattern.
Source: [What is Defender for Storage](https://learn.microsoft.com/azure/defender-for-cloud/defender-for-storage-introduction)
</details>

### Q120
*Case 1 · single answer*

For R6, which table configuration and connectors are correct?

- A. Analytics retention 2 years and total retention 7 years (data lake) on the firewall, SQL audit and sign-in tables; connectors: Azure Firewall (diagnostic settings), Azure SQL auditing to the workspace, Microsoft Entra ID
- B. Basic logs for everything, 2 years
- C. Data lake only for all tables
- D. Analytics retention 7 years on all tables

<details markdown="1"><summary>Answer</summary>

**Answer: A.** Analytics (searchable) maxes out at 2 years; total retention up to 12 years lives in the lake tier. Data-lake-only tables can't drive real-time detections.
Source: [Manage tables, tiers and retention](https://learn.microsoft.com/azure/sentinel/manage-table-tiers-retention)
</details>

### Case study 2: Tailwater Analytics AI rollout

**Overview.** Tailwater is a fictional analytics firm rolling out Microsoft 365 Copilot to 3,000 users (Microsoft 365 E5 plus Agent 365) and building a customer-facing Foundry agent that is published through Azure API Management. Business units build Copilot Studio agents in three Power Platform environments.

**Requirements.**

- T1. Before Copilot rollout, find oversharing and stop high-risk sites from showing up in Copilot.
- T2. The Foundry agent must block jailbreaks and injected instructions in tool output.
- T3. Each APIM subscription is limited to 20,000 tokens per minute; APIM must not use keys to reach Foundry.
- T4. Copilot Studio agents in all three environments must have tool calls inspected and blocked in real time.
- T5. SOC needs runtime alerts for attacks on the Foundry deployment, with the prompt text in alerts.

### Q121
*Case 2 · select two*

Which two actions meet T1?

- A. Run SharePoint Advanced Management data access governance reports (EEEU, sharing links) and a Purview DSPM data risk assessment
- B. Apply Foundry guardrails to Microsoft 365 Copilot
- C. Apply Restricted Content Discovery to the high-risk sites
- D. Create an AVNM security admin rule
- E. Enable Defender for AI Services

<details markdown="1"><summary>Answer</summary>

**Answer: A and C.** Reports and assessments find the oversharing; Restricted Content Discovery removes sites from Copilot results without changing permissions.
Source: [SAM for Copilot readiness](https://learn.microsoft.com/sharepoint/get-ready-copilot-sharepoint-advanced-management)
</details>

### Q122
*Case 2 · single answer*

Which configuration meets T2?

- A. An APIM `ip-filter` policy
- B. Default `Microsoft.DefaultV2` on the model only, with Annotate
- C. A guardrail assigned to the agent with User prompt attacks on User input and Indirect attacks on Tool response, action Annotate and block
- D. Defender for AI Services only

<details markdown="1"><summary>Answer</summary>

**Answer: C.** Prompt Shields for direct attacks on input, indirect attacks on tool responses, with blocking. Annotate-only doesn't block, and Defender for AI detects rather than prevents.
Source: [Guardrails and controls overview](https://learn.microsoft.com/azure/foundry/guardrails/guardrails-overview)
</details>

### Q123
*Case 2 · single answer*

How do you meet T4?

- A. Conditional Access on Copilot Studio
- B. An APIM policy in front of Copilot Studio
- C. Configure Additional threat detection in each of the three environments (or use Defender's Security for AI real-time protection rules scoped to the agents)
- D. One Power Platform tenant-wide setting

<details markdown="1"><summary>Answer</summary>

**Answer: C.** The PPAC setting is per environment, with no tenant-wide switch, and new environments need it too. The newer Defender experience manages rules centrally under Security for AI.
Source: [External threat detection provider](https://learn.microsoft.com/microsoft-copilot-studio/external-security-provider), [Real-time agent protection](https://learn.microsoft.com/defender-cloud-apps/real-time-agent-protection-during-runtime)
</details>

### Q124
*Case 2 · select two*

Which two settings meet T3 and T5?

- A. Diagnostic logs from APIM to storage
- B. `rate-limit-by-key calls="20000"`
- C. Foundry Owner for the SOC team
- D. `llm-token-limit tokens-per-minute="20000" counter-key="@(context.Subscription.Id)"` with APIM managed identity auth to Foundry
- E. Defender for AI Services enabled on the subscription with user prompt evidence on

<details markdown="1"><summary>Answer</summary>

**Answer: D and E.** Token-based limits per subscription and keyless backend auth (T3); runtime AI threat alerts with prompt evidence (T5).
Source: [AI gateway capabilities](https://learn.microsoft.com/azure/api-management/genai-gateway-capabilities), [Enable threat protection for AI services](https://learn.microsoft.com/azure/defender-for-cloud/ai-onboarding)
</details>
