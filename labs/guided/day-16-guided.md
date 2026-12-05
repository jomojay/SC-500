# Day 16 Guided Lab: ACR and AKS security baseline

> Companion to [`labs/day-16-aks-acr-baseline.md`](../day-16-aks-acr-baseline.md). Every objective in that lab is covered here as portal steps, a verification after each step, a failure test matrix, a Bicep replay and a stop/teardown plan.
> Checked against Microsoft Learn on **2026-12-05**. Portal labels drift over time. If a label differs, search the blade for the setting name used here, and use the CLI verification under each step to prove the end state.
> **Days 16, 17 and 18 share one cluster and one registry.** You build them today, stop the cluster tonight, start it on Day 17, and delete everything at the end of Day 18.

| | |
|---|---|
| **Time** | 2 to 2.5 hours |
| **Region** | Canada Central (`canadacentral`) |
| **Estimated cost** | **About US$1.50 today**, then about **US$1/day while the cluster is stopped** (disk, load balancer, public IP, ACR). Days 16 to 18 together: **about US$6**, inside the US$26 cap for the three days. Details in [Budget](#budget-and-cost-estimate). |
| **Biggest risk** | Forgetting `az aks stop` tonight. A running node costs about **US$2.30/day** for nothing, and the load balancer, disk and IP keep billing until Day 18 teardown either way. |

---

## Contents

0. [Prep and pre-flight checks (20 min)](#part-0-prep-and-pre-flight-checks-20-min)
1. [Azure Container Registry (20 min)](#part-1-azure-container-registry-20-min)
2. [Create the AKS cluster (25 min, mostly waiting)](#part-2-create-the-aks-cluster-25-min)
3. [Prove identity, Azure RBAC and AcrPull (15 min)](#part-3-prove-identity-azure-rbac-and-acrpull-15-min)
4. [Deploy frontend and api (10 min)](#part-4-deploy-frontend-and-api-10-min)
5. [Pod Security Admission: restricted (10 min)](#part-5-pod-security-admission-restricted-10-min)
6. [Network policy: default deny, then allow (20 min)](#part-6-network-policy-default-deny-then-allow-20-min)
7. [Azure RBAC vs Kubernetes RBAC (optional, 10 min)](#part-7-azure-rbac-vs-kubernetes-rbac-optional-10-min)
8. [Failure test matrix](#part-8-failure-test-matrix)
9. [Stop the cluster and cost check](#part-9-stop-the-cluster-and-cost-check)
10. [Bicep replay](#part-10-bicep-replay)
11. [Production notes](#part-11-production-notes) · [Troubleshooting](#troubleshooting) · [Evidence checklist](#evidence-checklist) · [Sources](#sources)

---

## Objective map

| Lab objective (from `day-16-aks-acr-baseline.md`) | Where it is done | Evidence |
|---|---|---|
| Low-cost ACR, admin user disabled, Entra RBAC | 1.1, 1.2 | `adminUserEnabled: false`, `az acr credential show` error |
| Import one tiny trusted image (no Docker) | 1.3 | `az acr repository show-tags` output |
| Review repository permissions, network controls, retention, Defender scanning dependencies | 1.4 | Filled-in decision table |
| AKS Free tier, one small system node | 2.1, 2.2 | `sku.tier: Free`, 1 node |
| Entra integration + Azure RBAC (local accounts off) | 2.2, 3.1, 3.2 | `aadProfile.enableAzureRbac: true`, `--admin` refused |
| OIDC issuer + Workload Identity | 2.2, 3.1 | `oidcIssuerProfile.enabled: true`, `securityProfile.workloadIdentity.enabled: true` |
| Azure CNI Overlay powered by Cilium | 2.2, 3.1 | `networkPluginMode: overlay`, `networkDataplane: cilium` |
| Defender profile deferred to Day 18 | 2.2 | `securityProfile.defender: null` |
| Kubelet identity has only `AcrPull` on the registry | 3.3 | Role list for the kubelet identity, `az aks check-acr` |
| Deploy `frontend` and `api` into a namespace | Part 4 | `kubectl get pods` + frontend log "api OK" |
| Namespace labelled restricted PSA; privileged pod rejected | Part 5 | `Forbidden ... violates PodSecurity "restricted:latest"` |
| Default-deny, then allow frontend to API on the app port + DNS | 6.3 | `kubectl get netpol` + frontend still "api OK" |
| Unapproved pod cannot reach the API | 6.2 (before) and 6.4 (after) | wget success before, timeout after |
| Security discussion (Kubernetes RBAC vs Azure RBAC, admin creds, Free tier costs) | Part 7, Part 11 | Notes in the evidence log |
| `az aks stop`, no unnecessary LBs or public IPs | Part 9 | `powerState: Stopped`, public IP list |

---

## Budget and cost estimate

Prices are Linux pay-as-you-go list prices for Canada Central, checked on 2026-12-05. Confirm the node price on the portal's **Review + create** page before you select **Create**.

| Item | Price used | Lab usage | Estimate |
|---|---|---|---:|
| AKS control plane, **Free tier** | US$0 (no uptime SLA) | Days 16 to 18 | US$0 |
| System node **Standard_D2as_v5** (2 vCPU, 8 GiB) | about **US$0.096/hr** | about 3 h today | US$0.30 |
| OS disk, **32 GB Premium SSD (P4)** | about US$5.50/month, about US$0.18/day (bills even when stopped) | 3 days | US$0.55 |
| Standard Load Balancer (AKS outbound rule) | about US$0.025/hr, about US$0.60/day (plan on it billing while stopped) | 3 days | US$1.80 |
| Standard public IP (outbound) | about US$0.005/hr | 3 days | US$0.36 |
| ACR **Basic** | about US$0.167/day | 3 days | US$0.50 |
| Log Analytics / Container insights | **Not enabled** today | | US$0 |
| **Day 16 on the day** | | | **about US$1.50** |
| **Days 16 to 18 standing cost** (excluding Day 17/18 run hours) | | | **about US$3.50** |

**Why this node size?** AKS does not support B-series (burstable) VMs for system node pools, and system pools need at least 2 vCPU and 4 GB. `Standard_D2as_v5` (about US$0.096/hr) is a few cents per hour more than the 4 GB `Standard_D2als_v6` (about US$0.090/hr), but the extra 4 GiB leaves room for Cilium, the Key Vault CSI driver (Day 17) and the Defender sensor (Day 18) on a single node. A 4 GB node usually ends up with pods stuck in `Pending` by Day 18.

**Why 32 GB OS disk?** The default is 128 GB (P10, about US$20/month). 32 GB (P4) is enough for a lab node and cuts the disk cost by about 70%.

**Rules for this lab**

1. Run the [cost checkpoint](../../docs/cost-control.md#daily-cost-checkpoint) at the start and end.
2. Never create a Kubernetes `Service` of type `LoadBalancer` today. Every test uses `ClusterIP` and `kubectl exec`, so no extra public IP appears.
3. Run `az aks stop` before you write up evidence (Part 9).

---

## Architecture you will build

```mermaid
flowchart LR
    subgraph RGAKS["rg-sc500-aks-cc"]
      ACR["ACR Basic acrsc500SUFFIX<br/>admin user OFF<br/>pathfinder/api:v1, pathfinder/frontend:v1"]
      subgraph AKS["AKS Free aks-sc500-cc<br/>Entra ID + Azure RBAC, local accounts OFF<br/>OIDC issuer + Workload Identity<br/>Azure CNI Overlay + Cilium"]
        subgraph NS["namespace pathfinder (PSA enforce=restricted)"]
          FE["frontend"] -->|"TCP 8080 only"| API["api (ClusterIP)"]
          INT["intruder (test)"] -.->|"blocked by policy"| API
        end
      end
    end
    subgraph CORE["rg-sc500-core-cc"]
      SN["vnet-aks / snet-aks (nodes)"]
    end
    AKS -->|"kubelet identity: AcrPull only"| ACR
    AKS --- SN
    YOU["You (Cloud Shell, Entra token via kubelogin)"] -->|"Azure RBAC for Kubernetes"| AKS
```

Pods get IPs from the overlay range (`10.244.0.0/16` by default), not from `snet-aks`. Only the node uses a subnet IP. That is why one `/23` subnet is plenty.

---

## Part 0: Prep and pre-flight checks (20 min)

### 0.1 Cost checkpoint
**Cost Management > Cost analysis > Daily costs.** Fill in the checkpoint block in your evidence log. Confirm that nothing from Days 14 and 15 (VM, Bastion, public IPs) is still billing.

### 0.2 Cloud Shell variables
Open **Cloud Shell (Bash)** and save variables to a file (Days 17 and 18 reuse it):

```bash
cat > ~/d16.env <<'EOF'
export LOC=canadacentral
export RG_AKS=rg-sc500-aks-cc
export RG_CORE=rg-sc500-core-cc
export SUFFIX=CHANGE_ME          # 6 lowercase letters/digits; reuse your Day 13 suffix if you like
export ACR=acrsc500$SUFFIX
export AKS=aks-sc500-cc
export VNET_AKS=vnet-aks
export SNET_AKS=snet-aks
export ME_OID=$(az ad signed-in-user show --query id -o tsv)
EOF
nano ~/d16.env      # replace CHANGE_ME
source ~/d16.env    # run again every time Cloud Shell restarts
```

Get the lab files (manifests and Bicep):

```bash
cd ~ && git clone https://github.com/jomojay/SC-500.git 2>/dev/null || (cd SC-500 && git pull)
ls ~/SC-500/IaC/day-16-aks-baseline/k8s ~/SC-500/IaC/day-16-aks-baseline/k8s/tests
```

### 0.3 Pre-flight checks (each one avoids a failed create)

```bash
source ~/d16.env
# 1. Resource providers registered
for p in Microsoft.ContainerService Microsoft.ContainerRegistry; do
  echo "$p: $(az provider show -n $p --query registrationState -o tsv)"; done
#    If either says NotRegistered:  az provider register -n <name> --wait

# 2. vCPU quota: you need 2 free vCPUs in the DASv5 family and in Total Regional
az vm list-usage -l $LOC --query "[?contains(name.value,'DASv5') || name.value=='cores'].{name:localName,used:currentValue,limit:limit}" -o table

# 3. The Day 6 AKS subnet exists, and no route table is attached to it
az network vnet subnet show -g $RG_CORE --vnet-name $VNET_AKS -n $SNET_AKS \
  --query "{prefix:addressPrefix, nsg:networkSecurityGroup.id, routeTable:routeTable.id}" -o jsonc

# 4. The NSG on snet-aks has no custom outbound DENY that would break node bootstrap
az network nsg rule list -g $RG_CORE --nsg-name nsg-aks \
  --query "[?direction=='Outbound'].{name:name,access:access,prio:priority,dest:destinationAddressPrefix,ports:destinationPortRange}" -o table

# 5. kubectl and kubelogin are available in Cloud Shell
kubectl version --client=true -o yaml | grep gitVersion; kubelogin --version | head -2
```

**What you want to see:** both providers `Registered`; at least 2 vCPUs free in both rows; `routeTable: null` (Day 6 created `rt-future-inspection-aks` but left it unattached, and Day 12 removed its test route); and no outbound `Deny` rule. If Day 7 added an outbound deny-all to `nsg-aks`, AKS node bootstrap will fail. Temporarily delete or lower that rule for Days 16 to 18 and write it down. The [production notes](#part-11-production-notes) explain how real egress lockdown works for AKS.

> If `snet-aks` does not exist (for example, Day 6 was never deployed), create it now: **Virtual networks > vnet-aks > Subnets > + Subnet**, name `snet-aks`, range `10.22.2.0/23`, NSG `nsg-aks`. Or let the portal create a new VNet in 2.2 and note the difference.

---

## Part 1: Azure Container Registry (20 min)

### 1.1 Create the registry
**Container registries > + Create**

| Tab | Setting | Value |
|---|---|---|
| Basics | Resource group | **Create new** `rg-sc500-aks-cc` |
| | Registry name | `acrsc500<SUFFIX>` (same as `$ACR`) |
| | Location | Canada Central |
| | Pricing plan | **Basic** |
| | **Role assignment permissions mode** (if shown) | **RBAC Registry Permissions**. The other option, **RBAC Registry + ABAC Repository Permissions**, ignores `AcrPull`, and today's objective is "kubelet has only AcrPull". You review ABAC in 1.4. |
| Networking | | Basic has no networking options (public endpoint only). |
| Encryption | Customer-managed key | Disabled (Premium only) |

Select **Review + create > Create**.

### 1.2 Confirm the admin user is off
**Registry > Settings > Access keys:** **Admin user** must be **unchecked**. New registries have it off by default. Leave it that way.

```bash
source ~/d16.env
az acr show -n $ACR --query "{sku:sku.name, admin:adminUserEnabled, publicAccess:publicNetworkAccess, loginServer:loginServer}" -o jsonc
az acr credential show -n $ACR 2>&1 | head -2   # expected: "Run 'az acr update -n ... --admin-enabled true' to enable admin first."
```

**Why it matters:** the admin user is a single shared username/password with push and pull on every repository. Anyone holding it is anonymous in the logs. Entra identities (`AcrPull`, `AcrPush`) give per-identity attribution and can be scoped and revoked one at a time.

### 1.3 Import two tiny trusted images (no Docker needed)
`az acr import` copies an image server-side from Microsoft Container Registry (MCR), so nothing is built or pushed from Cloud Shell.

```bash
az acr import -n $ACR --source mcr.microsoft.com/dotnet/samples:aspnetapp-10.0 --image pathfinder/api:v1
az acr import -n $ACR --source mcr.microsoft.com/azurelinux/busybox:1.36        --image pathfinder/frontend:v1
az acr repository list -n $ACR -o table
az acr repository show-tags -n $ACR --repository pathfinder/api -o table
az acr manifest list-metadata -r $ACR -n pathfinder/api --query "[].{digest:digest, created:createdTime}" -o table
```

| Image | Why it was chosen |
|---|---|
| `pathfinder/api:v1` from `dotnet/samples:aspnetapp-10.0` | Microsoft-built, already runs as **non-root user 1654** and listens on **8080**, so it passes PSA `restricted` without changes. |
| `pathfinder/frontend:v1` from `azurelinux/busybox:1.36` | About 5 MB, Microsoft-built, has `wget` and `nslookup` for the network tests. |

Portal check: **Registry > Services > Repositories** shows both repositories. Open `pathfinder/api` > `v1` and note the **digest** (`sha256:...`). Production manifests should pin by digest, not by tag.

### 1.4 Review: permissions, network, retention, Defender dependencies
Open each blade and fill in the **"Your registry"** column of the table below in your evidence log. Nothing here costs money. This is the "review" part of the objective.

| Control | Where in the portal | Basic (your registry) | What production needs |
|---|---|---|---|
| Registry-wide RBAC (`AcrPull`, `AcrPush`, `AcrDelete`) | **Access control (IAM)** | Yes | Yes. CI gets `AcrPush`, clusters get `AcrPull`, humans get nothing by default. |
| Repository-scoped access | **Settings > Properties > Role assignment permissions mode** | Available (ABAC mode) | **ABAC mode** with `Container Registry Repository Reader/Writer` plus a condition on the repository name (for example prefix `pathfinder/`). Note: `AcrPull` is **not honored** in ABAC mode, and switching mode invalidates cached tokens. Microsoft plans to make ABAC the default. |
| Tokens and scope maps | **Repository permissions > Tokens** | Available | Only for clients that cannot use Entra (for example IoT or third-party). Prefer identities. |
| Public network access, firewall IP rules, private endpoint | **Settings > Networking** | **Not available** (Basic and Standard) | **Premium**: disable public access, add a private endpoint + `privatelink.azurecr.io` zone, allow "trusted services" so Defender and ACR Tasks still work. |
| Retention policy for untagged manifests | **Policies > Retention** | **Not available** | Premium: for example 7 days for untagged manifests. On Basic, run `az acr run --cmd "acr purge ..."` on a schedule. |
| Soft delete | **Policies > Soft delete** | Check whether it is offered | Enable where available, so accidental deletes can be recovered. |
| Content trust / signing | **Policies** | Content trust is retired; use **Notation** signatures + Ratify or AKS Image Integrity | Sign in CI, verify at admission. |
| Defender vulnerability scanning | **Microsoft Defender for Cloud > Environment settings** (Day 18) | Works on Basic | Needs the Defender for Containers (or Defender CSPM) plan with **Agentless container vulnerability assessment** on. With a private registry, also allow **trusted Microsoft services** in ACR networking. Images are scanned on push and re-scanned while they are being pulled or running. |
| Anonymous pull | **Properties** | Not offered on Basic | Keep off. |

### 1.5 Verify the role assignments on the registry (baseline)
```bash
az role assignment list --scope $(az acr show -n $ACR --query id -o tsv) --query "[].{who:principalName, role:roleDefinitionName}" -o table
```
Right now this shows only inherited roles (for example your subscription Owner). After Part 2 it must show exactly one new line: the kubelet identity with **AcrPull**.

---

## Part 2: Create the AKS cluster (25 min)

### 2.1 Give the AKS control plane permission on the subnet
With "bring your own VNet", the cluster identity needs **Network Contributor** on the subnet. The portal assigns it for you if you are Owner (or User Access Administrator) on the VNet. Nothing to do now. Part 3.4 verifies it was scoped to the subnet only.

### 2.2 Create the cluster
**Kubernetes services > + Create > Kubernetes cluster**

| Tab | Setting | Value |
|---|---|---|
| Basics | Resource group | `rg-sc500-aks-cc` |
| | Cluster preset configuration | **Dev/Test** |
| | Kubernetes cluster name | `aks-sc500-cc` |
| | Region | Canada Central |
| | Availability zones | **None** |
| | AKS pricing tier | **Free** |
| | Kubernetes version | Default (recommended) |
| | Automatic upgrade | **Enabled with patch** |
| | Node security channel type | **Node Image** |
| | Authentication and Authorization | **Microsoft Entra ID authentication with Azure RBAC** |
| | Local accounts / "Disable local accounts" (if shown here or under Security) | **Disabled** (no static admin kubeconfig) |
| Node pools | Select **agentpool** to edit | Name `system` (or keep `agentpool`), Mode **System** |
| | OS SKU | **Azure Linux** (smaller attack surface than Ubuntu) |
| | Node size | **Choose a size > `Standard_D2as_v5`** |
| | Scale method / Node count | **Manual** / **1** |
| | OS disk type / size (under optional or advanced settings, if shown) | **Managed** / **32** GB |
| | Max pods per node | 60 (anything 30 or above works) |
| | Select **Update** | |
| Networking | Private access: Enable private cluster | **Unticked** (a private cluster needs a jump box; see production notes) |
| | Public access: Set authorized IP ranges | Optional. If you tick it, add your Cloud Shell and laptop public IPs. Cloud Shell's IP changes per session, so most people leave it off for the lab. |
| | Container networking | **Azure CNI Overlay** |
| | Bring your own Azure virtual network | **Ticked** > Virtual network `vnet-aks` (rg-sc500-core-cc) > Cluster subnet `snet-aks` |
| | Network policy | **Cilium** (this also selects the Cilium dataplane) |
| | Pod CIDR / Service CIDR / DNS service IP | Keep the defaults (`10.244.0.0/16`, `10.0.0.0/16`, `10.0.0.10`). They do not overlap the lab VNets (`10.20-10.22.x`). |
| | Load balancer | Standard |
| Integrations | Container registry | **`acrsc500<SUFFIX>`**. This grants **AcrPull** to the kubelet identity, on this registry only. |
| | Azure Monitor (Managed Prometheus / Container insights) | **Off** (cost; Day 18 uses the Defender sensor for security logs) |
| | Microsoft Defender for Cloud | **Off / not shown** (deferred to Day 18) |
| | Azure Policy | **Off** today (Day 18 enables it through the Defender plan) |
| Advanced / Security (labels vary) | Enable OIDC issuer | **Ticked** |
| | Enable Workload Identity | **Ticked** |
| | Enable secret store CSI driver | **Unticked** (Day 17 enables it with rotation, which the portal create page cannot set) |
| | Image Cleaner | Optional, free |
| | Node resource group | Default (`MC_rg-sc500-aks-cc_aks-sc500-cc_canadacentral`) |
| Tags | `project=sc500`, `lifetime=delete-after-day-18` | |

Select **Review + create**. Check the estimated cost line (node only, about US$70/month if left running 24/7, which you will not do), then **Create**. Creation takes 5 to 10 minutes.

> **Portal will not offer an option?** Create the same cluster from Cloud Shell instead, then carry on at Part 3:
> ```bash
> source ~/d16.env
> SNET_ID=$(az network vnet subnet show -g $RG_CORE --vnet-name $VNET_AKS -n $SNET_AKS --query id -o tsv)
> az aks create -g $RG_AKS -n $AKS -l $LOC --tier free \
>   --node-count 1 --node-vm-size Standard_D2as_v5 --os-sku AzureLinux \
>   --node-osdisk-type Managed --node-osdisk-size 32 --max-pods 60 \
>   --vnet-subnet-id $SNET_ID \
>   --network-plugin azure --network-plugin-mode overlay --network-dataplane cilium \
>   --enable-aad --enable-azure-rbac --disable-local-accounts \
>   --enable-oidc-issuer --enable-workload-identity \
>   --attach-acr $ACR \
>   --auto-upgrade-channel patch --node-os-upgrade-channel NodeImage \
>   --no-ssh-key --tags project=sc500 lifetime=delete-after-day-18
> ```

---

## Part 3: Prove identity, Azure RBAC and AcrPull (15 min)

### 3.1 Verify the cluster settings match the objectives
```bash
source ~/d16.env
az aks show -g $RG_AKS -n $AKS --query "{
  tier: sku.tier,
  k8s: kubernetesVersion,
  nodes: agentPoolProfiles[0].count, size: agentPoolProfiles[0].vmSize, osDiskGB: agentPoolProfiles[0].osDiskSizeGb, osSku: agentPoolProfiles[0].osSku,
  entraManaged: aadProfile.managed, azureRbac: aadProfile.enableAzureRbac, localAccountsDisabled: disableLocalAccounts,
  oidcIssuer: oidcIssuerProfile.enabled, workloadIdentity: securityProfile.workloadIdentity.enabled,
  plugin: networkProfile.networkPlugin, mode: networkProfile.networkPluginMode, dataplane: networkProfile.networkDataplane, policy: networkProfile.networkPolicy,
  defender: securityProfile.defender, upgrade: autoUpgradeProfile.upgradeChannel, nodeOs: autoUpgradeProfile.nodeOsUpgradeChannel
}" -o jsonc
```

Expected: `tier: Free`, `nodes: 1`, `azureRbac: true`, `localAccountsDisabled: true`, `oidcIssuer: true`, `workloadIdentity: true`, `plugin: azure`, `mode: overlay`, `dataplane: cilium`, `policy: cilium`, `defender: null`.

If `localAccountsDisabled` is `false`, fix it now: `az aks update -g $RG_AKS -n $AKS --disable-local-accounts`.

Save the OIDC issuer URL for Day 17:
```bash
echo "export OIDC_ISSUER=$(az aks show -g $RG_AKS -n $AKS --query oidcIssuerProfile.issuerUrl -o tsv)" >> ~/d16.env
```

### 3.2 Give yourself Kubernetes access through Azure RBAC
Being subscription **Owner** gives you control of the *Azure resource*, but **no rights inside Kubernetes** when Azure RBAC is on. Kubernetes data actions need a separate role.

**Kubernetes service > Access control (IAM) > + Add > Add role assignment**
- Role: **Azure Kubernetes Service RBAC Cluster Admin**
- Members: **User, group, or service principal** > your account
- **Review + assign**

Then connect from Cloud Shell:

```bash
az aks get-credentials -g $RG_AKS -n $AKS --overwrite-existing
kubelogin convert-kubeconfig -l azurecli      # use your Cloud Shell token, no device-code prompt
kubectl get nodes -o wide                      # role propagation can take 2-5 minutes; retry on "Forbidden"
kubectl auth can-i '*' '*' --all-namespaces    # yes
```

**Prove local accounts are disabled** (static admin credentials would bypass Entra and Conditional Access):

```bash
az aks get-credentials -g $RG_AKS -n $AKS --admin --file /tmp/admin.kubeconfig 2>&1 | tail -1
# expected: "... Getting static credential is not allowed because this cluster is set to disable local accounts."
```

### 3.3 Prove the kubelet identity has only AcrPull, on this registry only
```bash
KUBELET_OID=$(az aks show -g $RG_AKS -n $AKS --query identityProfile.kubeletidentity.objectId -o tsv)
echo "export KUBELET_OID=$KUBELET_OID" >> ~/d16.env
az role assignment list --assignee $KUBELET_OID --all --query "[].{role:roleDefinitionName, scope:scope}" -o table
```
Expected: **exactly one line**, `AcrPull` on `/subscriptions/.../registries/acrsc500<SUFFIX>`. No `AcrPush`, no RG or subscription scope.

```bash
az aks check-acr -g $RG_AKS -n $AKS --acr $ACR.azurecr.io   # ends with "Your cluster can pull images from acrsc500....azurecr.io!"
```
If the role is missing (for example you skipped the Integrations tab), add it with `az aks update -g $RG_AKS -n $AKS --attach-acr $ACR`.

### 3.4 Prove the control-plane identity is scoped to the subnet
```bash
CP_PID=$(az aks show -g $RG_AKS -n $AKS --query identity.principalId -o tsv)
az role assignment list --assignee $CP_PID --all --query "[].{role:roleDefinitionName, scope:scope}" -o table
```
Expected: **Network Contributor** on `.../virtualNetworks/vnet-aks/subnets/snet-aks` (sometimes the VNet). Write down the scope: you remove this assignment in Day 18 teardown because the subnet outlives the cluster.

---

## Part 4: Deploy frontend and api (10 min)

All manifests are in [`IaC/day-16-aks-baseline/k8s`](../../IaC/day-16-aks-baseline/k8s). The image names contain `${ACR}`, and `envsubst '${ACR}'` swaps in your registry name.

```bash
source ~/d16.env
cd ~/SC-500/IaC/day-16-aks-baseline/k8s
kubectl apply -f 00-namespace.yaml
kubectl get ns pathfinder --show-labels      # enforce/warn/audit = restricted
envsubst '${ACR}' < 10-workloads.yaml | kubectl apply -f -
kubectl -n pathfinder rollout status deploy/api deploy/frontend --timeout=180s
kubectl -n pathfinder get pods -o wide        # pod IPs come from 10.244.x.x (overlay), not from snet-aks
kubectl -n pathfinder logs deploy/frontend --tail=3   # "hh:mm:ss api OK"
```

**Portal alternative:** **Kubernetes service > Kubernetes resources > Namespaces > + Create > Apply a YAML**. Paste each file, replace `${ACR}` with your registry name by hand, then **Add**. Check **Workloads > Deployments**: `api` and `frontend` show **1/1 Ready**.

**What the manifests already do for you:** each pod sets `runAsNonRoot`, a numeric `runAsUser`, `seccompProfile: RuntimeDefault`, `allowPrivilegeEscalation: false`, `capabilities.drop: [ALL]`, CPU and memory limits, and `automountServiceAccountToken: false`. That is the full PSA `restricted` profile plus two extra hardening settings. The API Service is `ClusterIP`, so no load balancer or public IP is created.

```bash
kubectl get svc -A | grep -i loadbalancer || echo "no LoadBalancer services"   # expected: no LoadBalancer services
```

---

## Part 5: Pod Security Admission: restricted (10 min)

PSA is built into Kubernetes and on by default in AKS. The namespace labels from Part 4 tell it to **enforce** the `restricted` profile (reject), **warn** the person running kubectl and **audit** to the API server audit log.

### 5.1 Try a privileged pod (must be rejected)
```bash
envsubst '${ACR}' < tests/privileged-pod.yaml | kubectl apply -f -
```
Expected (copy into evidence):
```text
Error from server (Forbidden): error when creating "STDIN": pods "bad-privileged" is forbidden: violates PodSecurity "restricted:latest": privileged (container "shell" must not set securityContext.privileged=true), allowPrivilegeEscalation != false (...), unrestricted capabilities (...), runAsNonRoot != true (...), seccompProfile (...)
```

```bash
kubectl -n pathfinder get pod bad-privileged 2>&1   # NotFound: it was never created
```

### 5.2 Understand the Deployment trap
PSA checks **pods**, not Deployments. A non-compliant Deployment is **accepted with a warning**, and then its ReplicaSet silently fails to create pods. See it once so you recognise it in real life:

```bash
kubectl -n pathfinder create deployment bad-deploy --image=$ACR.azurecr.io/pathfinder/frontend:v1 -- sleep 3600
#   Warning: would violate PodSecurity "restricted:latest": ...   deployment.apps/bad-deploy created
kubectl -n pathfinder get deploy bad-deploy          # READY 0/1
kubectl -n pathfinder describe rs -l app=bad-deploy | grep -m1 -A1 FailedCreate
kubectl -n pathfinder delete deploy bad-deploy
```
**Lesson:** in CI, treat the PSA warning as a failure (`kubectl apply --dry-run=server` shows it), and alert on `FailedCreate` events.

### 5.3 Verify the labels in the portal
**Kubernetes resources > Namespaces > pathfinder > YAML**: the six `pod-security.kubernetes.io/*` labels are present.

---

## Part 6: Network policy: default deny, then allow (20 min)

Cilium enforces standard Kubernetes `NetworkPolicy` objects. Without any policy, every pod can talk to every pod in the cluster. You prove that first.

### 6.1 Start the unapproved pods
```bash
envsubst '${ACR}' < tests/intruder-pod.yaml | kubectl apply -f -   # same namespace, label app=intruder
envsubst '${ACR}' < tests/outsider-pod.yaml | kubectl apply -f -   # other namespace, fake label app=frontend
kubectl -n pathfinder wait --for=condition=Ready pod/intruder --timeout=90s
kubectl -n outsider   wait --for=condition=Ready pod/fake-frontend --timeout=90s
```

### 6.2 BEFORE policies: the network is flat
```bash
t(){ ns=$1; pod=$2; url=$3; if kubectl -n $ns exec $pod -- wget -q -T 4 -O /dev/null $url 2>/dev/null; then echo "$ns/$pod -> $url : REACHABLE"; else echo "$ns/$pod -> $url : BLOCKED"; fi; }
t pathfinder intruder        http://api:8080/
t outsider   fake-frontend   http://api.pathfinder.svc.cluster.local:8080/
t pathfinder intruder        http://www.msftconnecttest.com/connecttest.txt
```
Expected: all three **REACHABLE**. Record this as the "before" evidence.

### 6.3 Apply default-deny, DNS, and frontend-to-API allow
```bash
kubectl apply -f 20-network-policies.yaml
kubectl -n pathfinder get networkpolicy
```

| Policy | Effect |
|---|---|
| `default-deny-all` | Selects every pod in `pathfinder`. No ingress or egress is allowed unless another policy allows it. |
| `allow-dns-egress` | Every pod may reach CoreDNS (`k8s-app=kube-dns` in `kube-system`) on UDP/TCP 53. Without it, even allowed calls fail at name resolution. |
| `api-allow-from-frontend` | `api` accepts TCP 8080 only from pods labelled `app=frontend` **in the same namespace** (no `namespaceSelector`). |
| `frontend-allow-to-api` | `frontend` may send only to `api` on TCP 8080. No internet egress. |

The portal has no dedicated blade for NetworkPolicy objects, so the kubectl output above is your evidence.

### 6.4 AFTER policies: only the approved path works
```bash
FE=$(kubectl -n pathfinder get pod -l app=frontend -o jsonpath='{.items[0].metadata.name}')
t pathfinder $FE             http://api:8080/                                   # REACHABLE (approved path)
t pathfinder intruder        http://api:8080/                                   # BLOCKED  (wrong label)
t outsider   fake-frontend   http://api.pathfinder.svc.cluster.local:8080/      # BLOCKED  (right label, wrong namespace)
t pathfinder $FE             http://www.msftconnecttest.com/connecttest.txt                         # BLOCKED  (no internet egress)
kubectl -n pathfinder exec intruder -- nslookup api.pathfinder.svc.cluster.local | tail -2   # DNS still resolves
kubectl -n pathfinder logs deploy/frontend --tail=3                             # still "api OK"
```

Expected: 1 REACHABLE, then 3 BLOCKED, DNS answers with the Service IP, and the frontend log keeps saying "api OK".

**Why the outsider is blocked even with `app=frontend`:** a `podSelector` inside `from` without a `namespaceSelector` only matches pods in the policy's own namespace. Labels are easy to fake, so production policies combine `namespaceSelector` + `podSelector` and lock down who can create pods in which namespace.

### 6.5 Clean up the test pods
```bash
kubectl delete -f <(envsubst '${ACR}' < tests/outsider-pod.yaml) --wait=false
kubectl -n pathfinder delete pod intruder --wait=false
```

---

## Part 7: Azure RBAC vs Kubernetes RBAC (optional, 10 min)

Do this if you have a Day 2 test user. It shows that Azure RBAC for Kubernetes can be scoped to a **namespace**.

1. **Kubernetes service > Access control (IAM) > + Add role assignment:** role **Azure Kubernetes Service RBAC Reader**, member = the test user. Before you save, change the scope: this is easiest in Cloud Shell:
   ```bash
   TEST_UPN=<test user UPN>
   AKS_ID=$(az aks show -g $RG_AKS -n $AKS --query id -o tsv)
   az role assignment create --role "Azure Kubernetes Service RBAC Reader" --assignee $TEST_UPN --scope $AKS_ID/namespaces/pathfinder
   ```
2. The test user also needs **Azure Kubernetes Service Cluster User Role** on the cluster to download a kubeconfig (`az aks get-credentials`). Assign it the same way at cluster scope.
3. Sign in as the test user (private browser > portal > Cloud Shell), run `az aks get-credentials` + `kubelogin convert-kubeconfig -l azurecli`, then:
   ```bash
   kubectl -n pathfinder get pods          # allowed
   kubectl -n pathfinder get secrets       # Forbidden (the Reader role excludes secrets)
   kubectl -n kube-system get pods         # Forbidden (outside the scoped namespace)
   kubectl -n pathfinder delete pod --all  # Forbidden (read-only)
   ```
4. Remove both assignments afterwards.

**Discussion points (write 2 to 3 lines each in your evidence):**
- Azure RBAC (or Kubernetes RBAC) decides **who can call the Kubernetes API**. It does nothing about **pod-to-pod traffic**. That is network policy's job (Part 6).
- With Azure RBAC on, authorization lives in Entra/ARM: you get PIM, access reviews and Conditional Access on cluster access. Kubernetes `RoleBinding`s still work for in-cluster service accounts.
- ACR admin credentials are a shared secret. They bypass per-identity attribution and cannot be scoped. Keep them off (1.2).
- Free tier removes the control-plane charge only. Nodes, disks, the load balancer, public IPs and logs still bill (see Budget).

---

## Part 8: Failure test matrix

| # | Test | Command / place | Expected | Actual |
|---|---|---|---|---|
| 1 | ACR admin credentials | 1.2 `az acr credential show` | Error: admin user disabled | |
| 2 | Static admin kubeconfig | 3.2 `get-credentials --admin` | Refused: local accounts disabled | |
| 3 | kubectl before the RBAC role is assigned (or as a user without a role) | 3.2 / Part 7 | `Forbidden` | |
| 4 | Kubelet identity roles | 3.3 | Exactly 1: AcrPull on this ACR | |
| 5 | Privileged pod | 5.1 | `Forbidden ... violates PodSecurity "restricted:latest"` | |
| 6 | Non-compliant Deployment | 5.2 | Created with warning, 0/1 ready, `FailedCreate` | |
| 7 | Intruder pod to API (before policies) | 6.2 | REACHABLE (proves the need) | |
| 8 | Frontend to API (after policies) | 6.4 | REACHABLE | |
| 9 | Intruder pod to API (after policies) | 6.4 | BLOCKED | |
| 10 | Other-namespace pod with fake label | 6.4 | BLOCKED | |
| 11 | Frontend to internet | 6.4 | BLOCKED | |
| 12 | DNS from a pod under default-deny | 6.4 | Resolves | |
| 13 | Namespace-scoped reader reads secrets / other namespace | Part 7 | Forbidden / Forbidden | |
| 14 | No LoadBalancer services or extra public IPs | 4 and 9 | Only the AKS outbound IP | |

---

## Part 9: Stop the cluster and cost check

Days 17 and 18 reuse the cluster, the registry, the `pathfinder` namespace and the policies, so **stop, do not delete**.

```bash
source ~/d16.env
az aks stop -g $RG_AKS -n $AKS
az aks show -g $RG_AKS -n $AKS --query "{power:powerState.code, state:provisioningState}" -o tsv   # Stopped  Succeeded

# Only one public IP should exist: the AKS outbound IP in the node resource group
NODE_RG=$(az aks show -g $RG_AKS -n $AKS --query nodeResourceGroup -o tsv)
az network public-ip list -g $NODE_RG --query "[].{name:name, ip:ipAddress}" -o table
az network lb list -g $NODE_RG --query "[].{name:name, sku:sku.name}" -o table
az resource list -g $RG_AKS --query "[].{name:name, type:type}" -o table      # ACR + cluster only
```

**What still bills while stopped (about US$1/day):** OS disk, Standard Load Balancer, outbound public IP, ACR Basic. The node VM and the (Free) control plane do not. The **pod network policies, namespaces and deployments are kept**. When the cluster starts, pods are rescheduled automatically.

**End-of-day cost check:** **Cost Management > Cost analysis**, group by **Resource**, last 7 days. You should see the VM scale set with about 3 hours, plus small lines for disk, load balancer, IP and registry. Fill in the checkpoint block.

> **If you will not continue to Day 17 within 3 days**, delete everything now and rebuild later with the Bicep replay. The standing charge is small, but it is still about US$7 a week for nothing:
> `az group delete -n $RG_AKS --yes --no-wait` (then follow the Day 18 teardown checks for role assignments on `snet-aks`).

---

## Part 10: Bicep replay

Folder: [`IaC/day-16-aks-baseline`](../../IaC/day-16-aks-baseline)

```
main.bicep               subscription-scope orchestrator (creates rg-sc500-aks-bicep-cc)
main.bicepparam          your values (no secrets)
modules/network.bicep    dedicated VNet 10.122.0.0/16: snet-aks (nodes) + snet-aks-pe (Day 17 private endpoint), NSG
modules/acr.bicep        ACR Basic, admin user off
modules/aks.bicep        AKS Free: Entra + Azure RBAC, local accounts off, OIDC + Workload Identity,
                         CNI Overlay + Cilium, 1x D2as_v5 with 32 GB disk, user-assigned control-plane identity
                         with Network Contributor on the SUBNET only, kubelet AcrPull on the ACR only,
                         AKS RBAC Cluster Admin for you, Key Vault CSI (Day 17 switch), Defender sensor (Day 18 switch)
k8s/                     the same manifests used in the portal lab
```

The replay is self-contained (own RG, own VNet, own registry), so it never touches the portal build. It is also the **end state for Days 16 to 18**: Day 17 adds identity resources next to it, and Day 18 flips `enableDefenderSensor`.

**When to run it:** running a second cluster doubles the node cost (about US$0.10/hr). Either replay it today **for under an hour, then delete**, or run it on a later day **instead of** the portal build. The commands below assume a short replay.

### 10.1 Validate (free)
```bash
source ~/d16.env
cd ~/SC-500/IaC/day-16-aks-baseline
sed -i "s|<output of: az ad signed-in-user show --query id -o tsv>|$ME_OID|" main.bicepparam
az bicep build --file main.bicep
az deployment sub what-if -l $LOC -n d16-bicep -f main.bicep -p main.bicepparam
```

### 10.2 Deploy, test, delete
```bash
az deployment sub create -l $LOC -n d16-bicep -f main.bicep -p main.bicepparam
OUT=$(az deployment sub show -n d16-bicep --query properties.outputs -o json); echo $OUT | jq
B_ACR=$(echo $OUT | jq -r .acrName.value); B_AKS=$(echo $OUT | jq -r .aksName.value); B_RG=$(echo $OUT | jq -r .resourceGroupName.value)

az acr import -n $B_ACR --source mcr.microsoft.com/dotnet/samples:aspnetapp-10.0 --image pathfinder/api:v1
az acr import -n $B_ACR --source mcr.microsoft.com/azurelinux/busybox:1.36        --image pathfinder/frontend:v1
az aks get-credentials -g $B_RG -n $B_AKS --overwrite-existing && kubelogin convert-kubeconfig -l azurecli
cd k8s && kubectl apply -f 00-namespace.yaml && ACR=$B_ACR envsubst '${ACR}' < 10-workloads.yaml | kubectl apply -f - && kubectl apply -f 20-network-policies.yaml
kubectl -n pathfinder rollout status deploy/frontend && kubectl -n pathfinder logs deploy/frontend --tail=2
ACR=$B_ACR envsubst '${ACR}' < tests/privileged-pod.yaml | kubectl apply -f -     # Forbidden

az group delete -n $B_RG --yes --no-wait
# switch kubectl back to the portal cluster
az aks get-credentials -g $RG_AKS -n $AKS --overwrite-existing && kubelogin convert-kubeconfig -l azurecli
```
The node resource group (`rg-sc500-aks-bicep-cc-nodes`) is deleted automatically with the cluster.

---

## Part 11: Production notes

**Identity and access**
- Keep **local accounts disabled** and use **Azure RBAC for Kubernetes** with Entra **groups**, not individual users. Put the cluster-admin group behind **PIM** (eligible, time-bound) and apply a **Conditional Access** policy to the "Azure Kubernetes Service AAD Server" app.
- Prefer namespace-scoped roles (Part 7) for application teams. Cluster Admin is for the platform team only.
- Use a **user-assigned** control-plane identity, as the Bicep does, so its subnet permission exists before the cluster and survives a rebuild.

**Registry**
- **Premium** ACR with **public network access disabled**, a **private endpoint** in the hub or AKS spoke, and `privatelink.azurecr.io` linked to the AKS VNet. Allow trusted Microsoft services so Defender scanning keeps working.
- **ABAC repository permissions**: CI pipeline identity gets `Container Registry Repository Writer` on `pathfinder/`, clusters get `Repository Reader` on the repositories they run. Plan the switch carefully: it invalidates cached tokens.
- Import base images into your own registry (as in 1.3) and point builds there, so builds do not depend on Docker Hub. Consider **ACR artifact cache** for upstream images.
- Sign images in CI (Notation) and verify signatures at admission. Deploy by **digest**.

**Cluster**
- **Standard tier** (uptime SLA, more API server capacity) for production. Free tier is for dev/test.
- **API server exposure:** private cluster, **API Server VNet Integration**, or at least **authorized IP ranges**. A public API server with Entra auth is acceptable for a lab only.
- **Egress lockdown:** use `outboundType: userDefinedRouting` through Azure Firewall with the AKS FQDN tag, not an NSG deny-all on the node subnet (that breaks node bootstrap and upgrades). Day 12's Firewall design applies here.
- Separate **system** and **user** node pools; taint the system pool `CriticalAddonsOnly=true:NoSchedule`. At least 3 nodes across availability zones.
- Keep `upgradeChannel: patch` and `nodeOSUpgradeChannel: NodeImage` with a **planned maintenance window**.

**Workload guardrails**
- PSA `restricted` on every application namespace, `baseline` at minimum on the rest. Add **Azure Policy for AKS** (Gatekeeper) or **Deployment Safeguards** for rules PSA cannot express: allowed registries, required limits, no `latest` tags, read-only root filesystem.
- Network policy in every namespace: default deny, DNS allow, explicit allows. With Cilium you can also use FQDN-based egress policies (Advanced Container Networking Services) to allow, for example, only `*.vault.azure.net`.
- Enable control-plane **diagnostic settings** (`kube-audit-admin`, `guard`) to the Sentinel workspace. PSA `audit` annotations show up in the audit log.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| Create fails with quota error | DASv5 family or regional vCPU limit | 0.3 check 2; request quota or choose `Standard_D2als_v6` (4 GB, tighter) |
| Create fails "subnet ... route table" or nodes never become Ready | UDR or NSG outbound deny on `snet-aks` | 0.3 checks 3 and 4 |
| Create fails "LinkedAuthorizationFailed" on the subnet | You are not Owner/User Access Administrator on `vnet-aks`, so the portal could not grant Network Contributor | Ask for the role, or create a user-assigned identity, grant it Network Contributor on `snet-aks`, and pass `--assign-identity` in the CLI create |
| `kubectl` says `Forbidden` as Owner | Azure RBAC is on; Owner is not a Kubernetes role | 3.2: assign **AKS RBAC Cluster Admin**, wait 2 to 5 minutes |
| `kubectl` prompts for a device code | kubeconfig not converted | `kubelogin convert-kubeconfig -l azurecli` |
| Pods `ErrImagePull` / `401 Unauthorized` | Kubelet identity has no AcrPull, or registry is in ABAC mode | 3.3 `az aks check-acr`; check **ACR > Properties > Role assignment permissions mode** |
| Pods `CreateContainerConfigError: runAsNonRoot` | Image runs as root and no `runAsUser` set | The manifests set numeric users; keep them |
| Frontend logs "api FAILED" after 6.3 | DNS policy missing or labels differ | `kubectl -n pathfinder get pods --show-labels`; re-apply `20-network-policies.yaml` |
| Intruder still REACHABLE after 6.3 | Cluster created without a network policy engine | 3.1 must show `policy: cilium`; network policy can only be added in place for some plugins, otherwise rebuild |
| `az aks stop` fails | An operation is still running | Wait for `provisioningState: Succeeded`, then retry |

---

## Evidence checklist

Copy [`templates/evidence-log.md`](../../templates/evidence-log.md) to `labs/completed/day-16.md` and attach:

- [ ] Cost checkpoint at start and end, plus the node price from Review + create
- [ ] Pre-flight output (providers, quota, subnet, NSG outbound rules)
- [ ] `az acr show` (admin false) + `az acr credential show` error
- [ ] Repository list with the API image digest
- [ ] Filled-in ACR review table (1.4)
- [ ] `az aks show` objective query output (3.1)
- [ ] `--admin` refused message
- [ ] Kubelet role list (exactly one AcrPull) + `check-acr` success
- [ ] Control-plane identity role scope (subnet)
- [ ] `kubectl get pods` + frontend "api OK" log
- [ ] PSA `Forbidden` message + Deployment trap output
- [ ] Network test output before and after policies
- [ ] Optional Part 7 Forbidden outputs
- [ ] `powerState: Stopped` + public IP list
- [ ] Failure test matrix filled in

Redact tenant/subscription IDs, object IDs and public IPs.

---

## Sources

- [AKS security concepts](https://learn.microsoft.com/azure/aks/concepts-security) · [AKS cost best practices](https://learn.microsoft.com/azure/aks/best-practices-cost) · [Start and stop an AKS cluster](https://learn.microsoft.com/azure/aks/start-stop-cluster)
- [VM size restrictions for AKS (no B-series for system pools; 2 vCPU/4 GB minimum)](https://learn.microsoft.com/azure/aks/quotas-skus-regions)
- [Azure CNI Overlay](https://learn.microsoft.com/azure/aks/azure-cni-overlay) · [Azure CNI powered by Cilium](https://learn.microsoft.com/azure/aks/azure-cni-powered-by-cilium) · [Network policy best practices](https://learn.microsoft.com/azure/aks/network-policy-best-practices)
- [Microsoft Entra ID with Azure RBAC for AKS](https://learn.microsoft.com/azure/aks/manage-azure-rbac) · [Disable local accounts](https://learn.microsoft.com/azure/aks/manage-local-accounts-managed-azure-ad) · [kubelogin](https://learn.microsoft.com/azure/aks/kubelogin-authentication)
- [Pod Security Admission in AKS](https://learn.microsoft.com/azure/aks/use-psa) · [Kubernetes Pod Security Standards](https://kubernetes.io/docs/concepts/security/pod-security-standards/)
- [Authenticate with ACR from AKS (attach-acr / AcrPull)](https://learn.microsoft.com/azure/aks/cluster-container-registry-integration) · [ACR roles](https://learn.microsoft.com/azure/container-registry/container-registry-roles) · [ACR ABAC repository permissions](https://learn.microsoft.com/azure/container-registry/container-registry-rbac-abac-repository-permissions)
- [ACR best practices](https://learn.microsoft.com/azure/container-registry/container-registry-best-practices) · [ACR service tiers](https://learn.microsoft.com/azure/container-registry/container-registry-skus) · [Import images](https://learn.microsoft.com/azure/container-registry/container-registry-import-images)
- Prices: [VM pricing (D2as_v5, Canada Central)](https://www.azurespeed.com/AzureVmPricing/Standard_D2as_v5) · [Load Balancer pricing](https://azure.microsoft.com/pricing/details/load-balancer/) · [Managed Disks pricing](https://azure.microsoft.com/pricing/details/managed-disks/) · [ACR pricing](https://azure.microsoft.com/pricing/details/container-registry/)
