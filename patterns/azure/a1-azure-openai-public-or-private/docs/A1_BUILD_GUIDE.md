# A1 Private AI App — Build Guide

How the lab was built, **each setting, the options, the choice, and why**. Pair with `rebuild.sh` (one-command rebuild) and `iac/` (ARM, Bicep + Terraform). Secrets are never shown; IDs are masked. Region: **West US 3** (see §0).

## 0. Region choice
- **Need:** gpt-4.1-mini **GlobalStandard** + **B1** App Service + **Azure Firewall Basic** in one region.
- **East US 2:** has the model, but the subscription has **0 B1 App Service quota** ("Operation cannot be completed without additional quota"). Same in East US.
- **West US 2:** has B1 quota but **no gpt-4.1-mini**.
- **Choice: West US 3** — has all three. *Gotcha:* the resource group itself was created in East US 2 first, so network resources (private endpoint, route table, firewall) **must pass `-l westus3`** or they inherit the RG region and fail cross-region.

## 1. Model resource — Azure OpenAI
- `az cognitiveservices account create --kind OpenAI --sku S0 --custom-domain <name>`. **Custom subdomain is required for Entra auth.**
- **Why kind=OpenAI** (not AIServices/Foundry): simplest, stable keyless + private-endpoint path; endpoint `<name>.openai.azure.com`. A Foundry-kind resource would exercise all three privatelink suffixes; I linked all three zones anyway.
- **Gotcha:** the account sometimes reports control-plane `Succeeded` while the data-plane endpoint is still empty/`Accepted` and model deploys fail with `AccountIsNotSucceeded`. **Fix:** poll for a non-empty `properties.endpoint` and retry the deployment in a loop (rebuild.sh does this). One account had to be deleted+recreated.
- **Model:** gpt-4.1-mini, version 2025-04-14, **GlobalStandard** (cheapest, pay-per-token), **capacity 50** — capacity is free on pay-per-token and **prevents 429s** during testing (capacity 1 threw 429 on the second call).
- **Portal blade to screenshot:** *Azure OpenAI → Keys and Endpoint* (keys greyed/disabled), *Model deployments* (gpt-41-mini), *Networking* (Disabled).

## 2. Web app + receiver — App Service
- **Plan:** B1 Linux (minimum tier that supports VNet integration; Free/Shared don't).
- **App** `app-bt-a1-*` (Python 3.12, Flask + gunicorn): `/ask` calls the model; `AUTH_MODE` env switches **key** (before) vs **entra** (after). Startup: `gunicorn --bind=0.0.0.0:8000 --timeout 120 app:app`.
- **Receiver** `rcv-bt-a1-*`: a **second app on the same plan** (no extra plan cost), **outside the VNet** (no integration), logs whatever it receives — the attacker's collector.
- **Lab-only artifacts (remove in production):** `lab_stealer.py` (harmless "poisoned package" — masks every value to the last 4 chars) and an `/internal/exec` endpoint guarded by `LAB_EXEC_TOKEN` (represents a compromised app for the insider pen test). The IaC does **not** include these.
- **Portal blades:** *App Service → Identity* (system-assigned On), *Configuration* (no key setting; AUTH_MODE=entra), *Networking → VNet integration*, *Deployment Center*.

## 3. Identity — managed identity + RBAC
- System-assigned MI on the app; role **Cognitive Services OpenAI User** (ID `5e0bd9bd-7b93-4f28-af87-19fc36ad61bd`) on the AOAI resource — the **narrow inference role** (not the broader Foundry User).
- App code: request an Entra token from the App Service local token service (`IDENTITY_ENDPOINT` + `X-IDENTITY-HEADER`) for scope `https://ai.azure.com/.default`, send as `Authorization: Bearer`. **Both** `ai.azure.com` and legacy `cognitiveservices.azure.com` scopes work (verified).
- **Gotcha:** role assignments take up to ~5 min; MI token cache is ~24 h and **cannot be force-refreshed** (relevant to the firewall finding, §6).
- **Portal blade:** *AOAI → Access control (IAM) → Role assignments*.

## 4. Keys off + public off
- `disableLocalAuth=true` (via ARM PATCH). **Not instant** — propagation took up to ~18 min here; verify with a 401 from inside the VNet. **Bonus:** once on, `listKeys` itself fails.
- `publicNetworkAccess=Disabled`. External authorized caller then gets **403 "Public access is disabled."**
- **Portal blade:** *AOAI → Networking* (Disabled), *Resource JSON* (disableLocalAuth true).

## 5. Private endpoint + DNS
- PE `pe-aoai`, sub-resource **`account`**, in `snet-private-endpoints` (private IP 10.1.2.4). **Pass `-l westus3`.**
- DNS zone group links all three `privatelink.{openai,cognitiveservices,services.ai}.azure.com` zones; zones linked to **the spoke VNet AND the hub VNet**. The hub link is essential once the firewall is a DNS proxy: the firewall resolves from the **hub** context, so without the hub link a privatelink FQDN would not return the private IP. Inside the app, the model hostname resolves to **10.1.2.4**.
- **Portal blades:** *Private endpoint → DNS configuration*, *Private DNS zone → Record sets* (A record to 10.1.2.4).

## 6. Egress — VNet integration + Azure Firewall **Standard** + DNS proxy + DNS security policy
- VNet integration to `snet-app-integration` (delegated to `Microsoft.Web/serverFarms`); `outboundVnetRouting.allTraffic=true` (**CLI only**, not portal) — routes all egress **including MI token traffic** into the VNet.
- **Azure Firewall Standard** in the hub. **Why Standard, not an upgrade of Basic:** Microsoft Learn (*/azure/firewall/change-sku*) — *"Upgrading from Basic to Standard isn't supported"* — Basic can't change SKU in place, so deploy **as Standard** from the start. Standard needs **only a data IP config** (`--conf-name/--public-ip`); **no management IP** (Basic required one). Deployed **last** (~7–22 min to provision).
- Route table `0.0.0.0/0 → 10.0.1.4` on the integration subnet. The PE stays in-VNet via the more-specific route.
- **DNS proxy ON** (`az network firewall policy update --enable-dns-proxy true`). Point the **spoke VNet DNS** at the firewall private IP (`az network vnet update --dns-servers 10.0.1.4`) and set **`WEBSITE_DNS_SERVER=10.0.1.4`** on the app. Now every app DNS query is forwarded through the firewall and logged in **AZFWDnsQuery**, and FQDN filtering in network rules works.
- Firewall policy (Standard) **application rule allow-entra** (HTTPS to the Entra sign-in FQDNs from `10.1.1.0/24`) **+ network rule allow-entra-net** (TCP 443 to the same FQDNs). Everything else **default-deny**.
- **DNS-gap fix — Azure DNS security policy (DNS resolver policy):** the firewall DNS proxy only *logs*, it does **not block** resolution (verified */azure/firewall/dns-settings*). To actually **block** DNS-tunnel exfil, add an **Azure DNS security policy** (*/azure/dns/dns-security-policy*):
  - `az dns-resolver domain-list create` (blocklist domains) → `az dns-resolver policy create` → `az dns-resolver policy dns-security-rule create --action '{action-type:Block}' --domain-lists …` → `az dns-resolver policy vnet-link create --virtual-network {id:<HUB vnet>}`. **Link it to the HUB VNet** (the firewall resolves there). Enable its **DnsResponse** diagnostic log to Log Analytics.
  - Proven: listed domains no longer resolve; non-listed still do; the app still reaches the model. **Blocklist** stops known-bad (add `AzureDnsThreatIntel` managed list); an **allowlist** (block `.`) would stop arbitrary domains but is heavier and can break Azure deps. Region **West US 3 is supported**; cost ≈ $0.60/1M queries + $0.50/mo per 1,000 domains.
- **FQDN filtering vs allowed-FQDN exfil (F11):** Standard limits egress to the allow-listed FQDNs (non-allowed **denied**), but has **no TLS inspection**, so a POST body to an allow-listed sink is not inspected — narrowed, not closed. Full closure → **Firewall Premium** (TLS inspection/IDPS) or egress DLP.
- **MI-token/firewall note (unchanged):** keyless sign-in did not break under default-deny because the MI token is **cached** (~24 h, not force-refreshable); the Entra allow rule is required for steady state. With allTraffic the app shows `managedIdentityTraffic: true`.
- **Portal blades:** *Firewall → Rules (policy)*, *Firewall → DNS settings (proxy enabled)*, *Route table → Routes + Subnet association*, *App Service → Networking → VNet integration (route-all)*, *DNS security policy → DNS traffic rules + Virtual network links*.

## 7. Observability + governance
- Diagnostics → Log Analytics: AOAI (Audit, RequestResponse, AllMetrics); Firewall (**resource-specific** AZFWApplicationRule/AZFWNetworkRule/AZFWDnsQuery).
- **KQL for blocked exfil:** `AZFWApplicationRule | where TimeGenerated > ago(1h) and Action=="Deny" | project TimeGenerated, SourceIp, Fqdn, Action | order by TimeGenerated desc`.
- **Azure Policy (Audit, at RG):** key access disabled (`71ef260a-8f18-47b7-abcb-62d0673d94dc`), restrict network access (`037eea7a-bd0a-46c5-9a66-03aea78705d3`), use Private Link (`d6759c02-b87f-42b7-892e-71b3f471d782`). Audit first; switch to Deny once clean.
- **Defender for AI Services:** **not enabled** — it's a subscription-scope plan (needs Owner) with billing impact on a shared subscription. Recommendation only; the 30-day trial is free, so it can be tried on a dedicated subscription.
- **Portal blades:** *Log Analytics → Logs (run the KQL)*, *Policy → Compliance*, *Defender for Cloud → Recommendations (AI)*.

## 8. Portal blades to capture (for the video, done later in a browser)
1. AOAI: Keys & Endpoint (disabled), Model deployments, Networking (Disabled), IAM role assignment.
2. App Service: Identity (On), Configuration (AUTH_MODE=entra, no key), Networking → VNet integration (route-all), Deployment Center.
3. Private endpoint → DNS configuration; Private DNS zone A record (10.1.2.4).
4. Firewall (**Standard**): Overview (SKU=Standard, private IP 10.0.1.4), Policy rules (allow-entra app + network), **DNS settings (DNS Proxy = Enabled)**; Route table routes + subnet association.
4b. **DNS security policy** `dnspol-bt-a1`: DNS traffic rules (Block rule `block-exfil`), Domain lists (`dl-exfil-block`), Virtual network links (→ vnet-hub).
5. Log Analytics: AZFWApplicationRule **Deny** (receiver/graph), **AZFWDnsQuery** (example.com logged by the proxy), **DnsResponse** (DNS policy block), AOAI RequestResponse sample.
6. Policy compliance blade; Defender recommendations (AI) blade.
7. For the public-variant segment: AOAI Networking with "Selected networks" + IP allowlist (Phase D).

---

## 9. Microsoft Foundry resource (A1 default from 2026-12-31)

A1 follows Microsoft's latest direction: build on a **Microsoft Foundry resource**, and cover the classic Azure OpenAI resource briefly.

| Field | Options | Selected | Why |
|---|---|---|---|
| Kind | `OpenAI` (classic), `AIServices` (Foundry) | **AIServices** | Foundry is the superset Microsoft recommends; same locks apply |
| Project management | on/off | **`--allow-project-management true`** (+ `--assign-identity`) | Needed to create Foundry projects |
| Custom domain | — | resource name | Required for Entra ID auth and private endpoints |
| Project | — | **`proj-a1`** | Shows the Foundry project in ai.azure.com |
| Model | — | gpt-4.1-mini, GlobalStandard, capacity 10 | Small capacity is enough; pay per token |
| Local auth | keys on/off | **disableLocalAuth=true** | No key to steal |
| Public network access | Enabled / Selected / Disabled | **Disabled** | Private endpoint is the only way in |
| Exceptions: trusted services | checked by default | **unchecked → `networkAcls.bypass=None`** | Removes the default trusted-services exception (finding F14) |
| Private endpoint sub-resource | `account` | **account** | Learn private DNS zone values |
| DNS zones | — | privatelink.openai / .cognitiveservices / .services.ai .azure.com | Foundry exposes all three hostnames |
| Role for app identity | Cognitive Services OpenAI User / Foundry User (ex Azure AI User) | **Cognitive Services OpenAI User** | Least privilege; Foundry User adds all Foundry data actions and `listKeys` |

CLI (Learn quickstart):
```bash
az cognitiveservices account create -g rg-bt-a1-private-ai -n bt-a1-foundry-<sfx> -l westus3 \
  --kind AIServices --sku S0 --custom-domain bt-a1-foundry-<sfx> --assign-identity --allow-project-management true --yes
az cognitiveservices account project create -g rg-bt-a1-private-ai -n bt-a1-foundry-<sfx> --project-name proj-a1 -l westus3
az cognitiveservices account deployment create -g rg-bt-a1-private-ai -n bt-a1-foundry-<sfx> --deployment-name gpt-41-mini \
  --model-name gpt-4.1-mini --model-version 2025-04-14 --model-format OpenAI --sku-name GlobalStandard --sku-capacity 10
```
Locks: PATCH `disableLocalAuth=true`, `publicNetworkAccess=Disabled`, `networkAcls={bypass:"None", defaultAction:"Deny"}` (api-version 2025-06-01).

Rebuild: `bash rebuild.sh` builds **Foundry** by default; `MODEL_KIND=classic bash rebuild.sh` (or `--classic`) builds the classic resource. `LAB_TOOLS=0 bash rebuild.sh` leaves out the lab-only insider tooling.

**Lab-only attack tooling (never production, never GitHub):** `/internal/exec`, `/internal/miprobe`, `LAB_EXEC_TOKEN`, `COLLECTOR_URL`, `lab_stealer.py`, and the receiver app. Production fronts the app with a WAF (Azure Front Door or Application Gateway WAF) and App Service access restrictions.

## 10. Portal capture list (filming order)
Already captured (portal/raw): 01 classic Keys and Endpoint, 02 classic Networking (trusted-services box checked, before fix), 02b classic PE connections, 03 classic deployments, 04 classic IAM, 05 app identity, 06 app env vars, 07 app VNet integration, 08 PE DNS, 09 DNS zone links, 09b DNS zone record.

Still needed, in filming order:
1. **Foundry resource (Azure portal) → Overview** (kind AI Foundry / AIServices, project listed).
2. **Foundry resource → Keys and Endpoint** (keys disabled; endpoints openai / services.ai / cognitiveservices).
3. **Foundry resource → Networking → Firewalls and virtual networks** (Disabled; **Exceptions** box unchecked after bypass=None). Also **Private endpoint connections** (pe-foundry Approved).
4. **Foundry resource → Access control (IAM) → Role assignments** (app managed identity = Cognitive Services OpenAI User).
5. **Private endpoint `pe-foundry` → DNS configuration** (three private IPs 10.1.2.5/.6/.7 across the three zones).
6. **Classic resource → Networking** again, showing the Exceptions box now **unchecked** (after fix), for the before/after.
7. **Foundry portal ai.azure.com → project `proj-a1` overview** (project endpoint).
8. **Foundry portal → Models / Deployments** (gpt-41-mini, gpt-4.1-mini, GlobalStandard).
9. **Firewall `fw-bt-a1` → Overview** (SKU Standard, private IP 10.0.1.4).
10. **Firewall policy `fwpol-bt-a1` → DNS** (DNS proxy Enabled).
11. **Firewall policy → Rule collections** (allow-entra application rule, allow-entra-net network rule).
12. **Route table `rt-app-egress` → Routes** (0.0.0.0/0 → 10.0.1.4) and **Subnets** (snet-app-integration).
13. **DNS security policy `dnspol-bt-a1` → DNS traffic rules** (block-exfil, Block), **Domain lists** (dl-exfil-block), **Virtual network links** (vnet-hub).
14. **Log Analytics `law-bt-a1-<sfx>` → Logs**: the KQL queries in LAW_EVIDENCE.md (AZFWApplicationRule Deny, AZFWDnsQuery, DnsResponse, AI RequestResponse for classic and Foundry).
15. **Policy → Compliance** (resource group rg-bt-a1-private-ai; three assignments).
16. Optional: **App Service → Networking** (public access Enabled, access restrictions Allow all) for the lab-only tooling note; **Defender for Cloud → Recommendations**.


## Lab notes (moved out of the video narration, Jan 1, 2027)
These two build issues are useful for anyone rebuilding the lab, but they say nothing about the pattern itself, so the A1 video only shows them as a short on-screen caption during the build scene.

- **Region and quota.** East US 2 was the first choice because gpt-4.1-mini GlobalStandard is available there, but the lab subscription had zero B1 App Service quota in East US and East US 2 ("Operation cannot be completed without additional quota"). West US 2 had B1 quota but no gpt-4.1-mini. West US 3 had gpt-4.1-mini GlobalStandard, B1 quota and Azure Firewall, so the whole lab was built there. If you hit the same quota error, pick a region that has all three, or request quota. Because the resource group was first created in East US 2, network resources (private endpoint, route table, firewall) must pass `-l westus3` explicitly. See section 0.
- **Resource reported Succeeded before it could answer.** The AI account sometimes reports control-plane `Succeeded` while the data-plane endpoint is still empty or `Accepted`, and model deployments then fail with `AccountIsNotSucceeded`. Fix: poll until `properties.endpoint` is non-empty and retry the deployment in a loop (`rebuild.sh` does this). In the first build one account had to be deleted and recreated. See section 1.
