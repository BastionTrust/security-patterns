<p align="center">
  <img src="https://img.shields.io/badge/Pattern-P1-7C3AED?style=for-the-badge" alt="Pattern P1">
  <img src="https://img.shields.io/badge/Azure-All--Native-0078D4?style=for-the-badge&logo=microsoftazure&logoColor=white" alt="Azure all-native">
  <img src="https://img.shields.io/badge/Origin-Private%20Link-0D9488?style=for-the-badge" alt="Private Link origin">
  <img src="https://img.shields.io/badge/Live%20Lab-Verified%20Dec%2026%2C%202026-10B981?style=for-the-badge" alt="Live lab verified December 26, 2026">
  <img src="https://img.shields.io/badge/IaC-ARM%20%7C%20Bicep%20%7C%20Terraform-F59E0B?style=for-the-badge" alt="ARM, Bicep, Terraform">
  <img src="https://img.shields.io/badge/Governance-Azure%20Policy-DC2626?style=for-the-badge" alt="Azure Policy">
  <a href="https://youtu.be/mKDSJpBrjU0"><img src="https://img.shields.io/badge/Watch-Episode%202-FF0000?style=for-the-badge&logo=youtube&logoColor=white" alt="Watch Episode 2"></a>
</p>

# 🛡️ Pattern P1 — All-Native Azure, Private Origin

**Series:** Web Applications Exposed to the Internet · **Episode 2**

> ▶️ **Watch the episode:** [Azure Web App Private Pattern (P1): Front Door WAF, Private Link & Hub Firewall](https://youtu.be/mKDSJpBrjU0) on the BastionTrust YouTube channel.

- LinkedIn: [Bastion Trust](https://www.linkedin.com/company/bastion-trust/)

Internet traffic enters through **Azure Front Door Premium** with a **web application firewall (WAF)**, reaches the **App Service** origin only over **Private Link**, and the app's outbound traffic leaves through **regional VNet integration** and a spoke route table to a **hub Azure Firewall**. Backend services such as **Key Vault** are reachable only through private endpoints and private DNS. No third-party security products are required.

<p align="center">
  <img src="architecture-diagram-p1-live-lab.png" alt="Pattern P1 actual live-lab architecture: Internet users to Azure Front Door Premium with WAF, over Private Link to a 100% private App Service, outbound through VNet integration and the hub Azure Firewall, and a private Key Vault reached through a private endpoint and privatelink.vaultcore.azure.net" width="100%">
</p>

<p align="center"><em>Actual architecture of the P1 live lab deployed in BastionTrust-Lab (West US 2, December 26, 2026). Lab name suffixes are omitted.</em></p>

| Folder | What it contains |
|---|---|
| [`arm/`](arm/) | Sanitized ARM template exported from the live lab, plus a parameters file |
| [`bicep/`](bicep/) | Bicep (`main.bicep`, `main.bicepparam`) that builds the full topology |
| [`terraform/`](terraform/) | Terraform using the `azurerm` provider (`~> 4.0`) |
| [`azure-policy/`](azure-policy/) | Five custom policy definitions and the P1 security baseline initiative |
| [`cspm/`](cspm/) | CSPM Cloud Configuration Rules for continuous posture-drift detection |

---

## 🗺️ Architecture

```mermaid
flowchart LR
    U["🌐 Internet users"]:::edge
    subgraph AFD["Azure Front Door Premium (global)"]
        W["WAF policy<br/>Default Rule Set 2.2 (Block)<br/>Bot Manager 1.1 (Block)<br/>Prevention mode"]:::waf
        EP["Front Door endpoint"]:::edge
    end
    subgraph SPOKE["Spoke VNet 10.1.0.0/16"]
        APP["App Service (B1 Linux)<br/>publicNetworkAccess: Disabled<br/>HTTPS only · FTPS disabled<br/>SCM/FTP basic auth disabled<br/>System-assigned managed identity"]:::app
        INT["snet-app-int 10.1.1.0/24<br/>delegated Microsoft.Web/serverFarms<br/>private subnet · route table attached"]:::net
        PE["snet-pe 10.1.2.0/24<br/>Private endpoint pe-kv"]:::net
        KV["Key Vault<br/>publicNetworkAccess: Disabled<br/>RBAC authorization"]:::data
        DNS["Private DNS zone<br/>privatelink.vaultcore.azure.net<br/>linked to spoke"]:::data
    end
    subgraph HUB["Hub VNet 10.0.0.0/16"]
        FW["Azure Firewall Standard<br/>private IP 10.0.1.4"]:::fw
    end
    OUT["🌍 Internet egress<br/>stable firewall public IP"]:::edge

    U -->|HTTPS| EP --> W
    W ==>|"Private Link origin<br/>(manual approval)"| APP
    APP -->|"VNet integration + Route All"| INT
    INT -->|"UDR 0.0.0.0/0 → Virtual appliance"| FW
    FW --> OUT
    APP -.->|"Managed identity"| PE --> KV
    DNS -.-> PE
    HUB <-.->|"VNet peering"| SPOKE

    classDef edge fill:#DBEAFE,stroke:#1D4ED8,color:#1E3A8A
    classDef waf fill:#FEE2E2,stroke:#DC2626,color:#7F1D1D
    classDef app fill:#DCFCE7,stroke:#16A34A,color:#14532D
    classDef net fill:#EDE9FE,stroke:#7C3AED,color:#4C1D95
    classDef data fill:#FEF3C7,stroke:#D97706,color:#78350F
    classDef fw fill:#FFEDD5,stroke:#EA580C,color:#7C2D12
```

**How traffic flows**

1. **Inbound:** the browser connects to the Front Door endpoint. The WAF inspects the request at the edge. Front Door then forwards allowed requests to the Web App through a private endpoint that Front Door creates in its own managed regional private network. Front Door never joins your VNet.
2. **Origin lockdown:** with `publicNetworkAccess: Disabled`, the Web App and its Kudu/SCM deployment site reject direct public requests.
3. **Outbound:** regional VNet integration places the app's outbound traffic into `snet-app-int`. With Route All enabled, internet-bound traffic enters the VNet, and the route `0.0.0.0/0` → virtual appliance sends it to the hub firewall.
4. **Backend:** the app reaches Key Vault through the private endpoint in `snet-pe`, resolved by `privatelink.vaultcore.azure.net`, and authenticates with its managed identity.

---

## 📦 SKU and Private DNS zone matrix

| Component | P1 requirement | Why |
|---|---|---|
| Azure Front Door | **Premium** (`Premium_AzureFrontDoor`) | Managed WAF rule sets, bot protection, and Private Link origins are Premium only. Standard supports custom WAF rules only. |
| WAF Default Rule Set | **Microsoft_DefaultRuleSet 2.2** (newest; based on OWASP CRS 3.3.4) | 2.1 is the previous version. DRS defaults to **Detection** mode, so switch to **Prevention**. |
| WAF Bot Manager | **Microsoft_BotManagerRuleSet 1.1** | Premium. Bad bots blocked, good bots allowed, unknown bots logged by default. |
| App Service plan | **Basic (B1)** or higher | Private endpoints and regional VNet integration need Basic or higher. Front Door Private Link does **not** support deployment slots. |
| Azure Firewall | **Standard** | Application (FQDN) rules, threat intelligence, DNS proxy. Premium adds IDPS and TLS inspection. |
| Key Vault | Standard, RBAC authorization | Public network access disabled, reached by private endpoint. |
| Public IP | Standard, static | Required by Azure Firewall. |

| Private endpoint target | Private DNS zone | In this package |
|---|---|---|
| Key Vault | `privatelink.vaultcore.azure.net` | ✅ Deployed and linked to the spoke VNet |
| App Service / Functions (for private deployments and `scm`) | `privatelink.azurewebsites.net` (zone groups also add `<app>.scm.privatelink.azurewebsites.net`) | ➕ Add when CI/CD runners deploy privately |
| Azure SQL Database | `privatelink.database.windows.net` | ➕ Add with a SQL backend |
| Blob Storage | `privatelink.blob.core.windows.net` | ➕ Add with a Storage backend |

> Front Door's Private Link connection to the Web App lives in Front Door's managed network, so it does not need a private DNS zone in your VNet.

---

## ✅ Live lab verification results

Verified in **BastionTrust-Lab**, West US 2, on **December 26, 2026**. The lab exported 36 resources.

| Check | Expected | Observed |
|---|---|---|
| `GET /` through the Front Door endpoint **before** approving Private Link | No origin traffic | Front Door error (`404` from Front Door) while the connection was pending |
| `GET /` through the Front Door endpoint **after** manual approval | `200` | ✅ `HTTP/2 200` |
| Front Door Private Link auto-approval | Never auto-approves | ✅ Connection stayed pending until approved manually |
| WAF policy | Prevention, DRS 2.2 Block, Bot Manager 1.1 Block | ✅ `mode: Prevention`, both rule sets `Block` |
| SQL injection / XSS probe through Front Door | `403` | ✅ `403` |
| Direct `https://<app>.azurewebsites.net` | Blocked | ✅ `HTTP/1.1 403 Ip Forbidden` |
| Direct `https://<app>.scm.azurewebsites.net` (Kudu/SCM) | Blocked | ✅ `HTTP/1.1 403 Ip Forbidden` |
| **Public network access after approving Front Door Private Link** | Docs disagree on auto-disable | ⚠️ **Stayed `Enabled`.** It was set to `Disabled` manually. |
| Web App settings | HTTPS only, FTPS disabled, Route All | ✅ `httpsOnly: true`, `ftpsState: Disabled`, `vnetRouteAllEnabled: true` |
| Hub firewall and spoke route | `0.0.0.0/0` → firewall private IP | ✅ Azure Firewall private IP `10.0.1.4`; route `default-to-afw` linked to `snet-app-int` (private subnet) |
| Key Vault | Private only | ✅ `publicNetworkAccess: Disabled`, RBAC enabled, private endpoint in `snet-pe`, zone linked to spoke |

> [!WARNING]
> **Approving the Front Door Private Link connection does not lock down the origin by itself.** In the live lab the Web App's public network access stayed **Enabled** after approval. Always set **Public network access: Disabled** explicitly and verify it, which is why the P1 policy initiative checks it.

> [!NOTE]
> The lab confirmed the route and firewall wiring. It did not capture an outbound egress test from inside the app, so the README does not claim a measured egress result.

---

## ⚠️ Gotchas to design for

- **Manual approval:** Front Door Private Link connections are never auto-approved, even in the same subscription. The deployment reports success while no traffic flows until you approve.
- **Region:** Front Door Private Link is available only in regions with Availability Zones. Using the nearest supported region adds latency.
- **Origin groups:** you cannot mix public and private origins in one origin group.
- **Slots:** Front Door Private Link is not supported with App Service deployment slots.
- **Origin host header:** if the origin host header is left blank in IaC, the incoming custom domain is forwarded, which breaks routing unless that domain is bound on the app. All three templates set it to the app's default host name.
- **WAF defaults:** DRS starts in Detection mode. Changing the managed rule set version in the portal resets previous exclusions and rule overrides.
- **Route All:** the portal checkbox **Outbound internet traffic** routes application traffic. Routing configuration traffic (image pulls, and similar) is set with `outboundVnetRouting.allTraffic` through the Azure CLI or IaC.
- **Private deployments:** with public network access disabled, Kudu/SCM is not publicly reachable. Use VNet-connected runners (self-hosted agents, Managed DevOps Pools, or GitHub larger runners with Azure VNet private networking) and the `privatelink.azurewebsites.net` zone including the `scm` record.
- **Subnets:** the integration subnet must be dedicated and delegated to `Microsoft.Web/serverFarms`, and private endpoints need a separate subnet.

---

## 🚀 Quickstart

Pick globally unique names for the Web App, Key Vault, and Front Door endpoint. Azure Firewall and Front Door Premium are billed while deployed, so delete the resource group when you are done testing.

### ARM

```bash
az group create -n rg-bt-p1-demo -l westus2
az deployment group create \
  -g rg-bt-p1-demo \
  --template-file arm/p1-template.json \
  --parameters arm/p1-template.parameters.json
```

### Bicep

```bash
az group create -n rg-bt-p1-demo -l westus2
az deployment group create \
  -g rg-bt-p1-demo \
  --template-file bicep/main.bicep \
  --parameters bicep/main.bicepparam
```

The Bicep and Terraform versions also grant the Web App's managed identity the **Key Vault Secrets User** role (set `assignKeyVaultRole` / `assign_key_vault_role` to `false` if the deployer cannot create role assignments).

### Terraform

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars   # edit the globally unique names
terraform init
terraform plan
terraform apply
```

### Azure Policy

See [`azure-policy/README.md`](azure-policy/README.md) to create the definitions and initiative and assign it in **Audit** mode first, then **Deny**.

### After deployment (required)

1. Open the Web App → **Networking** → **Private endpoints** and **approve** the pending Front Door connection.
2. Confirm **Public network access** is **Disabled** on the Web App. Do not assume approval changed it.
3. Wait a few minutes, then request the Front Door endpoint host name (template output `frontDoorEndpointHostName`). Expect `200`.
4. Request the app's default host name and `<app>.scm.azurewebsites.net`. Expect `403 Ip Forbidden`.
5. Send a WAF test request with a SQL injection or XSS query string through Front Door. Expect `403`.

---

## 📋 Pattern P1 ARB sign-off checklist

| # | Control | Evidence to attach | Done |
|---|---|---|---|
| 1 | Front Door profile SKU is **Premium** | Profile overview | ☐ |
| 2 | WAF policy is **Prevention**, with **Default Rule Set 2.2** and **Bot Manager 1.1** | WAF policy settings and managed rules | ☐ |
| 3 | WAF policy is bound to the Front Door endpoint through a security policy | Security policies blade | ☐ |
| 4 | Origin uses **Private Link**, and the connection is **Approved** | Origin settings and app private endpoint connections | ☐ |
| 5 | Origin host header is set explicitly to the app host name | Origin settings | ☐ |
| 6 | Web App **Public network access: Disabled**, checked after approval | Networking page | ☐ |
| 7 | Direct app and Kudu/SCM host names return `403` | Test output | ☐ |
| 8 | **HTTPS only** on, minimum TLS 1.2 | Configuration → General settings | ☐ |
| 9 | **FTPS** disabled; **SCM and FTP basic authentication** disabled | Configuration → General settings | ☐ |
| 10 | System-assigned **managed identity** enabled; Key Vault access through RBAC, no secrets in settings | Identity page and Key Vault IAM | ☐ |
| 11 | Regional VNet integration on a dedicated delegated subnet, **Route All** enabled | VNet integration page | ☐ |
| 12 | Route table on the integration subnet: `0.0.0.0/0` → virtual appliance → hub firewall private IP | Route table routes and subnet association | ☐ |
| 13 | Integration subnet is a private subnet (no default outbound access) | Subnet settings | ☐ |
| 14 | Hub and spoke peering connected in both directions | Peerings | ☐ |
| 15 | Key Vault **public network access disabled**, private endpoint approved, `privatelink.vaultcore.azure.net` linked to the VNet | Key Vault networking and private DNS links | ☐ |
| 16 | Deployment path uses VNet-connected runners if public access is disabled | Pipeline design | ☐ |
| 17 | No deployment slots relied on for Front Door Private Link | App design | ☐ |
| 18 | P1 policy initiative assigned (Audit, then Deny) | Policy assignments and compliance | ☐ |

### CSPM and Cloud Configuration Rules

Cloud Security Posture Management (CSPM) continuously detects drift after deployment and complements Azure Policy preventive guardrails. [`cspm/p1-cspm-cloud-config-rules.json`](cspm/p1-cspm-cloud-config-rules.json) lists 29 Cloud Configuration Rules (CCRs) for Pattern P1, with the resource type, property, expected value, and severity for each, plus mapping notes for Microsoft Defender for Cloud, Wiz, Prisma Cloud, and Orca Security. They cover:

- **Edge:** Front Door Premium, WAF enabled and in Prevention mode with Default Rule Set 2.2 and Bot Manager 1.1 in Block, WAF attached to the endpoint, Private Link origin with an explicit origin host header, and the Front Door Private Link connection approved.
- **Origin:** App Service `publicNetworkAccess: Disabled`, HTTPS only, TLS 1.2 or later, FTPS disabled, SCM/FTP basic authentication disabled, and a system-assigned managed identity.
- **Outbound:** regional VNet integration on the delegated `snet-app-int` subnet with `vnetRouteAllEnabled: true`, the spoke route table sending `0.0.0.0/0` to the hub Azure Firewall, a private integration subnet, connected hub and spoke peerings, and an approved egress allowlist.
- **Backend:** Key Vault `publicNetworkAccess: Disabled`, RBAC authorization, an approved private endpoint in `snet-pe`, and `privatelink.vaultcore.azure.net` linked to the spoke with a private DNS zone group.
- **Detective:** diagnostic settings sending Front Door, App Service, Azure Firewall, and Key Vault logs to Log Analytics with Microsoft Sentinel, and Microsoft Defender for Cloud plans (Defender CSPM, App Service, and Key Vault).

---

## 🔎 Validation performed on this package

- All JSON files parse with `python3 -m json.tool`.
- `az deployment group validate` succeeds for `arm/p1-template.json`. The subnets are defined as separate `Microsoft.Network/virtualNetworks/subnets` resources, because inline subnet definitions are not registered as template resources and validation failed on references to `snet-pe`.
- `bicep build` compiles `main.bicep` and `main.bicepparam` with no errors or warnings.
- `terraform validate` passes with `azurerm` 4.x.
- Subscription IDs, tenant IDs, resource GUIDs, the lab public IP, and lab-specific name suffixes were removed from the ARM export and replaced with parameters.

The sanitized ARM template is derived from the live export. Runtime-only child resources (private endpoint connection records, private DNS A/SOA records, host name bindings, and the VNet integration connection record) and child resources already defined inline on their parents were removed so the template can be redeployed. The templates were compiled and validated locally; they were not redeployed as a single template in the lab.
