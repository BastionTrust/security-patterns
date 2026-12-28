<p align="center">
  <img src="https://img.shields.io/badge/Pattern-P6-7C3AED?style=for-the-badge" alt="Pattern P6">
  <img src="https://img.shields.io/badge/Azure-All--Native-0078D4?style=for-the-badge&logo=microsoftazure&logoColor=white" alt="Azure all-native">
  <img src="https://img.shields.io/badge/Workload-Teams%20%26%20M365%20Copilot%20Bot-0D9488?style=for-the-badge" alt="Teams and M365 Copilot bot">
  <img src="https://img.shields.io/badge/Origin-Private%20Link-0D9488?style=for-the-badge" alt="Private Link origin">
  <img src="https://img.shields.io/badge/Live%20Lab-Verified%20Dec%2027%2C%202026-10B981?style=for-the-badge" alt="Live lab verified December 27, 2026">
  <img src="https://img.shields.io/badge/IaC-ARM%20%7C%20Bicep%20%7C%20Terraform-F59E0B?style=for-the-badge" alt="ARM, Bicep, Terraform">
</p>

# Pattern P6: Microsoft Teams & M365 Copilot Bot, All-Native Azure

**Playlist:** [AI & Bot Security Patterns](https://www.youtube.com/playlist?list=PLFMobo8Bqh48) | **Video:** [Watch Pattern P6 on YouTube](https://youtu.be/c1jmjCQ07L8) | **LinkedIn:** [Bastion Trust](https://www.linkedin.com/company/bastion-trust/)

A Microsoft Teams, Microsoft 365 Copilot, or Web Chat bot uses two different Azure services. **Azure Bot Service** is Microsoft's managed channel switchboard. It has no custom code. You register the bot there, connect channels such as Microsoft Teams, Microsoft 365 Copilot, and Web Chat, and give it one HTTPS address for the bot, called the messaging endpoint. **Azure App Service** is the web server that runs your bot code. In the live lab, that code is the IT Helpdesk Bot.

In Pattern P6 the messaging endpoint is **Azure Front Door Premium** with a **web application firewall (WAF)**. Front Door reaches the Web App only over **Private Link**, and the Web App has **public network access disabled**. The bot's outbound calls leave through **regional VNet integration** and a spoke route table to a **hub Azure Firewall** that allows only an explicit list of destinations. Those outbound calls include Microsoft signing keys, a Managed Identity reply token from **Microsoft Entra ID**, the Bot Framework reply endpoint, and, in production, the Ticketing / ITSM API.

<p align="center">
  <img src="architecture-diagram-p6-live-lab.png" alt="Pattern P6 actual live-lab architecture: Teams, Microsoft 365 Copilot, and Web Chat to Azure Bot Service channel switchboard, to Azure Front Door Premium WAF, over Private Link to the 100 percent private App Service that runs the bot code, then VNet integration and the hub Azure Firewall to Microsoft Entra ID, the Ticketing / ITSM API, and the Bot Framework reply endpoint" width="100%">
</p>

<p align="center"><em>Actual architecture of the P6 live lab deployed in BastionTrust-Lab (West US 2). The December 27, 2026 redeploy ran the Node 22 LTS IT Helpdesk Bot. Lab name suffixes are omitted. The Ticketing / ITSM API is shown because production bots call it through the hub firewall. The live lab simulates Ticket 4821 locally inside the bot.</em></p>

| Folder | What it contains |
|---|---|
| `arm/` | Sanitized ARM template derived from the live lab export, plus an example parameters file |
| `bicep/` | Bicep (`main.bicep`, `main.bicepparam`) that builds the full topology, including the Azure Bot and Teams channel |
| `terraform/` | Terraform using the `azurerm` provider (`~> 4.0`) |
| `policy/` | Azure Policy custom definitions and the P6 security baseline initiative |
| `cspm/` | CSPM Cloud Configuration Rules for continuous posture-drift detection |
| `it-helpdesk-bot/` | Real Bot Framework SDK IT Helpdesk Bot (Node 22 LTS, user-assigned managed identity) deployed in the December 27, 2026 live lab |

---


## Azure Bot Service and Azure App Service

These two services are easy to mix up because both have "bot" or "app" in the surrounding design.

**Azure Bot Service** is the channel switchboard. It is operated by Microsoft and contains no custom bot code. A user message from Microsoft Teams, Microsoft 365 Copilot, or Web Chat arrives at Azure Bot Service first. Azure Bot Service then sends an HTTPS `POST` to the messaging endpoint, `/api/messages`, with the message as JSON.

**Azure App Service** is where your bot code runs. The code reads the message, does the business work, and builds the reply. Pattern P6 keeps this App Service 100% private. Azure Bot Service does not call the App Service host name directly. It calls Front Door, and Front Door reaches the App Service over Private Link.

Think of a front desk. Azure Bot Service is the receptionist who takes the message and passes it through. Azure App Service is where the engineer looks up ticket 4821.

## JSON Web Token and Microsoft Entra ID

A **JSON Web Token (JWT)** is a digitally signed ID badge. Azure Bot Service attaches one to every request to the bot, in the `Authorization` header. The badge proves who issued it, which bot it is meant for, and that it has not expired or been changed on the way.

The Bot Framework token service, part of Microsoft's identity platform, issues and signs that inbound badge. On the architecture diagram, Microsoft identity is shown in the **Microsoft Entra ID** box. The bot, usually through the Bot Framework SDK, checks the issuer, the audience (the bot's app ID), the signature, the expiry, and that the service URL in the token matches the message. To check the signature, the bot downloads Microsoft's public signing keys. That download is an outbound call, so it leaves through VNet integration and the hub firewall.

The reply uses a second token. The bot has its own Azure identity, a user-assigned managed identity, and no stored password. It asks Microsoft Entra ID for a short-lived access token, then posts the reply with that token to the Bot Framework reply endpoint. For Teams, that endpoint is usually `smba.trafficmanager.net`. Azure Bot Service then delivers the reply back to the user's channel.

## Ticket 4821 request and reply

The live lab conversation is: the employee asks for the status of ticket 4821.

1. The employee sends the message from Microsoft Teams, Microsoft 365 Copilot, or Web Chat. The channel delivers it to Azure Bot Service.
2. Azure Bot Service wraps the message as JSON, attaches the signed JWT, and sends `POST /api/messages` to the Front Door endpoint.
3. The Front Door Premium WAF inspects the request. Allowed requests continue over Private Link to the private App Service.
4. The bot code checks the JWT. It downloads Microsoft's signing keys through VNet integration and the hub firewall.
5. The bot looks up ticket 4821. In production, that lookup goes to the Ticketing / ITSM API through the hub firewall, which allows only the ticketing system's approved domain name.
6. To reply, the bot gets a short-lived Managed Identity access token from Microsoft Entra ID, again through the firewall.
7. The bot posts the reply through the firewall to the Bot Framework reply endpoint (`smba.trafficmanager.net`). Azure Bot Service delivers the reply back to the employee.

**Live lab note.** The sample bot simulates the ticket lookup in its own code, so the architecture can be deployed and tested without a live ticketing system. The in-memory catalog contains tickets 4821, 3107, and 5590. In **Test in Web Chat**, `Check status of ticket 4821` returned `Ticket #4821: VPN certificate renewal for Finance team`, status `In Progress (Tier-2 Network Ops)`. In production, the bot calls the real Ticketing / ITSM API, and that domain name is added to the firewall allowlist.

## Typical enterprise use cases

Pattern P6 is for a bot that employees talk to inside **Microsoft Teams** or **Microsoft 365 Copilot**, while the bot's own code has to reach private company systems. The user side is public by nature: Teams and Copilot are Microsoft cloud services, and they reach your bot through Azure Bot Service. The backend side is private: ticketing systems, HR and finance data, internal APIs, and secrets. Pattern P6 keeps that split clean. The public user plane ends at Azure Bot Service and the Front Door Premium WAF, and the bot code on App Service stays 100% private behind Private Link, with its outbound calls filtered by the hub firewall.

| # | Use case | What the employee does | What the private backend does | Why this architecture matters |
|---|---|---|---|---|
| 1 | **IT Helpdesk & Access Bot in Teams** | Checks a ticket, asks for an account reset, or requests temporary access, right in Teams | Looks up the ticket in the internal ticketing system and calls identity or access-management APIs | Helpdesk bots handle account and access actions, so the endpoint must not be reachable from the open internet, and replies must come only from verified Bot Framework requests |
| 2 | **HR / Finance Policy Assistant (M365 Copilot custom engine agent)** | Asks about private handbooks, benefits, payroll policy, or approval queues inside Teams or Copilot | Queries internal HR/finance databases, document stores, or a private AI model | Answers can contain personal and financial data, so the bot host and its data path stay private, and every request is inspected by the WAF first |
| 3 | **DevOps / SecOps ChatOps Bot** | On-call engineers pull live cluster health or trigger incident runbooks from a Teams channel | Calls private cluster APIs, monitoring systems, and automation runbooks | A ChatOps bot that can trigger runbooks is a high-value target; Private Link removes the public origin, and the path rule limits the exposed surface to `/api/messages` |
| 4 | **Sales / Field Operations Assistant** | Checks live inventory or customer order status without opening another portal | Reads from an internal ERP or order-management system | Customer and order data stays on the private network, while field staff keep working in Teams |

**The live lab example.** The December 27, 2026 redeploy ran use case 1 as a real bot: the **BastionTrust IT Helpdesk Bot**, built with the Microsoft Bot Framework SDK on Node 22 LTS. In **Test in Web Chat**, the message `Check status of ticket 4821` came back with `Ticket #4821: VPN certificate renewal for Finance team`, `Status: In Progress (Tier-2 Network Ops)`, delivered through Azure Bot Service, Front Door Premium with the WAF, and Private Link to the private Web App. The lab ticket catalog is in memory inside the bot (tickets 4821, 3107, and 5590). A production helpdesk bot would look tickets up in the internal ticketing system over the private network. The bot source is in [`it-helpdesk-bot/`](it-helpdesk-bot/).

All four use cases share the same infrastructure. Only the bot logic and the backend it calls change.

---

## Step-by-step app-team configuration walkthrough

This is the order an application team sets Pattern P6 up from scratch, as it was done in the live lab. Deploy the infrastructure first with the ARM, Bicep, or Terraform in this repository (hub and spoke virtual networks, peering, route table, firewall, Front Door Premium, and the App Service plan), then follow these steps for the bot itself.

### Step 1: Create the User-Assigned Managed Identity

1. Create a user-assigned managed identity, `id-bt-p6-bot`.
2. Record its **Client ID**. This becomes the bot's Microsoft App ID. There is **no client secret** and no app password to store or rotate.
3. Later, assign this same identity to the Web App (Web App → **Identity** → **User assigned** → **Add**).

### Step 2: Deploy the Bot Framework SDK app

1. Use the sample in [`it-helpdesk-bot/`](it-helpdesk-bot/): `CloudAdapter` with `ConfigurationBotFrameworkAuthentication`, which reads the identity settings from environment variables and validates the Bot Framework bearer token on every `POST /api/messages`.
2. Host it on a **Linux App Service** running **Node 22 LTS** (`NODE|22-lts`). Node 20 LTS was no longer offered in the Linux runtime list on December 27, 2026. The live redeploy used a P0v3 plan.
3. Set the Web App application settings (Web App → **Environment variables**):

   | App setting | Value |
   |---|---|
   | `MicrosoftAppType` | `UserAssignedMSI` |
   | `MicrosoftAppId` | Client ID of `id-bt-p6-bot` |
   | `MicrosoftAppTenantId` | Tenant ID of the subscription |
   | `WEBSITES_PORT` | `3978` |
   | `PORT` | `3978` |
   | `SCM_DO_BUILD_DURING_DEPLOYMENT` | `true` |

4. Startup command: `node index.js` (`npm start`).
5. Turn on **HTTPS Only**, and disable **basic authentication** for both the SCM/Kudu and FTP publishing endpoints, and set FTP state to Disabled.
6. Deploy the zip (`az webapp deploy --type zip`) **while public network access is still enabled**, or from a runner inside the virtual network. Lock the app down in Step 5.

### Step 3: Create Azure Bot Service and connect the channels

1. Create an **Azure Bot** on the **F0** tier with app type **User-Assigned Managed Identity**, and select `id-bt-p6-bot`.
2. Set **Configuration** → **Messaging endpoint** to `https://<frontdoor-endpoint>/api/messages`. The bot service calls Front Door, never the Web App's own host name.
3. On **Channels**, enable **Microsoft Teams** and **Web Chat**. The lab also had Direct Line connected. All three showed **Healthy**.
4. Leave public network access on the Azure Bot **Enabled**. Teams requires it (see below).

### Step 4: Configure Azure Front Door Premium

1. **Origin group** `og-bot-app`, origin `orig-bot-app`: target the Web App, turn on **Private Link**, sub-resource `sites`, region West US 2.
2. On the Web App, open **Networking** → **Private endpoints** and **Approve** the pending Front Door private endpoint connection.
3. **Route** `route-bot`: `/*`, HTTPS only with HTTPS redirect, **caching disabled**, linked to the default domain. Do not strip or block the `Authorization` header, because it carries the Bot Framework bearer token.
4. **WAF policy** `wafpbtp6`: **Prevention** mode, Microsoft Default Rule Set 2.1 (Block) and Bot Manager 1.1, plus the custom rule `BlockNonBotPaths`, which blocks any path other than `/` and `/api/messages`. Attach it to the endpoint with a security policy. For production, choose the latest Default Rule Set (2.2).

### Step 5: Lock down the App Service and route outbound traffic

1. Set the Web App **Public network access** to **Disabled**. This closes both the main site and the Kudu/SCM site to the public internet; direct requests get `403 Ip Forbidden`.
2. Enable **regional VNet integration** into `snet-app-int` (`10.1.1.0/24`) in the spoke.
3. Turn on **Route All** (`vnetRouteAllEnabled=true`) so outbound internet traffic enters the virtual network.
4. Confirm the route table `rt-bt-p6-egress` on `snet-app-int` sends `0.0.0.0/0` to the hub firewall private IP `10.0.1.4`.

### Step 6: Configure the hub Azure Firewall outbound allowlist

1. In firewall policy `afwp-bt-p6`, rule collection group `rcg-bot-egress` (priority 200), application rule `allow-bot-entra-https` allows **HTTPS 443** from `10.1.1.0/24` to these FQDNs, as read from the live lab on December 27, 2026:
   - `login.microsoftonline.com`
   - `login.botframework.com`
   - `*.botframework.com`
   - `*.trafficmanager.net`
   - `*.microsoftonline.com`
   - `sts.windows.net`
   - `login.live.com`
   - `*.azurewebsites.net`
2. TLS inspection is off for this rule (`terminateTLS: false`; the firewall is Standard). If you use Azure Firewall Premium TLS inspection, bypass inspection for the Microsoft sign-in and Bot Framework endpoints.
3. **DNS proxy** is enabled on the firewall policy, so the app resolves these names through the firewall.
4. Watch the firewall application rule logs during testing and add any destination your bot actually needs.

> [!NOTE]
> The ARM, Bicep, and Terraform defaults now match the December 27, 2026 IT Helpdesk Bot redeploy: `NODE|22-lts` on a P0v3 Linux plan, the user-assigned managed identity assigned to the Web App, DNS proxy enabled on the firewall policy, and the December 27 egress allowlist above. The December 26 network stub used Python 3.11 on a B1 plan and a shorter egress list.

---

## Architecture

```mermaid
flowchart LR
    U["Teams / M365 Copilot / Web Chat"]:::edge
    BOT["Azure Bot Service<br/>Channel Switchboard<br/>No custom code<br/>bot-bt-p6 · F0"]:::bot
    ENTRA["Microsoft Entra ID<br/>Signs inbound JWT<br/>Issues Managed Identity reply token"]:::id
    subgraph AFD["Azure Front Door Premium"]
        W["WAF Prevention<br/>Default Rule Set 2.1 Block<br/>Bot Manager 1.1<br/>BlockNonBotPaths"]:::waf
    end
    PL["Private Link<br/>Approved"]:::priv
    subgraph SPOKE["Spoke VNet vnet-bt-p6-spoke 10.1.0.0/16"]
        APP["100% Private App Service<br/>Your Bot Code<br/>Node 22 LTS IT Helpdesk Bot<br/>publicNetworkAccess: Disabled"]:::app
        INT["VNet integration + Route All<br/>snet-app-int 10.1.1.0/24<br/>rt-bt-p6-egress"]:::net
    end
    subgraph HUB["Hub VNet vnet-bt-p6-hub 10.0.0.0/16"]
        FW["Hub Azure Firewall Standard<br/>10.0.1.4<br/>TCP 443 FQDN allowlist"]:::fw
    end
    TKT["Ticketing / ITSM API<br/>Live lab simulates Ticket 4821 locally"]:::edge
    REPLY["Bot Framework reply endpoint<br/>smba.trafficmanager.net"]:::bot

    U --> BOT
    ENTRA -->|"signs inbound JWT"| BOT
    BOT -->|"POST /api/messages + JWT"| W
    W ==>|"Private Link"| PL
    PL --> APP
    APP --> INT
    INT -->|"UDR 0.0.0.0/0 to 10.0.1.4"| FW
    FW -->|"signing keys and reply token"| ENTRA
    FW -->|"production ticket lookup"| TKT
    FW -->|"reply POST"| REPLY
    REPLY --> BOT
    BOT --> U

    classDef edge fill:#DBEAFE,stroke:#1D4ED8,color:#1E3A8A
    classDef bot fill:#E0F2FE,stroke:#0284C7,color:#0C4A6E
    classDef waf fill:#FEE2E2,stroke:#DC2626,color:#7F1D1D
    classDef app fill:#DCFCE7,stroke:#16A34A,color:#14532D
    classDef net fill:#EDE9FE,stroke:#7C3AED,color:#4C1D95
    classDef fw fill:#FFEDD5,stroke:#EA580C,color:#7C2D12
    classDef priv fill:#D1FAE5,stroke:#047857,color:#064E3B
    classDef id fill:#F3E8FF,stroke:#7E22CE,color:#581C87
```

**How traffic flows**

1. **User to bot service:** a user messages the bot in Microsoft Teams or Microsoft 365 Copilot. The channel delivers the message to Azure Bot Service.
2. **Bot service to Front Door:** Azure Bot Service sends an HTTPS `POST` to the bot's messaging endpoint, which is the Front Door endpoint plus `/api/messages`, and includes a signed bearer token in the `Authorization` header.
3. **WAF inspection:** the Front Door WAF, in Prevention mode, inspects the request with the Default Rule Set, Bot Manager, and the custom rule `BlockNonBotPaths`, which allows only `/` and `/api/messages`.
4. **Private Link to the origin:** Front Door forwards allowed requests to the Web App through its Private Link origin. The private endpoint is managed by Front Door, and its connection on the Web App was approved manually in the lab.
5. **Origin lockdown:** with `publicNetworkAccess: Disabled`, the Web App and its Kudu/SCM site reject direct public requests with `403 Ip Forbidden`.
6. **Application authentication:** the bot validates the Bot Framework bearer token (issuer, audience, signature, and expiry) before running bot logic. In the December 27, 2026 redeploy, the real Bot Framework SDK IT Helpdesk Bot returned `401` to a forged request with no valid token.
7. **Outbound:** regional VNet integration puts the app's outbound traffic into `snet-app-int`. With Route All enabled, the route `0.0.0.0/0` → `10.0.1.4` sends it across VNet peering to the hub Azure Firewall, which allows only the listed FQDNs on TCP 443.

### Live lab resources

| Resource | Lab name | Key settings verified |
|---|---|---|
| Azure Bot Service | `bot-bt-p6` | `F0`, `azurebot`, app type `UserAssignedMSI`, Teams channel enabled, public network access `Enabled`, endpoint = Front Door `/api/messages` |
| User-assigned managed identity | `id-bt-p6-bot` | Microsoft App identity of the bot (no client secret) |
| Front Door profile / endpoint | `afd-bt-p6` / `ep-bt-p6` | `Premium_AzureFrontDoor` |
| WAF policy | `wafpbtp6` | Prevention, enabled, Default Rule Set 2.1 (Block), Bot Manager 1.1, custom rule `BlockNonBotPaths` |
| Security policy | `sp-bt-p6-waf` | WAF attached to `ep-bt-p6`, patterns `/*` |
| Origin group / origin | `og-bot-app` / `orig-bot-app` | Private Link, sub-resource `sites`, West US 2 |
| Route | `route-bot` | `/*`, HTTPS only, HTTPS redirect, caching off, default domain linked |
| App Service plan / Web App | `asp-bt-p6` / `app-bt-p6` | December 26: B1 Linux, Python 3.11 stub. December 27 redeploy: P0v3 Linux, Node 22 LTS, IT Helpdesk Bot. `publicNetworkAccess: Disabled`, Private Link connection `Approved`, HTTPS only, TLS 1.2, FTPS disabled, SCM/FTP basic auth off, Route All on |
| Spoke VNet | `vnet-bt-p6-spoke` (`10.1.0.0/16`) | `snet-app-int` `10.1.1.0/24` (delegated to `Microsoft.Web/serverFarms`, private subnet); `snet-pe` `10.1.2.0/24` created but unused |
| Route table | `rt-bt-p6-egress` | `default-to-afw`: `0.0.0.0/0` → virtual appliance `10.0.1.4` |
| Hub VNet | `vnet-bt-p6-hub` (`10.0.0.0/16`) | `AzureFirewallSubnet` `10.0.1.0/26`; peering connected both ways |
| Azure Firewall | `afw-bt-p6` | Standard, private IP `10.0.1.4`, public IP `pip-afw-bt-p6`, policy `afwp-bt-p6` |
| Firewall policy rule | `allow-bot-egress` / `allow-bot-entra-https` | Allow, source `10.1.1.0/24`, HTTPS 443, December 26 FQDNs `login.microsoftonline.com`, `sts.windows.net`, `*.botframework.com`, `smba.trafficmanager.net`. December 27 redeploy FQDNs `login.microsoftonline.com`, `login.botframework.com`, `*.botframework.com`, `*.trafficmanager.net`, `*.microsoftonline.com`, `sts.windows.net`, `login.live.com`, `*.azurewebsites.net`; DNS proxy enabled |

---

## Live lab verification results

### December 27, 2026: real IT Helpdesk Bot redeploy

The lab was redeployed in **BastionTrust-Lab**, resource group `rg-bt-p6-lab`, West US 2, with the real Bot Framework SDK IT Helpdesk Bot (Node 22 LTS, user-assigned managed identity, JWT validation on). Host names below use the generic lab pattern.

| # | Check | Request | Observed | Result |
|---|---|---|---|---|
| 1 | Direct origin blocked | `GET https://app-bt-p6-<suffix>.azurewebsites.net/api/messages` | `403` | PASS |
| 2 | Kudu/SCM blocked | `GET https://app-bt-p6-<suffix>.scm.azurewebsites.net` | `403` | PASS |
| 3 | Custom rule `BlockNonBotPaths` | Request to a path other than `/api/messages` through Front Door | `403` | PASS |
| 4 | WAF Prevention mode, SQL injection / XSS attack | Attack query through `https://ep-bt-p6-<suffix>.azurefd.net/` | `403`, blocked by the WAF | PASS |
| 5 | Forged, unauthenticated bot request | `POST https://ep-bt-p6-<suffix>.azurefd.net/api/messages` with no valid Bot Framework bearer token | `401` from the Bot Framework SDK token validation | PASS |
| 6 | Live bot conversation | **Test in Web Chat**: `Check status of ticket 4821` | Bot replied `Ticket #4821: VPN certificate renewal for Finance team`, status `In Progress (Tier-2 Network Ops)`, through Front Door Premium, Private Link, and the hub firewall path | PASS |

A Direct Line message also returned the same ticket `#4821` reply through Front Door Premium and Private Link.

### December 26, 2026: network path verification (earlier stub app)

The first deployment used a minimal stub that returned `200` without validating the token. It verified the network path.

| # | Check | Request | Observed | Result |
|---|---|---|---|---|
| 1 | Direct origin blocked | `GET https://app-bt-p6-<suffix>.azurewebsites.net/api/messages` | `HTTP/1.1 403 Ip Forbidden` | PASS |
| 2 | Kudu/SCM blocked | `GET https://app-bt-p6-<suffix>.scm.azurewebsites.net` | `HTTP/1.1 403 Ip Forbidden` | PASS |
| 3a | Through Front Door + Private Link | `GET https://ep-bt-p6-<suffix>.azurefd.net/` | `HTTP/2 200` from the Web App | PASS |
| 3b | Bot callback path with an `Authorization` header | `POST https://ep-bt-p6-<suffix>.azurefd.net/api/messages` | `HTTP/2 200` from the Web App | PASS |
| 4a | WAF Prevention mode, SQL injection probe | `GET https://ep-bt-p6-<suffix>.azurefd.net/?test=' OR 1=1--` | `HTTP/2 403`, "The request is blocked." | PASS |
| 4b | Custom rule `BlockNonBotPaths` | `GET https://ep-bt-p6-<suffix>.azurefd.net/not-a-bot-path` | `HTTP/2 403`, "The request is blocked." | PASS |
| 5 | Control plane | Portal / CLI configuration checks | All settings in the resource table above confirmed | PASS |

The `ARRAffinity` cookie returned through Front Door carried the domain of the Web App, confirming the response came from the private Web App over Private Link while public network access was disabled.

> [!NOTE]
> The lab confirmed the route table and firewall wiring. It did not capture an outbound egress test from inside the app, so this README does not claim a measured egress result. The December 26 app was a stub; the December 27 redeploy replaced it with the real Bot Framework SDK bot, which rejects requests without a valid bearer token with `401`.

### Deployment notes from the live lab

- Front Door initially returned its own `404`. Re-saving the route with **link to default domain** enabled brought the route live.
- The WAF security policy started enforcing a few minutes after it was created. Allow time for edge propagation before testing blocks.
- The Teams channel could not be enabled with the Azure CLI channel command in the lab (`InvalidChannelData`). An ARM deployment of `Microsoft.BotService/botServices/channels` with `isEnabled: true` succeeded.
- `snet-pe` exists but is unused. The Front Door Private Link private endpoint is managed by Front Door outside the resource group.

---

## Why "no WAF" falls short in an Architecture Review Board review

A bot can work without a WAF: lock the Web App to the `AzureBotService` service tag and rely on Bot Framework token validation. An Architecture Review Board will still flag two gaps:

1. **Shared service tag and no Layer 7 inspection.** `AzureBotService` is a shared Microsoft address pool used by bots in many tenants. Without a WAF, a pre-authentication flaw in the web server or runtime, an abusive flood, or a malicious payload relayed from a compromised Teams user reaches the App Service directly, with no managed-rule inspection, rate limiting, or central WAF logs.
2. **The Web App cannot be fully private.** Azure Bot Service for Teams cannot call a Private Endpoint directly, so without Front Door Premium or an Application Gateway in front, the Web App's public endpoint must stay open to the `AzureBotService` service tag.

Pattern P6 closes both gaps: the WAF inspects every request at the Front Door edge, and the Web App has public network access disabled.

## Why Azure Bot Service stays public for Teams

Azure Bot Service itself keeps **public network access enabled** in this pattern. Microsoft Learn documents that disabling public network access on Azure AI Bot Service "will unconfigure the Teams channels", and that no other channels except Direct Line can then be configured. Private endpoint network isolation for the Bot Service is built around the Direct Line App Service extension. See [Configure network isolation - Bot Service](https://learn.microsoft.com/en-us/azure/bot-service/dl-network-isolation-how-to?view=azure-bot-service-4.0) and [Network isolation in Azure AI Bot Service](https://learn.microsoft.com/en-us/azure/bot-service/dl-network-isolation-concept?view=azure-bot-service-4.0).

So the public component is the Bot Service, which is operated by Microsoft, while the customer's bot code on App Service stays private behind Front Door.

## Production Readiness

### Cost drivers (list prices checked December 27, 2026)

Prices are US dollar pay-as-you-go list prices from the Azure Retail Prices API for West US 2 where the meter is regional. Confirm current prices in the Azure pricing calculator before budgeting.

| Component | Lab SKU | Main cost driver | List price |
|---|---|---|---|
| Azure Front Door Premium | `Premium_AzureFrontDoor` | Base fee per profile, plus requests and data transfer | $330 per month base fee; $0.015 per 10,000 requests (Zone 1, first tier). Managed WAF rules and Private Link origins have no extra fee. |
| Azure Firewall Standard | Standard | Deployment hours, plus data processed | $1.25 per deployment hour (about $913 per month at 730 hours); $0.016 per GB processed |
| App Service plan | P0v3 Linux (December 27 redeploy) | Plan hours | $0.0775 per hour (about $57 per month at 730 hours). The December 26 network stub used B1 Linux at $0.017 per hour (about $12 per month). |
| Azure Bot Service | `F0` | Standard channel messages (Microsoft Teams is a standard channel) | $0 for standard channel messages on `F0` |
| Log Analytics (recommended) | Pay-as-you-go | GB ingested | $2.30 per GB (Analytics Logs) |

The hub firewall is normally shared by many spokes, so its cost is usually allocated across workloads rather than to one bot.

### High availability and redundancy

| Component | Availability | Notes |
|---|---|---|
| Azure Front Door | Global anycast edge | Front Door routes around unhealthy edge locations and origins. See the Microsoft SLA for Azure Front Door for the current availability commitment. |
| Azure Bot Service | Microsoft-managed, global resource | Keep the messaging endpoint on the Front Door host name. |
| App Service | Single P0v3 instance in the December 27 redeploy | The lab did not enable zone redundancy. For production, use a zone-redundant Premium v3 plan in a region that supports Availability Zones, and consider a second region behind the same Front Door profile. |
| Azure Firewall | Single instance in the lab | Use a zone-redundant firewall deployment, which Microsoft documents as achieving the highest uptime SLA, and share it across spokes. |
| Multi-region failover | Not deployed in the lab | Front Door can fail over between regional origins. Front Door Private Link requires a region with Availability Zones. |

### Preventive vs detective controls

| Layer | Preventive | Detective |
|---|---|---|
| Edge | Front Door WAF in Prevention mode, managed rules, `BlockNonBotPaths`, HTTPS only | Front Door access logs and WAF logs |
| Origin | Public network access disabled, Private Link origin approved, SCM/FTP basic auth disabled, FTPS disabled, TLS 1.2 | App Service HTTP logs and audit logs |
| Application | Bot Framework bearer token validation (issuer, audience, signature, expiry) | Application logs of rejected tokens |
| Outbound | Route All, UDR to the hub firewall, FQDN allowlist | Azure Firewall application rule logs |
| Governance | Azure Policy initiative in `policy/` (Audit first, then Deny) | Policy compliance, Microsoft Defender for Cloud |

### CSPM and Cloud Configuration Rules

Cloud Security Posture Management (CSPM) continuously detects drift after deployment and complements Azure Policy preventive guardrails. `cspm/p6-cspm-cloud-config-rules.json` lists 21 Cloud Configuration Rules (CCRs) for Pattern P6, with the resource type, property, expected value, and severity for each, plus mapping notes for Microsoft Defender for Cloud, Wiz, Prisma Cloud, and Orca Security. Examples: Web App public network access disabled, WAF in Prevention mode, bot messaging endpoint pointing at Front Door, route table sending `0.0.0.0/0` to the firewall, and diagnostic settings configured.

### TLS inspection caveat

The lab used Azure Firewall **Standard**, which does not inspect TLS. If the hub uses Azure Firewall **Premium** with TLS inspection, exclude the Microsoft Entra ID and Bot Framework token endpoints (`login.microsoftonline.com`, `sts.windows.net`, and the Bot Framework endpoints) from inspection. These endpoints are used for token acquisition and validation, and intercepting them can break authentication. Validate any TLS inspection policy against the bot before production.

---

## Quickstart

Pick globally unique names for the Web App, Front Door endpoint, and bot. Azure Firewall and Front Door Premium are billed while deployed, so delete the resource group when you are done testing.

### ARM

```bash
az group create -n rg-bt-p6-demo -l westus2
az deployment group create \
  -g rg-bt-p6-demo \
  --template-file arm/template.json \
  --parameters arm/parameters.example.json
```

### Bicep

```bash
az group create -n rg-bt-p6-demo -l westus2
az deployment group create \
  -g rg-bt-p6-demo \
  --template-file bicep/main.bicep \
  --parameters bicep/main.bicepparam
```

### Terraform

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars   # edit the globally unique names
terraform init
terraform plan
terraform apply
```

### After deployment (required)

1. Deploy your bot code through the deployment path you chose. With public network access disabled, use VNet-connected runners.
2. Open the Web App → **Networking** → **Private endpoints** and **approve** the pending Front Door connection.
3. Confirm **Public network access** is **Disabled** on the Web App.
4. Request the Front Door endpoint host name. Expect `200` on `/` and on `POST /api/messages`.
5. Request the app's default host name and `<app>.scm.azurewebsites.net`. Expect `403 Ip Forbidden`.
6. Send a WAF test request with a SQL injection query string, and a request to a path other than `/` or `/api/messages`. Expect `403`.
7. Confirm the Azure Bot messaging endpoint is `https://<front-door-endpoint>/api/messages`, then test from Microsoft Teams.

---

## Pattern P6 ARB sign-off checklist

| # | Control | Evidence to attach | Done |
|---|---|---|---|
| 1 | Azure Bot messaging endpoint is the Front Door endpoint `/api/messages` | Bot configuration | [ ] |
| 2 | Bot uses a user-assigned managed identity (no client secret) | Bot configuration | [ ] |
| 3 | Teams channel enabled; Bot Service public access left enabled for Teams | Channels blade | [ ] |
| 4 | Front Door profile SKU is **Premium** | Profile overview | [ ] |
| 5 | WAF policy **Prevention**, Default Rule Set and Bot Manager enabled, `BlockNonBotPaths` enabled | WAF policy settings | [ ] |
| 6 | WAF bound to the endpoint through a security policy | Security policies | [ ] |
| 7 | Origin uses **Private Link**, connection **Approved** | Origin settings and private endpoint connections | [ ] |
| 8 | Route caching off, HTTPS only | Route settings | [ ] |
| 9 | Web App **Public network access: Disabled** | Networking page | [ ] |
| 10 | Direct app and Kudu/SCM host names return `403` | Test output | [ ] |
| 11 | HTTPS only, TLS 1.2, FTPS disabled, SCM/FTP basic auth disabled | Configuration | [ ] |
| 12 | Bot code validates the Bot Framework bearer token | Code review | [ ] |
| 13 | VNet integration on a dedicated delegated subnet, Route All enabled | VNet integration page | [ ] |
| 14 | Route table `0.0.0.0/0` → hub firewall private IP on `snet-app-int` | Route table | [ ] |
| 15 | Firewall allowlist limited to required FQDNs on TCP 443 | Firewall policy | [ ] |
| 16 | TLS inspection bypass for Entra ID and Bot Framework endpoints if Premium TLS inspection is used | Firewall policy | [ ] |
| 17 | Diagnostic settings to Log Analytics for Front Door, WAF, Web App, and firewall | Diagnostic settings | [ ] |
| 18 | P6 policy initiative assigned and CSPM rules enabled | Policy compliance and CSPM | [ ] |

---

## Validation performed on this package

- All JSON files parse with `python3 -m json.tool`.
- The ARM template passed `az deployment group validate`.
- `bicep build` compiles `main.bicep` and `main.bicepparam` (one linter warning remains because the commercial-cloud egress FQDN `login.microsoftonline.com` is intentionally explicit).
- `terraform validate` passes with `azurerm` 4.x.
- Subscription IDs, tenant IDs, the bot Microsoft App ID, resource GUIDs, channel site IDs, the lab public IP, and lab-specific name suffixes were removed from the ARM export. The bot tenant is set from `subscription().tenantId`, and the bot app ID is read from the user-assigned managed identity.

The sanitized ARM template is derived from the live export. Runtime-only child resources (deployment records, private endpoint connection records, host name bindings, and the VNet integration connection record) and the default Web Chat and Direct Line channel records were removed so the template can be redeployed. The templates were validated locally; they were not redeployed as a single template in the lab.
