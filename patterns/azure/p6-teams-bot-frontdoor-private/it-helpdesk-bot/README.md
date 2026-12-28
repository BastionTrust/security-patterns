# Pattern P6 IT Helpdesk Bot (app-team sample)

- LinkedIn: [Bastion Trust](https://www.linkedin.com/company/bastion-trust/)

This is the real Bot Framework SDK bot deployed in the live Pattern P6 lab (rg-bt-p6-lab, West US 2). It replaces the earlier network stand-in that only returned HTTP 200 on POST /api/messages.

## What the app team configures

The bot uses CloudAdapter and ConfigurationBotFrameworkAuthentication. There is no client secret.

Set these Web App application settings. Do not hard-code the identity client ID or tenant ID in source.

| App setting | Value |
| --- | --- |
| MicrosoftAppType | UserAssignedMSI |
| MicrosoftAppId | Client ID of the user-assigned managed identity id-bt-p6-bot |
| MicrosoftAppTenantId | Tenant ID of the subscription |
| WEBSITES_PORT | 3978 |
| PORT | 3978 |
| SCM_DO_BUILD_DURING_DEPLOYMENT | true |

Assign the same user-assigned managed identity to the Web App. Azure Bot Service bot-bt-p6 uses that identity (msaAppType = UserAssignedMSI) and its messaging endpoint is the Front Door hostname plus /api/messages.

Startup command: node index.js (npm start).

## Runtime note

The lab request named Node 20 LTS. On December 27, 2026 the Linux App Service runtime list no longer offered NODE:20-lts. The live app runs NODE|22-lts on plan asp-bt-p6 (P0v3).

## Behavior

- GET /health and GET / return HTTP 200 inside the app. The Front Door custom WAF rule BlockNonBotPaths blocks paths other than /api/messages from the internet.
- POST /api/messages requires a valid Microsoft Bot Framework bearer token. A request with no valid token returns HTTP 401.
- "Check status of ticket 4821" returns ticket #4821, VPN certificate renewal for Finance team, status In Progress (Tier-2 Network Ops).
- "help", "hi", and "hello" return: Hi! I'm the BastionTrust IT Helpdesk Bot. Try asking: Check status of ticket 4821
- Other ticket numbers return a generic lookup response. The lab catalog is in-memory (4821, 3107, 5590). It is not a Key Vault or ticketing-system lookup.

## Deploy the zip

Deploy while the Web App public network access is still enabled, then approve the Front Door Private Link connection and set publicNetworkAccess to Disabled.

Package package.json, package-lock.json, index.js, and node_modules, then deploy with az webapp deploy --type zip.
