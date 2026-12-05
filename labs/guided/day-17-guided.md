# Day 17 Guided Lab: AKS Workload Identity and Key Vault CSI

> Companion to [`labs/day-17-aks-key-vault-csi.md`](../day-17-aks-key-vault-csi.md). Every objective in that lab is covered here as portal steps, a verification after each step, a failure test matrix, a Bicep replay and a stop plan.
> Checked against Microsoft Learn on **2026-12-05**. Portal labels drift over time. If a label differs, search the blade for the setting name used here, and rely on the CLI verification under each step.
> **Prerequisite:** [Day 16 guided lab](day-16-guided.md) finished: `aks-sc500-cc` (stopped), `acrsc500<SUFFIX>`, namespace `pathfinder` with PSA and network policies, and `~/d16.env`. You also need the Day 10 Key Vault (private-only) and the `pathfinder-synthetic-config` secret from Day 13 step 0.5.

| | |
|---|---|
| **Time** | 2 hours |
| **Region** | Canada Central (`canadacentral`) |
| **Estimated cost** | **About US$0.60 today** (node about 3 h, private endpoint), plus the Day 16 standing charge of about US$1/day. Details in [Budget](#budget-and-cost-estimate). |
| **Biggest risk** | Breaking the Day 10 vault's DNS for the app VNet by putting a second private endpoint record into the shared `privatelink.vaultcore.azure.net` zone. This guide uses a separate zone for the AKS VNet to avoid that (explained in 1.1). Second risk: leaving the Key Vault firewall exception open after the rotation step. |

---

## Contents

0. [Start the cluster and set variables (10 min)](#part-0-start-the-cluster-and-set-variables-10-min)
1. [Private network path from AKS to the vault (20 min)](#part-1-private-network-path-from-aks-to-the-vault-20-min)
2. [Enable the Key Vault CSI add-on with rotation (10 min)](#part-2-enable-the-key-vault-csi-add-on-with-rotation-10-min)
3. [Managed identity, service account, federation (15 min)](#part-3-managed-identity-service-account-federation-15-min)
4. [Least-privilege Key Vault role (5 min)](#part-4-least-privilege-key-vault-role-5-min)
5. [SecretProviderClass and the API pod (15 min)](#part-5-secretproviderclass-and-the-api-pod-15-min)
6. [Prove the mount without printing the value (10 min)](#part-6-prove-the-mount-without-printing-the-value-10-min)
7. [Rotate the secret and watch the file update (15 min)](#part-7-rotate-the-secret-and-watch-the-file-update-15-min)
8. [Remove the role, prove failure, restore (15 min)](#part-8-remove-the-role-prove-failure-restore-15-min)
9. [Tradeoff exercise](#part-9-tradeoff-exercise)
10. [Failure test matrix](#part-10-failure-test-matrix)
11. [Stop the cluster and cost check](#part-11-stop-the-cluster-and-cost-check)
12. [Bicep replay](#part-12-bicep-replay)
13. [Production notes](#part-13-production-notes) · [Troubleshooting](#troubleshooting) · [Evidence checklist](#evidence-checklist) · [Sources](#sources)

---

## Objective map

| Lab objective (from `day-17-aks-key-vault-csi.md`) | Where it is done | Evidence |
|---|---|---|
| Start AKS, enable the Key Vault Secrets Store CSI add-on | 0.2, Part 2 | `addonProfiles.azureKeyvaultSecretsProvider.enabled: true`, rotation `true` |
| User-assigned managed identity for the API | 3.1 | Identity overview (client ID redacted) |
| Kubernetes service account `pathfinder-api` | 3.2 | `kubectl get sa pathfinder-api -o yaml` (annotation) |
| Federated credential: issuer + subject to the identity | 3.3 | Federated credential blade: issuer, `system:serviceaccount:pathfinder:pathfinder-api` |
| Only **Key Vault Secrets User**, narrowest supported scope | Part 4 | Role assignment at **secret** scope |
| `SecretProviderClass` mounts the Day 10 synthetic secret read-only | 5.1, 5.2 | SPC YAML, `readOnly: true` |
| Pod uses Workload Identity + service account, no client secret | 5.2, 6.3 | Deployment YAML has no secret; no Kubernetes Secret exists |
| Prove the file is mounted without printing it | Part 6 | `ls -l`, `sha256sum`, `SecretProviderClassPodStatus` version |
| Rotate and observe the update per the rotation interval | Part 7 | New version ID + new hash after about 2 min |
| Remove the data-plane role, prove failure, restore | Part 8 | `FailedMount ... 403`, then recovery |
| Tradeoff: CSI file vs synced Kubernetes Secret vs SDK | Part 9 | Completed table + decision |
| Stop AKS; keep identity, federation, CSI objects for Day 18 | Part 11 | `powerState: Stopped` |

---

## Budget and cost estimate

| Item | Price used | Lab usage | Estimate |
|---|---|---|---:|
| Node `Standard_D2as_v5` | about US$0.096/hr | about 3 h | US$0.30 |
| Private endpoint (AKS VNet to Day 10 vault) | about US$0.01/hr + US$0.01/GB | kept until Day 18 teardown, about 36 h | US$0.36 |
| Private DNS zone (AKS copy) | US$0.50/zone/month, prorated | 2 days | US$0.03 |
| Key Vault operations | US$0.03 per 10,000 | a few hundred (2-minute rotation polling) | < US$0.01 |
| Managed identity, federated credential, CSI add-on | free | | US$0 |
| Day 16 standing charge (disk, LB, IP, ACR) | about US$1/day | 1 day | (counted in Day 16) |
| **Total today** | | | **about US$0.70** |

The Day 17 cap is US$8, so this leaves a wide margin. The CSI driver polls Key Vault every 2 minutes per mounted pod, which is about 720 reads a day per pod: still fractions of a cent.

---

## Architecture you will build

```mermaid
flowchart LR
    subgraph AKS["aks-sc500-cc (OIDC issuer + Workload Identity)"]
      subgraph NS["namespace pathfinder"]
        SA["ServiceAccount pathfinder-api<br/>annotation: client-id"] --- POD["api pod<br/>/mnt/secrets-store (read-only)"]
      end
      CSI["Secrets Store CSI driver<br/>+ Azure provider (kube-system)<br/>polls every 2 min"]
      POD -. "volume" .- CSI
    end
    CSI -->|"1. SA token (audience api://AzureADTokenExchange)"| ENTRA["Microsoft Entra ID"]
    ENTRA -->|"2. checks federated credential:<br/>issuer + system:serviceaccount:pathfinder:pathfinder-api"| UAMI["id-sc500-pathfinder-api"]
    ENTRA -->|"3. access token for the UAMI"| CSI
    CSI -->|"4. GET secret (private IP)"| PE["pe-kv-aks in snet-aks-pe<br/>zone: privatelink.vaultcore.azure.net (AKS copy)"]
    PE --> KV["Day 10 Key Vault (public access disabled)<br/>secret pathfinder-synthetic-config<br/>Key Vault Secrets User on THIS secret only"]
```

The **pod itself never talks to Key Vault or Entra**. The CSI driver on the node does the token exchange and the fetch, using a token Kubernetes issues for the pod's service account. That is why the Day 16 default-deny egress policy on the `api` pod does not need to change.

---

## Part 0: Start the cluster and set variables (10 min)

### 0.1 Cost checkpoint
**Cost Management > Cost analysis > Daily costs.** Fill in the checkpoint. You should see yesterday's node hours and the small standing charges.

### 0.2 Start the cluster
**Kubernetes services > aks-sc500-cc > Overview > Start.** Or:

```bash
source ~/d16.env
az aks start -g $RG_AKS -n $AKS          # 3 to 6 minutes
az aks get-credentials -g $RG_AKS -n $AKS --overwrite-existing && kubelogin convert-kubeconfig -l azurecli
kubectl get nodes
kubectl -n pathfinder get pods,netpol     # Day 16 workloads and policies are back
kubectl -n pathfinder logs deploy/frontend --tail=2   # api OK
```

### 0.3 Day 17 variables
```bash
cat > ~/d17.env <<'EOF'
source ~/d16.env
export RG_DATA=rg-sc500-data-cc
export KV=CHANGE_ME                       # your Day 10 Key Vault name
export SECRET=pathfinder-synthetic-config
export UAMI=id-sc500-pathfinder-api
export NS=pathfinder
export SA=pathfinder-api
export TENANT_ID=$(az account show --query tenantId -o tsv)
export KV_ID=$(az keyvault show -n $KV --query id -o tsv)
EOF
nano ~/d17.env && source ~/d17.env
az keyvault show -n $KV --query "{rbac:properties.enableRbacAuthorization, public:properties.publicNetworkAccess, softDelete:properties.enableSoftDelete, purgeProtection:properties.enablePurgeProtection}" -o jsonc
```
Expected: `rbac: true`, `public: Disabled`. If `rbac` is `false` (access policies), this lab's role assignments will not work: switch **Key Vault > Settings > Access configuration** to **Azure role-based access control** first (Day 10 should already have done this).

---

## Part 1: Private network path from AKS to the vault (20 min)

### 1.1 Why a second private endpoint and a separate DNS zone
The Day 10 vault is private-only. Its private endpoint lives in `vnet-app`, and the `privatelink.vaultcore.azure.net` zone holds one **A record** for the vault, pointing at that endpoint's IP. `vnet-aks` is peered only to the hub, and peering is **not transitive**, so AKS nodes cannot reach an IP in `vnet-app`.

| Option | Verdict for this lab |
|---|---|
| Link the shared zone to `vnet-aks` and peer `vnet-aks` to `vnet-app` | Works, but breaks the hub-and-spoke rule from Day 6 (spokes do not talk directly). |
| Second private endpoint in `vnet-aks` registered in the **shared** zone | **Do not.** The new A record replaces the old one, so `vnet-app` (Day 13 workloads) starts resolving to an IP it cannot reach. |
| Second private endpoint in `vnet-aks` + a **separate** `privatelink.vaultcore.azure.net` zone linked **only to `vnet-aks`** | **Chosen.** Isolated, cheap, deleted with `rg-sc500-aks-cc` on Day 18. |
| Production pattern | Private endpoints in the **hub** (or a shared-services spoke), one central zone linked to every spoke, spoke-to-hub routing (often via Azure Firewall). See [production notes](#part-13-production-notes). |

Check that `vnet-aks` is not already linked to a zone with this name (a VNet can link only one zone per name):

```bash
source ~/d17.env
az network private-dns zone list --query "[?name=='privatelink.vaultcore.azure.net'].resourceGroup" -o tsv | while read rg; do
  echo "== zone in $rg"
  az network private-dns link vnet list -g $rg -z privatelink.vaultcore.azure.net --query "[].{link:name, vnet:virtualNetwork.id}" -o table
done
```
If a link to `vnet-aks` already exists, skip creating a new zone in 1.3 and see [Troubleshooting](#troubleshooting).

### 1.2 Create a private endpoint subnet in the AKS VNet
**Virtual networks > vnet-aks > Settings > Subnets > + Subnet**

| Setting | Value |
|---|---|
| Name | `snet-aks-pe` |
| Starting address / size | `10.22.4.0` / **/27** (32 addresses) |
| Network security group | `nsg-aks` |
| Private endpoint network policy | **Network security groups** (lets NSG rules apply to the endpoint) |

**Save.** The subnet is free and stays after Day 18.

### 1.3 Create the private endpoint
**Key vaults > (Day 10 vault) > Settings > Networking > Private endpoint connections > + Create**

| Tab | Setting | Value |
|---|---|---|
| Basics | Resource group | **`rg-sc500-aks-cc`** (so Day 18's RG delete removes it) |
| | Name / NIC name | `pe-kv-aks` / `pe-kv-aks-nic` |
| | Region | Canada Central |
| Resource | Target sub-resource | **vault** |
| Virtual Network | Virtual network / Subnet | `vnet-aks` / `snet-aks-pe` |
| | Private IP configuration | Dynamically allocate |
| DNS | Integrate with private DNS zone | **Yes** |
| | Subscription / **Resource group** | **`rg-sc500-aks-cc`**. The wizard creates a **new** `privatelink.vaultcore.azure.net` zone there and links it to `vnet-aks`. **Do not pick the Day 10 zone's resource group.** |

**Review + create > Create.** Then confirm:

```bash
az network private-endpoint show -g $RG_AKS -n pe-kv-aks --query "{state:privateLinkServiceConnections[0].privateLinkServiceConnectionState.status, ip:customDnsConfigs[0].ipAddresses[0]}" -o jsonc
az network private-dns record-set a list -g $RG_AKS -z privatelink.vaultcore.azure.net --query "[].{name:name, ip:aRecords[0].ipv4Address}" -o table
az network private-dns link vnet list -g $RG_AKS -z privatelink.vaultcore.azure.net --query "[].{name:name, vnet:virtualNetwork.id, state:virtualNetworkLinkState}" -o table
```
Expected: `Approved`, an IP in `10.22.4.x`, one A record named after the vault with that IP, one link to `vnet-aks` in state `Completed`.

### 1.4 Prove resolution from the cluster
Run a short-lived DNS test pod in a non-restricted scratch namespace (it is deleted right after):

```bash
kubectl create ns dnstest
kubectl -n dnstest run dig --rm -i --restart=Never --image=$ACR.azurecr.io/pathfinder/frontend:v1 -- nslookup $KV.vault.azure.net
kubectl delete ns dnstest
```
Expected: the answer chain goes `<vault>.vault.azure.net` > `<vault>.privatelink.vaultcore.azure.net` > **10.22.4.x**. From Cloud Shell the same name resolves to a public IP, and access is refused there because public access is disabled.

---

## Part 2: Enable the Key Vault CSI add-on with rotation (10 min)

The portal's create page cannot set rotation, so use Cloud Shell:

```bash
az aks enable-addons -g $RG_AKS -n $AKS --addons azure-keyvault-secrets-provider \
  --enable-secret-rotation --rotation-poll-interval 2m
az aks show -g $RG_AKS -n $AKS --query addonProfiles.azureKeyvaultSecretsProvider -o jsonc
kubectl -n kube-system get pods -l 'app in (secrets-store-csi-driver,secrets-store-provider-azure)' -o wide
```

Expected: `enabled: true`, `config.enableSecretRotation: "true"`, `rotationPollInterval: 2m`, and one `aks-secrets-store-csi-driver-*` pod plus one `aks-secrets-store-provider-azure-*` pod per node, all `Running`.

Portal check: **Kubernetes service > Settings > Extensions + applications** (or **Cluster configuration > Add-ons**, depending on the portal version) lists the **Azure Key Vault Secrets Provider**.

> The add-on also creates its own managed identity, `azurekeyvaultsecretsprovider-aks-sc500-cc`, in the node resource group. You will **not** use it. It has no roles, and Workload Identity is the recommended model. Note it in your evidence so nobody grants it vault access later "to make it work".

---

## Part 3: Managed identity, service account, federation (15 min)

### 3.1 Create the user-assigned managed identity
**Managed Identities > + Create:** RG `rg-sc500-aks-cc`, Region Canada Central, Name `id-sc500-pathfinder-api`. **Review + create > Create.**

```bash
source ~/d17.env
echo "export UAMI_CLIENT_ID=$(az identity show -g $RG_AKS -n $UAMI --query clientId -o tsv)" >> ~/d17.env
echo "export UAMI_PID=$(az identity show -g $RG_AKS -n $UAMI --query principalId -o tsv)" >> ~/d17.env
source ~/d17.env && echo "client id set: ${UAMI_CLIENT_ID:0:8}..."
```

### 3.2 Create the Kubernetes service account
```bash
cd ~/SC-500 && git pull
cd ~/SC-500/IaC/day-17-workload-identity/k8s
envsubst '${UAMI_CLIENT_ID}' < 30-serviceaccount.yaml | kubectl apply -f -
kubectl -n $NS get sa $SA -o jsonpath='{.metadata.annotations}'; echo
```
The annotation `azure.workload.identity/client-id` tells the Workload Identity webhook which Azure identity this service account maps to. It is an identifier, not a secret.

### 3.3 Create the federated identity credential
**Managed Identities > id-sc500-pathfinder-api > Settings > Federated credentials > + Add credential**

| Setting | Value |
|---|---|
| Federated credential scenario | **Kubernetes accessing Azure resources** |
| Cluster issuer URL | the value of `$OIDC_ISSUER` (`echo $OIDC_ISSUER`; it ends with `/`) |
| Namespace | `pathfinder` |
| Service account | `pathfinder-api` |
| Subject identifier | auto-filled: `system:serviceaccount:pathfinder:pathfinder-api` |
| Name | `fic-aks-pathfinder-api` |
| Audience | `api://AzureADTokenExchange` (default) |

**Add.** Verify:

```bash
az identity federated-credential list -g $RG_AKS --identity-name $UAMI --query "[].{name:name, issuer:issuer, subject:subject, aud:audiences[0]}" -o jsonc
```

**What this trust means:** Entra will exchange a token for this identity **only** if the token was signed by **this cluster's** OIDC issuer **and** its subject is **exactly** `system:serviceaccount:pathfinder:pathfinder-api`. Another namespace, another service account or another cluster gets nothing (failure test in 6.4).

---

## Part 4: Least-privilege Key Vault role (5 min)

Grant **Key Vault Secrets User** (read secret values) on the **one secret**, not on the vault. Secret-level scope is supported for Key Vault RBAC.

The portal's secret blade needs data-plane access, which your browser does not have now that the vault is private-only. Role assignments are control-plane operations, so Cloud Shell works:

```bash
source ~/d17.env
az role assignment create --role "Key Vault Secrets User" \
  --assignee-object-id $UAMI_PID --assignee-principal-type ServicePrincipal \
  --scope "$KV_ID/secrets/$SECRET" -o none
az role assignment list --assignee $UAMI_PID --all --query "[].{role:roleDefinitionName, scope:scope}" -o table
```
Expected: **exactly one line**, `Key Vault Secrets User` on `.../vaults/<vault>/secrets/pathfinder-synthetic-config`.

Portal view (read-only check): **Key vaults > vault > Access control (IAM) > Role assignments**, filter by `id-sc500-pathfinder-api`. The scope column shows the secret, labelled as a child resource.

---

## Part 5: SecretProviderClass and the API pod (15 min)

### 5.1 Create the SecretProviderClass
```bash
cd ~/SC-500/IaC/day-17-workload-identity/k8s
envsubst '${UAMI_CLIENT_ID} ${KV} ${TENANT_ID} ${SECRET}' < 31-secretproviderclass.yaml | kubectl apply -f -
kubectl -n $NS get secretproviderclass pathfinder-kv -o yaml | grep -E "clientID|keyvaultName|objectName|usePodIdentity"
```
There is **no `secretObjects:` block**, so the driver does **not** copy the value into a Kubernetes Secret. The value exists only in the pod's in-memory (`tmpfs`) volume.

### 5.2 Redeploy the API with the identity and the volume
```bash
envsubst '${ACR}' < 32-api-with-secret.yaml | kubectl apply -f -
kubectl -n $NS rollout status deploy/api --timeout=180s
kubectl -n $NS get pods -l app=api
```

What changed from Day 16 (`diff` the two files to see it): label `azure.workload.identity/use: "true"`, `serviceAccountName: pathfinder-api`, a `csi` volume with `secretProviderClass: pathfinder-kv`, mounted **read-only**. Everything else (PSA `restricted` settings, limits) is unchanged, and the pod is admitted by PSA because `csi` and `projected` volumes are allowed in `restricted`.

If the pod is stuck in `ContainerCreating`, run `kubectl -n $NS describe pod -l app=api | tail -15` and check [Troubleshooting](#troubleshooting).

---

## Part 6: Prove the mount without printing the value (10 min)

Never `cat` the file in evidence. Prove **existence, permissions, size and a hash** instead.

### 6.1 File facts
```bash
API=$(kubectl -n $NS get pod -l app=api -o jsonpath='{.items[0].metadata.name}')
kubectl -n $NS exec $API -- ls -l /mnt/secrets-store/
kubectl -n $NS exec $API -- sh -c 'wc -c < /mnt/secrets-store/'$SECRET' ; sha256sum /mnt/secrets-store/'$SECRET' | cut -c1-16'
kubectl -n $NS exec $API -- sh -c 'mount | grep secrets-store'
kubectl -n $NS exec $API -- sh -c 'echo test > /mnt/secrets-store/x' 2>&1 | tail -1    # Read-only file system
```
Write down the first 16 characters of the hash as **H1**. The mount line shows `tmpfs ... ro`, so the value never touches the node's disk.

### 6.2 Version proof from Kubernetes (no value involved)
```bash
kubectl -n $NS get secretproviderclasspodstatus -o jsonpath='{range .items[*]}{.status.podName}{"  "}{range .status.objects[*]}{.id}{"  version="}{.version}{"\n"}{end}{end}'
```
Write down the version as **V1**. Compare with Key Vault metadata (control plane, works without data-plane access):

```bash
az keyvault secret list-versions --vault-name $KV -n $SECRET --query "[?attributes.enabled].{version:id, created:attributes.created}" -o table 2>&1 | tail -3
```
If that last command fails with `ForbiddenByConnection`/public access disabled, that is expected (it is a data-plane call). You confirm V1 in 7.1 while the firewall exception is open.

### 6.3 Prove there is no secret anywhere else
```bash
kubectl -n $NS get secrets                                        # No resources found
kubectl -n $NS get deploy api -o yaml | grep -iE "password|clientsecret|client_secret|AZURE_CLIENT_SECRET" || echo "no credential material in the manifest"
kubectl -n $NS exec $API -- sh -c 'env | grep -i azure | sed "s/=.*/=<redacted>/"'
```
Expected: no Kubernetes Secrets, no credential in the manifest. The environment shows only `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_AUTHORITY_HOST` and `AZURE_FEDERATED_TOKEN_FILE` (injected by the webhook). These are identifiers and a path, not secrets.

### 6.4 Failure test: an impostor service account cannot use the identity
The impostor service account carries the **same client-id annotation**, but there is no federated credential for its subject.

```bash
envsubst '${UAMI_CLIENT_ID} ${ACR}' < tests/not-federated.yaml | kubectl apply -f -
sleep 30; kubectl -n $NS describe pod impostor | grep -A3 -m1 FailedMount
```
Expected: `FailedMount ... AADSTS70021: No matching federated identity record found for presented assertion subject 'system:serviceaccount:pathfinder:impostor'`. The pod stays in `ContainerCreating` and never sees the secret.

```bash
kubectl delete -f <(envsubst '${UAMI_CLIENT_ID} ${ACR}' < tests/not-federated.yaml) --wait=false
```

**Lesson:** the client ID is not a secret. Knowing it gives nothing without a federated credential that matches the exact issuer and subject. In production, control **who can create service accounts and pods** in a namespace, because that is what the trust is bound to.

---

## Part 7: Rotate the secret and watch the file update (15 min)

Writing a new secret version is a data-plane call, so open a **narrow, temporary** firewall exception for your Cloud Shell IP, rotate, then close it. Day 13 used the same pattern.

### 7.1 Open the exception (2 minutes or less)
```bash
source ~/d17.env
MYIP=$(curl -s https://api.ipify.org); echo "Cloud Shell egress IP: $MYIP"
az keyvault update -n $KV --public-network-access Enabled --default-action Deny -o none
az keyvault network-rule add -n $KV --ip-address $MYIP/32 -o none
sleep 20
az keyvault secret list-versions --vault-name $KV -n $SECRET --query "[].{version:id, enabled:attributes.enabled, created:attributes.created}" -o table
```
Confirm the newest version's ID ends with **V1**.

### 7.2 Rotate (the value is never printed)
```bash
az keyvault secret set --vault-name $KV -n $SECRET \
  --value "synthetic-not-real-$(openssl rand -hex 8)" \
  --expires $(date -u -d "+30 days" +%Y-%m-%dT%H:%M:%SZ) -o none
date -u +"Rotated at %H:%M:%S UTC"
```

### 7.3 Close the exception immediately
```bash
az keyvault network-rule remove -n $KV --ip-address $MYIP/32 -o none
az keyvault update -n $KV --public-network-access Disabled -o none
az keyvault show -n $KV --query properties.publicNetworkAccess -o tsv    # Disabled
```

### 7.4 Watch the mounted file change
The driver polls every 2 minutes. Run this and wait for the hash and version to change (usually within 2 to 3 minutes):

```bash
for i in $(seq 1 8); do
  H=$(kubectl -n $NS exec $API -- sh -c "sha256sum /mnt/secrets-store/$SECRET | cut -c1-16")
  V=$(kubectl -n $NS get secretproviderclasspodstatus -o jsonpath='{.items[0].status.objects[0].version}')
  echo "$(date -u +%T)  hash=$H  version=$V"; sleep 30; done
```
Record **H2** and **V2** and the time from rotation to change.

```bash
kubectl -n kube-system logs -l app=secrets-store-csi-driver -c secrets-store --since=10m | grep -i -m3 rotat
kubectl -n $NS get events --field-selector reason=SecretRotationComplete 2>/dev/null | tail -2
```

**Important for real applications:** the **file** is updated in place, but the application must **re-read** it. An app that reads the file once at startup keeps the old value until restart. If you had synced to an environment variable, rotation would need a pod restart every time.

---

## Part 8: Remove the role, prove failure, restore (15 min)

### 8.1 Remove the data-plane role
```bash
source ~/d17.env
az role assignment delete --assignee $UAMI_PID --role "Key Vault Secrets User" --scope "$KV_ID/secrets/$SECRET"
az role assignment list --assignee $UAMI_PID --all -o table     # empty
date -u +"Role removed at %H:%M:%S UTC"
```
Wait **5 minutes** for RBAC propagation.

### 8.2 Prove a new pod cannot get the secret
```bash
kubectl -n $NS rollout restart deploy/api
sleep 60
kubectl -n $NS get pods -l app=api        # new pod ContainerCreating, old pod still Running
NEW=$(kubectl -n $NS get pods -l app=api --sort-by=.metadata.creationTimestamp -o jsonpath='{.items[-1:].metadata.name}')
kubectl -n $NS describe pod $NEW | grep -A4 -m1 FailedMount
```
Expected: `FailedMount ... failed to get keyvault client ... StatusCode=403 ... Code="Forbidden" ... does not have secrets get permission` (wording varies). The old pod keeps serving because the rollout never got a Ready replacement.

### 8.3 Prove refresh fails for the running pod
```bash
kubectl -n kube-system logs -l app=secrets-store-provider-azure --since=5m | grep -i -m3 -E "403|forbidden"
```
The running pod's file **still holds the last value** it fetched. Removing access stops **future** reads; it does **not** wipe values already delivered. Record this in your evidence: for a compromised workload, you must also **rotate the secret** at the source.

### 8.4 Restore
```bash
az role assignment create --role "Key Vault Secrets User" \
  --assignee-object-id $UAMI_PID --assignee-principal-type ServicePrincipal \
  --scope "$KV_ID/secrets/$SECRET" -o none
# kubelet retries the mount with back-off; allow up to 5 minutes
kubectl -n $NS rollout status deploy/api --timeout=600s
kubectl -n $NS get pods -l app=api
kubectl -n $NS logs deploy/frontend --tail=2      # api OK
```

---

## Part 9: Tradeoff exercise

Fill in the "Notes" column in your evidence log.

| Approach | How it works | Where the value lives | Rotation | App change | NCES fit |
|---|---|---|---|---|---|
| **CSI-mounted file** (today) | Driver fetches with Workload Identity, mounts `tmpfs` read-only | Node memory (pod volume) only | Automatic, every poll interval; app must re-read the file | Read a file path | **Yes**: no etcd copy, no code-level SDK, central audit in Key Vault logs |
| **Sync to a native Kubernetes Secret** (`secretObjects`) | Same, plus the driver creates a Kubernetes Secret | **etcd** + any pod/env that references it | Secret updates; env vars need a pod restart | None (env var or secret volume) | **Only if forced** by an app that can only read env vars. Then enable etcd encryption with KMS (Key Vault key), restrict `get secrets` RBAC tightly, and accept the extra copy. |
| **Direct SDK call with Workload Identity** | App uses `DefaultAzureCredential` / `WorkloadIdentityCredential` and calls Key Vault itself | App memory only | Immediate on next read; app controls caching | Code + SDK; pod needs egress to Entra and the vault's private IP (add a network policy) | **Yes**, best for apps that need many secrets, keys (sign/decrypt) or certificate operations. Same identity and federation as today. |

**Decision for NCES (write it in your own words):** CSI-mounted file by default; direct SDK for services that need cryptographic operations or many secrets; native Secret sync only with a documented exception, KMS etcd encryption and tight RBAC.

---

## Part 10: Failure test matrix

| # | Test | Command / place | Expected | Actual |
|---|---|---|---|---|
| 1 | Cloud Shell reads the secret (public, no exception) | `az keyvault secret show --vault-name $KV -n $SECRET` | Refused: public network access disabled | |
| 2 | AKS resolves the vault privately | 1.4 | 10.22.4.x | |
| 3 | Pod with federated SA mounts the secret | 6.1 | File present, read-only, hash H1 | |
| 4 | Write to the mount | 6.1 | Read-only file system | |
| 5 | No Kubernetes Secret, no client secret in manifest | 6.3 | None found | |
| 6 | Impostor SA with same client ID | 6.4 | `AADSTS70021`, FailedMount | |
| 7 | Rotation | 7.4 | H2 ≠ H1, V2 ≠ V1 within about 2 to 3 min | |
| 8 | Firewall exception closed | 7.3 | `Disabled` | |
| 9 | Role removed, new pod | 8.2 | FailedMount 403 | |
| 10 | Role removed, running pod | 8.3 | Keeps last value; provider logs 403 on refresh | |
| 11 | Role restored | 8.4 | Rollout completes, frontend "api OK" | |
| 12 | Identity has exactly one role at secret scope | Part 4 | 1 line | |

---

## Part 11: Stop the cluster and cost check

**Keep for Day 18:** identity, federated credential, service account, SecretProviderClass, the API deployment, the private endpoint and its zone. Day 18 deletes them with the resource group.

```bash
source ~/d17.env
az keyvault show -n $KV --query properties.publicNetworkAccess -o tsv     # Disabled (double check)
az aks stop -g $RG_AKS -n $AKS
az aks show -g $RG_AKS -n $AKS --query powerState.code -o tsv              # Stopped
az resource list -g $RG_AKS --query "[].{name:name, type:type}" -o table
```
Expected resources in `rg-sc500-aks-cc`: the cluster, the registry, `id-sc500-pathfinder-api`, `pe-kv-aks` + its NIC, and the `privatelink.vaultcore.azure.net` zone with its link.

**End-of-day cost check:** **Cost Management > Cost analysis**, group by **Resource**. New lines today: private endpoint (cents) and node hours. Fill in the checkpoint.

---

## Part 12: Bicep replay

Folder: [`IaC/day-17-workload-identity`](../../IaC/day-17-workload-identity)

```
main.bicep          resource-group scope, deploys INTO rg-sc500-aks-bicep-cc (the Day 16 replay):
                    UAMI + federated credential (issuer read from the cluster), private-only lab Key Vault (RBAC,
                    soft delete 7 days), synthetic secret with a random value generated at deploy time,
                    Key Vault Secrets User on the SECRET, private endpoint in snet-aks-pe + private DNS zone + link
main.bicepparam     names only, no secrets
k8s/                the same service account, SecretProviderClass and API manifests used in the portal lab
```

The replay creates its **own** vault, so the Day 10 vault and its DNS are never touched. The Day 16 replay already enables the CSI add-on with 2-minute rotation (`enableKeyVaultCsi = true`).

**Run it right after the Day 16 replay** (same short window), or skip it today and run both together later.

```bash
source ~/d16.env
cd ~/SC-500/IaC/day-17-workload-identity
B_RG=rg-sc500-aks-bicep-cc
az deployment group what-if -g $B_RG -n d17-bicep -f main.bicep -p main.bicepparam
az deployment group create  -g $B_RG -n d17-bicep -f main.bicep -p main.bicepparam
OUT=$(az deployment group show -g $B_RG -n d17-bicep --query properties.outputs -o json)

export UAMI_CLIENT_ID=$(echo $OUT | jq -r .uamiClientId.value) KV=$(echo $OUT | jq -r .keyVaultName.value) \
       TENANT_ID=$(echo $OUT | jq -r .tenantId.value) SECRET=$(echo $OUT | jq -r .secretName.value) \
       ACR=$(az deployment sub show -n d16-bicep --query properties.outputs.acrName.value -o tsv)
az aks get-credentials -g $B_RG -n aks-sc500-bicep-cc --overwrite-existing && kubelogin convert-kubeconfig -l azurecli
cd k8s
envsubst '${UAMI_CLIENT_ID}' < 30-serviceaccount.yaml | kubectl apply -f -
envsubst '${UAMI_CLIENT_ID} ${KV} ${TENANT_ID} ${SECRET}' < 31-secretproviderclass.yaml | kubectl apply -f -
envsubst '${ACR}' < 32-api-with-secret.yaml | kubectl apply -f -
kubectl -n pathfinder rollout status deploy/api && kubectl -n pathfinder exec deploy/api -- ls -l /mnt/secrets-store/
```

**Teardown of the replay:**
```bash
az group delete -n rg-sc500-aks-bicep-cc --yes --no-wait
# after the RG is gone, purge the soft-deleted lab vault so the name is free and nothing lingers
az keyvault list-deleted --query "[?starts_with(name,'kv-sc500-b')].name" -o tsv
az keyvault purge -n <name from above>
```
The role assignment at secret scope is deleted with the vault. Switch kubectl back to the portal cluster with `az aks get-credentials -g $RG_AKS -n $AKS --overwrite-existing`.

---

## Part 13: Production notes

**Identity design**
- **One user-assigned identity per workload**, one federated credential per (cluster, namespace, service account). Up to 20 federated credentials per identity, so multiple clusters (blue/green, regions) can share one identity.
- Bind trust to the namespace and service account. Then control **who can create service accounts and pods** in that namespace (Azure RBAC namespace scope, GitOps-only deployments), because that is the real security boundary.
- Never grant the CSI add-on's own identity (`azurekeyvaultsecretsprovider-*`) vault access. It is shared by every pod on the cluster.

**Key Vault**
- Least privilege at **secret scope** where a workload needs one or two secrets; vault scope with a dedicated vault per application/environment when it needs many. Separate vaults for dev/test/prod.
- **Purge protection on**, soft delete 90 days, diagnostic logs (`AuditEvent`) to the Sentinel workspace. Alert on `SecretGet` by unexpected identities and on 403 spikes.
- Set **expiry** on every secret and an Event Grid `SecretNearExpiry` subscription to drive rotation.

**Network**
- Private endpoints in the **hub or a shared-services VNet**, **one** `privatelink.vaultcore.azure.net` zone linked to every spoke (or resolved centrally through Azure DNS Private Resolver for on-premises). Today's per-spoke zone is a lab shortcut to avoid breaking Day 10/13 DNS.
- If apps call Key Vault directly (SDK), add an egress network policy that allows only the private endpoint IP on 443 and Entra endpoints (Cilium FQDN policies can name `login.microsoftonline.com`).

**Rotation**
- 2 minutes is fine for a lab. In production, 5 to 30 minutes is common; each mounted pod polls separately, so very short intervals at scale add Key Vault transactions and throttling risk.
- Design apps to **re-read** the file (file watcher) or to tolerate both old and new values during the overlap window (dual-secret rotation).

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| `FailedMount ... AADSTS70021 No matching federated identity record` for the real API pod | Issuer or subject mismatch (trailing `/`, wrong namespace or SA name) | Compare `az identity federated-credential list` with `$OIDC_ISSUER` and `system:serviceaccount:pathfinder:pathfinder-api` exactly |
| `FailedMount ... 403 Forbidden` | Role missing, scope typo, or RBAC not yet propagated | Part 4; wait 5 minutes; vault must use Azure RBAC |
| `FailedMount ... dial tcp <public IP>:443 ... i/o timeout` or `ForbiddenByConnection` | Nodes resolve the vault publicly: zone not linked to `vnet-aks`, or the A record is missing | 1.3 checks; `nslookup` from 1.4 must return 10.22.4.x |
| PE wizard error "zone already linked" | `vnet-aks` is already linked to another `privatelink.vaultcore.azure.net` zone | Use that zone instead, but only if `vnet-app` is not linked to it too (otherwise you hit the record-overwrite problem); else remove the old link |
| `kubectl exec` hash never changes after rotation | Rotation not enabled, or the new version is disabled/expired | Part 2 config; `az keyvault secret list-versions` during the 7.1 window |
| Pod rejected by PSA after adding the volume | Using a `hostPath` or missing securityContext | Use the provided `32-api-with-secret.yaml` (csi volume is allowed in `restricted`) |
| `az keyvault network-rule add` succeeds but `secret set` still 403 | Firewall change takes up to a minute; or Cloud Shell IP changed | Wait 30 s; re-check `curl -s https://api.ipify.org` |
| Bicep: secret resource fails `ForbiddenByFirewall` | Rare, ARM path blocked by vault firewall | Redeploy with the vault temporarily `publicNetworkAccess: 'Enabled'` + your IP, then set back to `Disabled` |

---

## Evidence checklist

Copy [`templates/evidence-log.md`](../../templates/evidence-log.md) to `labs/completed/day-17.md` and attach:

- [ ] Cost checkpoint at start and end
- [ ] Private endpoint state, A record and VNet link; `nslookup` from the cluster showing 10.22.4.x
- [ ] CSI add-on config (rotation true, 2m) and driver/provider pods Running
- [ ] Federated credential (issuer + subject); service account annotation (client ID redacted)
- [ ] Role assignment list: one line, Key Vault Secrets User at secret scope
- [ ] `ls -l`, byte count and 16-char hash (H1), version V1. **Never the value.**
- [ ] "Read-only file system" and "No resources found" (no Kubernetes Secret)
- [ ] Impostor `AADSTS70021`
- [ ] Rotation: H2/V2 and the time to change; firewall back to `Disabled`
- [ ] Role removal: FailedMount 403 on the new pod; running pod keeps last value; restore success
- [ ] Tradeoff table + decision
- [ ] `powerState: Stopped`

Redact tenant/subscription IDs, client IDs, object IDs and public IPs.

---

## Sources

- [Deploy and configure Workload Identity on AKS](https://learn.microsoft.com/azure/aks/workload-identity-deploy-cluster) · [Workload Identity overview](https://learn.microsoft.com/azure/aks/workload-identity-overview)
- [Key Vault provider for Secrets Store CSI driver](https://learn.microsoft.com/azure/aks/csi-secrets-store-driver) · [Connect your identity to the CSI driver (Workload Identity)](https://learn.microsoft.com/azure/aks/csi-secrets-store-identity-access) · [CSI configuration and rotation](https://learn.microsoft.com/azure/aks/csi-secrets-store-configuration-options)
- [Federated identity credentials on managed identities](https://learn.microsoft.com/entra/workload-id/workload-identity-federation-create-trust-user-assigned-managed-identity)
- [Key Vault RBAC guide (secret-scope assignments)](https://learn.microsoft.com/azure/key-vault/general/rbac-guide) · [Key Vault private link](https://learn.microsoft.com/azure/key-vault/general/private-link-service) · [Key Vault network security](https://learn.microsoft.com/azure/key-vault/general/network-security)
- [Private endpoint DNS configuration](https://learn.microsoft.com/azure/private-link/private-endpoint-dns) · [Private endpoint DNS integration at scale](https://learn.microsoft.com/azure/cloud-adoption-framework/ready/azure-best-practices/private-link-and-dns-integration-at-scale)
- Prices: [Private Link pricing](https://azure.microsoft.com/pricing/details/private-link/) · [Azure DNS pricing](https://azure.microsoft.com/pricing/details/dns/) · [Key Vault pricing](https://azure.microsoft.com/pricing/details/key-vault/)
