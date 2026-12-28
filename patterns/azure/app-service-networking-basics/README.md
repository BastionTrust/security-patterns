<p align="center">
  <img src="../../../assets/bastiontrust_github_banner.png" alt="BastionTrust — Open-Source Enterprise Security Architecture Patterns" width="100%">
</p>

<p align="center">
  <a href="https://youtu.be/e_XXlaKNeoA"><img src="https://img.shields.io/badge/Watch-Episode%201-FF0000?style=for-the-badge&logo=youtube&logoColor=white" alt="Watch Episode 1"></a>
  <img src="https://img.shields.io/badge/Cloud-Azure%20App%20Service-0078D4?style=for-the-badge&logo=microsoftazure&logoColor=white" alt="Cloud: Azure App Service">
  <img src="https://img.shields.io/badge/Live--Portal-Verified-F59E0B?style=for-the-badge" alt="Live-Portal Verified">
  <img src="https://img.shields.io/badge/Status-Live-10B981?style=for-the-badge" alt="Status: Live">
</p>

# Azure Web Apps & Function Apps: Networking Security Basics

**Episode 1 reference guide and Architecture Review Board (ARB) sign-off checklist**

- Watch: [Azure Web Apps & Function Apps Security Basics | Every Networking Setting Explained (Ep. 1)](https://youtu.be/e_XXlaKNeoA)
- Series: Web Applications Exposed to the Internet
- LinkedIn: [Bastion Trust](https://www.linkedin.com/company/bastion-trust/)
- Verified: live 2026 Azure Portal, December 26, 2026, on a Flex Consumption Function App and a Free (F1) Web App, and cross-checked against Microsoft Learn.
- Status: Live

Portal labels and defaults change. Each observation below carries the date it was verified. If your portal differs, trust what you see and [report the gotcha](../../../.github/ISSUE_TEMPLATE/portal-gotcha.yml).

## 1. What this pattern covers

Azure Web Apps and Azure Function Apps both run on Azure App Service, so they share the same networking screens. This guide covers the baseline every internet-facing app should be reviewed against:

- **Two doors.** Every app has a public site (the front door, `<app>.azurewebsites.net`) and an advanced tools site, also known as the Kudu or source control management (SCM) site (the back door, `<app>.scm.azurewebsites.net`). Code is deployed through the back door, and developers use it to browse files, read deployment logs, and open a console. Locking the front door does not lock the back door.
- **Two directions.** Inbound traffic comes in to the app. Outbound traffic is what the app sends out, for example to a database. Azure controls them with separate settings.
- **Public by default.** Microsoft documents that for all apps hosted on App Service, the default entry point is publicly available (except an internal load balancer App Service Environment).

Review question for every control: who can reach the front door, and who can reach the back door?


## Security boundary at a glance

Inbound and outbound use different settings. The Kudu back door is a separate door from the public site.

```mermaid
flowchart LR
  callers["Internet callers"]
  fd["Azure Front Door<br/>WAF"]
  main["Main site<br/>front door"]
  kudu["Advanced tool site<br/>Kudu back door"]
  pe["Private endpoint<br/>inbound only"]
  app["Web App /<br/>Function App"]
  vnet["VNet integration<br/>outbound only"]
  subnet["Private subnet"]
  fw["Hub firewall<br/>or NAT gateway"]
  paas["Backend PaaS<br/>private endpoints"]

  callers --> main
  callers --> fd
  fd -->|"AzureFrontDoor.Backend + X-Azure-FDID"| main
  callers -.->|"separate door"| kudu
  pe --> app
  main --> app
  kudu --> app
  app --> vnet
  vnet --> subnet
  subnet --> fw
  subnet --> paas

  classDef azure fill:#0078D4,stroke:#38BDF8,color:#ffffff
  classDef front fill:#0EA5E9,stroke:#7DD3FC,color:#082F49
  classDef kudu fill:#B91C1C,stroke:#FCA5A5,color:#ffffff
  classDef priv fill:#047857,stroke:#6EE7B7,color:#ffffff
  classDef fw fill:#B45309,stroke:#FCD34D,color:#ffffff
  classDef callers fill:#1E3A5F,stroke:#94A3B8,color:#ffffff

  class callers callers
  class fd,main front
  class kudu kudu
  class pe,vnet,subnet,paas priv
  class fw fw
  class app azure
```


## 2. Portal paths (verified December 26, 2026)

| Area | Path |
|---|---|
| Networking overview, public network access, access restrictions, private endpoints, virtual network integration | **Settings → Networking** |
| HTTPS Only, minimum TLS, basic authentication publishing credentials, FTP state | **Settings → Configuration → General settings** |
| Managed identity | **Settings → Identity** |

On the live 2026 tenant, the left menu shows **Settings → Networking**. There is no "Infrastructure" section.

### Networking overview, as observed on a new Flex Consumption Function App

| Row | Observed value |
|---|---|
| Public network access | Enabled with no access restrictions |
| App assigned address | Not configured |
| Private endpoints | 0 private endpoints |
| Inbound IPv4 addresses / Inbound IPv6 addresses | Dynamic |
| Optional inbound services | Azure Front Door (View details) |
| Virtual network integration | Not configured |
| Hybrid connections | Not supported (Flex Consumption) |
| Outbound DNS | Default (Azure-provided) |
| Outbound IPv4 addresses / Outbound IPv6 addresses | Dynamic |

## 3. Inbound security

### 3.1 Public network access

Select **Public network access** under **Inbound traffic configuration** to open the **Access Restrictions** page. The three choices are:

| Choice | Effect |
|---|---|
| Enabled from all networks (This will clear all current access restrictions) | Opens the public entry point. |
| Enabled from select virtual networks and IP addresses | Keeps public access on, limited to the sources you list. |
| Disabled | Blocks incoming traffic through the public entry point, except traffic arriving through a private endpoint. |

Defaults: on a new app with no private endpoint, public access is open. If the setting was never chosen and a private endpoint exists, the default becomes disabled.

### 3.2 Access restrictions

An access restriction is an allow or deny rule with a priority. Rules are evaluated in priority order, lowest number first.

- **Source types:** IPv4, IPv6, Virtual Network (service endpoints), and Service Tag. Limit: 512 rules.
- **Unmatched rule action:** allows or denies traffic that matched no rule. If you do not set it: with no rules, everything is allowed; once one or more rules exist, unmatched traffic is implicitly denied. On the new app, the Main site showed a default row with priority `2147483647`, "Allow all", source Any, action Allow.
- **Scope:** access restrictions apply to inbound access only, and they do not apply to traffic entering through a private endpoint.
- **Developer impact:** access restriction rules that block public access to your site can also block services such as log streaming.
- Access restrictions are available on all App Service plans and all function-hosting options.

### 3.3 Main site vs. Advanced tool site (the Kudu back door)

> [!CAUTION]
> **Kudu / SCM back door trap.** On the **Advanced tool site** tab, **"Use main site rules"** is **unchecked** by default, and the back door's **Unmatched rule action** is **Allow**. Locking the front door does not lock the back door. The details below are the live December 26, 2026 observation.


Below the rules are two tabs: **Main site** (the front door) and **Advanced tool site** (the back door). Each can have its own rules.

**Live default, December 26, 2026:** on the **Advanced tool site** tab, the checkbox **"Use main site rules"** is **unchecked** by default, and the back door's **Unmatched rule action** is **Allow**. So by default the back door does not follow the front door's rules, and it stays open to the internet.

Fix, choose one:
- Tick **Use main site rules** so the back door follows the front door's rules. When selected, the back door's own rules list is hidden.
- Leave it unchecked and give the back door its own, stricter list.
- To keep the customer site public while closing only the back door, set the advanced tool site's unmatched rule action to Deny, and deploy through a private endpoint.

### 3.4 Azure Front Door: service tag plus Front Door ID

If traffic reaches the app through Azure Front Door, restrict the origin so callers cannot bypass Front Door and its web application firewall:

1. Add an access restriction with source type **Service Tag** and the tag **`AzureFrontDoor.Backend`** (listed under Frequently used).
2. In the rule's HTTP header filters, add **`X-Azure-FDID`** set to your Front Door profile's unique ID. This rejects traffic that arrives through someone else's Front Door.

The portal also offers the header filters `X-Forwarded-Host`, `X-Forwarded-For`, and `X-FD-HealthProbe`.

### 3.5 Private endpoints

> [!IMPORTANT]
> **Private endpoints are inbound-only.** A private endpoint carries incoming traffic to the app. It does not carry the app's outbound traffic, and it does not close public access by itself. DNS integration uses the private DNS zone **`privatelink.azurewebsites.net`**, including a separate record for the `scm` back door.


A private endpoint gives the app a private IP address inside your virtual network, so callers there reach it without crossing the public internet.

- **Inbound only.** The private endpoint is used only for incoming traffic to the app. Outgoing traffic does not use it.
- **Does not close the public door by itself.** Private endpoints and public access can coexist. For isolation, also set Public network access to **Disabled**. The Private endpoints page warns that access restriction settings allow access from public networks, so protection from private endpoints is not satisfied while public access remains open.
- **DNS.** The private DNS zone is **`privatelink.azurewebsites.net`**. Public DNS adds a CNAME from the app hostname to `<app>.privatelink.azurewebsites.net`. The back door needs a second record, `<app>.scm.privatelink.azurewebsites.net`. Azure Private DNS zone groups add the SCM record automatically; if you manage DNS yourself, forgetting it can break deployments.
- **Express vs. Advanced.** **+ Add** offers **Express** and **Advanced**. Express sets **"Integrate with private DNS zone"** to **Yes** and creates `privatelink.azurewebsites.net` in the resource group of the selected subnet (verified December 26, 2026).
- **Limits:** FTP is not supported through a private endpoint. IP-based TLS is not supported with private endpoints. Service endpoint rules are not supported on apps with a private endpoint. Virtual network integration cannot use the same subnet as the private endpoint. Up to 100 private endpoints per slot, and slots are configured separately.

## 4. Outbound security

By default, an app can reach the internet, but not private resources inside your virtual network.

### 4.1 Regional virtual network integration

Virtual network integration connects the app's outbound calls to a subnet in your virtual network, so it can reach private databases, storage accounts, and key vaults.

- **Outbound only.** It is used only to make outbound calls from the app into the virtual network. It does not give anyone private inbound access to the app; that is the private endpoint's job.
- **Private subnet default, December 26, 2026:** new subnets were created with **"Enable private subnet (no default outbound access)"** turned **ON** by default. A private subnet has no built-in path out to the internet, so if the app must reach the internet through it, plan for a NAT gateway or a firewall.
- **Routing choice:** without outbound internet traffic routing, only private (RFC 1918) traffic and service endpoints on the integration subnet go into the virtual network. Turning on **Outbound internet traffic**, often called Route All, sends all outbound traffic into the virtual network, for example through a firewall or NAT gateway.
- **Route All default is not settled.** Microsoft Learn describes the default inconsistently, and the toggle was not captured live (it needs a Basic or higher plan). On dedicated plans, check the toggle on your own app. The Flex Consumption virtual network integration form shows only Subscription, Virtual Network, Subnet, and Connect / Cancel, with no Route All toggle; on Flex Consumption, all traffic is already routed through the virtual network.
- **Hybrid connections** let the app call one specific TCP host and port in another network, such as an on-premises database. They are outbound only. For function apps they are Windows only, and they are not supported on Flex Consumption or Consumption.

### 4.2 Hub firewall routing

When the integration subnet is private, or when Route All sends internet-bound traffic into the virtual network, outbound traffic needs a controlled egress path. In a hub-and-spoke design, a user-defined route on the integration subnet sends that traffic to the hub firewall for inspection:

- **Azure Firewall** in the all-native Azure pattern (Episode 2).
- **A commercial next-generation firewall** in the commercial enterprise pattern (Episode 3).

A NAT gateway is the alternative when the requirement is a stable outbound address rather than inspection. The Networking overview lists the integration subnet's NAT gateway, network security group, and user-defined route under Integration subnet configuration.

### 4.3 Private endpoints to backend PaaS

For backend services such as storage, Key Vault, and databases, private endpoints keep app-to-backend traffic on private addresses. The app reaches them through virtual network integration. Function apps depend on a storage account set by `AzureWebJobsStorage`; if that account is private, the app needs virtual network integration to reach it. The legacy Consumption plan cannot use a network-secured storage account.

### 4.4 Outbound addresses

Outbound IPv4 and IPv6 addresses list the public IPs the app may use when calling out. They can be shared across apps on the same worker family and can change when the pricing tier changes.

## 5. Identity

Networking decides who can connect; identity decides who is allowed in.

- **Settings → Identity** has **System assigned** (Status **Off** by default) and **User assigned** tabs (verified December 26, 2026). A system-assigned identity belongs to one app and is deleted with it; a user-assigned identity is standalone and can be shared.
- Grant only the access the app needs, using Azure role-based access control.
- Secrets in app settings can use Key Vault references, which use the system-assigned identity by default. If the vault is network-restricted, the app needs a network path to it, and except on Flex Consumption, Linux apps connecting through private endpoints must explicitly route all traffic through the virtual network.

## 6. Publishing and transport hardening

Path: **Settings → Configuration → General settings**.

### 6.1 Live 2026 catch: Basic authentication

> [!WARNING]
> **Live 2026 Basic Auth wizard catch.** On a new Free (F1) Web App, **Review + create** showed **"Basic authentication: Disabled"**. After deployment, **General settings** showed both **SCM Basic Auth Publishing Credentials** and **FTP Basic Auth Publishing Credentials** still **On**. Verify the deployed settings, not the summary screen.


**Observed December 26, 2026, on a new Free (F1) Web App:** the **Review + create** screen showed **"Basic authentication: Disabled"**. After deployment, **General settings** showed both **SCM Basic Auth Publishing Credentials: On** and **FTP Basic Auth Publishing Credentials: On**.

Never trust the summary screen alone. After provisioning, open General settings and verify both basic authentication switches are off. Pipelines can sign in with Microsoft Entra ID instead of shared publishing passwords.

For comparison, on the Flex Consumption Function App the same day, **SCM Basic Auth Publishing Credentials** was **Off**. Defaults differ by app type, which is one more reason to check the deployed settings.

### 6.2 FTP state

On the Web App, the field is labeled **FTP state** and defaulted to **FTPS only**. Unless a legacy tool strictly requires it, set it to **Disabled**. Flex Consumption Function Apps do not show an FTP state field.

### 6.3 TLS and HTTPS

Observed on the Flex Consumption Function App, December 26, 2026:

| Setting | Observed value |
|---|---|
| HTTPS Only | On (HTTP is redirected to HTTPS) |
| Minimum Inbound TLS Version | 1.2 |
| SCM Minimum Inbound TLS Version | 1.2 |
| Client certificate mode | Ignore |
| End-to-end TLS encryption | Off |
| Functions admin isolation | On |

Keep HTTPS Only on, and keep the minimum inbound TLS version at 1.2 or higher for both the app and the advanced tools site.

### 6.4 Secure unique default hostname

New apps get an automatic random suffix on the default hostname, for example `<app>-<random>.<region>-01.azurewebsites.net`, so the default hostname is unique to the app. This reduces subdomain-takeover risk from predictable names; it is not an access control.

## 7. Developer impact: deployments after lockdown

- When private endpoints are enabled and public network access is disabled, the deployment endpoint is not publicly reachable. The pipeline runner needs network access and DNS resolution to it, for example a self-hosted runner, or a GitHub-hosted runner with Azure private networking.
- Alternatively, keep the customer site public and close only the back door by setting the advanced tool site's unmatched rule action to Deny.
- Access restrictions that block public access can also block log streaming.
- A missing `scm` record in `privatelink.azurewebsites.net` can break deployments when DNS is managed manually.

## 8. Plan and tier limitations

| App type | Private endpoints | Virtual network integration | Notes |
|---|---|---|---|
| Web App, Free / Shared | Not supported (Free tier observed: Not supported) | Not supported (Free tier observed: Not supported) | Access restrictions are available. |
| Web App, Basic or higher | Documented from Basic upward | Requires Basic or higher | |
| Function App, Consumption (legacy) | No | No | Access restrictions yes. Cannot use network-secured storage. Linux Consumption hosting retires September 30, 2028. |
| Function App, Flex Consumption | Yes | Yes | Recommended for new serverless apps. Hybrid connections not supported. |
| Function App, Elastic Premium / Dedicated | Yes | Yes | |

## 9. Architecture Review Board (ARB) sign-off checklist

> [!TIP]
> **Copy-pasteable ARB sign-off checklist.** Copy the Markdown block below into your pull request or Jira ticket. Keep evidence screenshots free of tenant IDs, subscription IDs, emails, and secrets.


Copy this into your pull request or Jira ticket.

```markdown
### ARB sign-off: Azure Web App / Function App networking basics

App: ____________________  Plan/tier: ____________________  Reviewer: ____________________  Date: __________

**Inbound**
- [ ] Public network access reviewed under Settings → Networking; set to Disabled if the app must be private-only.
- [ ] Main site access restrictions defined; unmatched traffic is denied.
- [ ] Advanced tool site (Kudu back door) checked separately: "Use main site rules" is ticked, or the back door has its own rules with Unmatched rule action set to Deny.
- [ ] If fronted by Azure Front Door: Service Tag AzureFrontDoor.Backend rule plus X-Azure-FDID header filter with this Front Door's ID.
- [ ] Private endpoint created where private inbound access is required, in a subnet separate from virtual network integration.
- [ ] Private DNS zone privatelink.azurewebsites.net linked, with records for both the app and the scm (back door) hostname.
- [ ] If a private endpoint is used for isolation, Public network access is also Disabled (private endpoints alone do not close public access).

**Outbound**
- [ ] Regional virtual network integration configured where the app must reach private backends.
- [ ] Integration subnet checked for "Enable private subnet (no default outbound access)"; egress planned through a NAT gateway or firewall if internet access is needed.
- [ ] Outbound internet traffic (Route All) setting checked on the app itself (dedicated plans); all traffic routed to inspection where required.
- [ ] User-defined route sends inspected outbound traffic to the hub firewall (Azure Firewall or commercial next-generation firewall), if required by the design.
- [ ] Backend PaaS services (storage, Key Vault, databases) reached through private endpoints; Function App host storage (AzureWebJobsStorage) reachable if private.

**Identity**
- [ ] Managed identity enabled (Settings → Identity); least-privilege roles assigned.
- [ ] Secrets stored as Key Vault references where applicable; network path to a private vault confirmed.

**Publishing and transport**
- [ ] After deployment, Settings → Configuration → General settings checked directly: SCM Basic Auth Publishing Credentials Off.
- [ ] FTP Basic Auth Publishing Credentials Off (Web Apps).
- [ ] FTP state set to Disabled unless a legacy tool strictly requires FTPS (Web Apps).
- [ ] HTTPS Only On.
- [ ] Minimum Inbound TLS Version 1.2 or higher, and SCM Minimum Inbound TLS Version 1.2 or higher.
- [ ] Deployment pipeline authenticates with Microsoft Entra ID, not publishing passwords.

**Developer impact**
- [ ] CI/CD runner has network access and DNS resolution to the deployment endpoint if the app is private.
- [ ] Log streaming and other tooling checked against the access restrictions.
- [ ] Plan/tier supports the required private endpoints and virtual network integration.

**Evidence**
- [ ] Screenshots attached with tenant IDs, subscription IDs, emails, and secrets masked.

Decision: [ ] Approved  [ ] Approved with conditions  [ ] Rejected
Conditions: ____________________
```

## 10. Sources

Microsoft Learn, checked December 26, 2026:

- [Set up Azure App Service access restrictions](https://learn.microsoft.com/en-us/azure/app-service/app-service-ip-restrictions)
- [Azure App Service access restrictions](https://learn.microsoft.com/en-us/azure/app-service/overview-access-restrictions)
- [Use private endpoints for Azure App Service](https://learn.microsoft.com/en-us/azure/app-service/overview-private-endpoint)
- [Integrate your app with an Azure virtual network](https://learn.microsoft.com/en-us/azure/app-service/overview-vnet-integration)
- [Manage Azure App Service virtual network integration routing](https://learn.microsoft.com/en-us/azure/app-service/configure-vnet-integration-routing)
- [Inbound and outbound IP addresses in Azure App Service](https://learn.microsoft.com/en-us/azure/app-service/overview-inbound-outbound-ips)
- [Managed identities for App Service](https://learn.microsoft.com/en-us/azure/app-service/overview-managed-identity)
- [Use Key Vault references for App Service and Azure Functions](https://learn.microsoft.com/en-us/azure/app-service/app-service-key-vault-references)
- [Disable basic authentication in Azure App Service deployments](https://learn.microsoft.com/en-us/azure/app-service/configure-basic-auth-disable)
- [Deploy your app to Azure App Service using FTP/S](https://learn.microsoft.com/en-us/azure/app-service/deploy-ftp)
- [TLS overview for Azure App Service](https://learn.microsoft.com/en-us/azure/app-service/overview-tls)
- [Configure common settings](https://learn.microsoft.com/en-us/azure/app-service/configure-common)
- [Azure Functions networking options](https://learn.microsoft.com/en-us/azure/azure-functions/functions-networking-options)
- [Azure Functions scale and hosting](https://learn.microsoft.com/en-us/azure/azure-functions/functions-scale)
- [Azure Functions deployment technologies](https://learn.microsoft.com/en-us/azure/azure-functions/functions-deployment-technologies)
- [Storage considerations for Azure Functions](https://learn.microsoft.com/en-us/azure/azure-functions/storage-considerations)

## Next

- Episode 2: WAF & origin lockdown (upcoming)
- Episode 3: Private backend, VNet integration & hub firewall (upcoming)
