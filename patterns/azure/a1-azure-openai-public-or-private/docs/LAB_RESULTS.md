# A1 "Private AI App" — Lab Results

**Pattern:** BastionTrust AI Pattern A1 — *No Key to Steal: How to Build a Private AI App in Azure*
**Subscription:** BastionTrust-Lab · **Region:** West US 3 · **Resource group:** rg-bt-a1-private-ai
**Built & tested:** originally 2026-12-31 ~16:28–18:10 EST (Firewall Basic); **REBUILT 2026-12-31 18:53–19:32 EST with Azure Firewall STANDARD + DNS proxy + Azure DNS security policy** — resource suffix is now `<sfx>`.
**Final state at handoff:** the **private/locked-down** build with **Firewall Standard**, verified and **LEFT RUNNING** for Azure-portal screenshot capture (see §10). The §8 teardown is the earlier (superseded) instruction — **do not tear down**.

Every row is labelled **Confirmed** (observed in the lab), **Assumption** (expected, not fully proven here), or **Limitation** (a known gap). Exact codes/messages are verbatim; secret values are masked to the last 4 chars everywhere.

---

## 1. Region decision
East US 2 was the first choice (gpt-4.1-mini GlobalStandard is available there). **Blocker:** this subscription has **zero B1 App Service quota in East US and East US 2** ("Operation cannot be completed without additional quota"). Probed regions: westus2 and westus3 have B1 quota; **westus2 lacks gpt-4.1-mini**. **West US 3 has both** gpt-4.1-mini GlobalStandard *and* B1 quota *and* Azure Firewall Basic, so the whole lab was built there. *(Confirmed.)*

---

## 2. What was deployed (BEFORE → AFTER)
- **AOAI:** `bt-a1-aoai-<earlier-sfx>` (kind OpenAI, custom subdomain), deployment **gpt-41-mini** (GlobalStandard, capacity 50 — capacity is free on pay-per-token and avoids 429s).
- **App:** `app-bt-a1-<earlier-sfx>` (B1 Linux, Python/Flask) + **receiver** `rcv-bt-a1-<earlier-sfx>` (second app on the same plan = no extra plan cost, outside the VNet).
- **Network:** vnet-hub (AzureFirewallSubnet, AzureFirewallManagementSubnet) + vnet-spoke (snet-app-integration, snet-private-endpoints), peered; **Azure Firewall Basic** fw-bt-a1 (private IP **10.0.1.4**); route table 0.0.0.0/0 → firewall on the integration subnet.
- **Private path:** private endpoint pe-aoai (sub-resource `account`, private IP **10.1.2.4**) + 3 private DNS zones (openai/cognitiveservices/services.ai), linked to the spoke.
- **Identity:** system-assigned MI on the app + **Cognitive Services OpenAI User** on the AOAI resource; app uses `DefaultAzureCredential`-style Entra tokens (scope ai.azure.com); **API key removed** from app settings.
- **Locks:** `disableLocalAuth=true`, `publicNetworkAccess=Disabled`, VNet integration with `outboundVnetRouting.allTraffic=true`, firewall app-rule allowing only Entra sign-in FQDNs.
- **Observability/governance:** diagnostics (AOAI Audit+RequestResponse+AllMetrics; firewall AZFW* resource-specific) → Log Analytics; 3 built-in Azure Policies assigned in **Audit** at the RG.

---

## 3. Proof tests

### BEFORE state (how many teams build it today)
| # | Test | Result | Evidence | Label |
|---|---|---|---|---|
| T6-b | App `/ask` using the API key | **HTTP 200** + real answer | recordings/T6-before | Confirmed |
| T1-b | "Poisoned package" reads env vars | Found `AZURE_OPENAI_API_KEY` (masked `…19xU`) | recordings/T1-before | Confirmed |
| T2-b | Package exfiltrates to the receiver | Collector logged masked loot, **HTTP 200** | recordings/T2-before | Confirmed |
| T3-b | Stolen key from the box (internet) | **HTTP 200** | recordings/T3-before | Confirmed |

### AFTER state (Pattern A1)
| # | Test | Result | Evidence | Label |
|---|---|---|---|---|
| T1-a | Package looks for a key | **No key present** — only `IDENTITY_ENDPOINT/HEADER` (MI local token service) | recordings/T2-after | Confirmed |
| T2-a | Package exfiltrates to the receiver | **Blocked** (TLS reset: `SSL: UNEXPECTED_EOF_WHILE_READING`); firewall logged **Deny** for `rcv-bt-a1-<earlier-sfx>.azurewebsites.net` | recordings/T2-after, P-firewall-log | Confirmed |
| T3-a | Stolen **key** from the box (internet) | **HTTP 401** "Access denied due to invalid subscription key or wrong API endpoint" | recordings/T3-after | Confirmed |
| T3-a′ | **Valid, authorized** Entra token from the box (internet) | **HTTP 403** "Public access is disabled. Please configure private endpoint." | recordings/T3-after-private | Confirmed |
| T4-a | Key from **inside** the VNet (network allowed) | **HTTP 401** "Access denied due to invalid subscription key…" | recordings/T4-after | Confirmed |
| T5-a | DNS for the model, resolved **inside** the app | **10.1.2.4** (private endpoint IP, via the privatelink CNAME) | recordings/T5-after | Confirmed |
| T6-a | Keyless `/ask` via MI over the private endpoint, through the firewall | **HTTP 200** + real answer | recordings/T6-after | Confirmed |
| T7 | Azure Policy compliance | 3 policies assigned (Audit). Compliance scan can take time to populate. | portal Policy blade | Assumption |
| T8 | Defender for Cloud / AI | Defender for AI Services **not enabled** (subscription-scope change; left as a recommendation). CSPM recommendations surface after plan enablement. | portal Defender blade | Limitation |

**Key nuance for the script — the external denial code depends on what the attacker presents:**
- stolen **key** → **401** (invalid subscription key; local auth disabled),
- valid token, **no role** → **401** PermissionDenied (RBAC),
- valid token **with** role → **403** "Public access is disabled" (the true network denial).
So "no public access" is proven specifically by T3-a′ (a legitimately-authorized caller still gets a network 403 from the internet).

---

## 4. Surprises / findings worth showing on screen
1. **Keyless sign-in did NOT break when egress was default-denied** (contrary to the research brief's gotcha #5, in the lab window). After routing all app egress to the default-deny firewall — and even after an app restart — `/ask` kept returning 200, while *general* egress (example.com, the receiver) was blocked. **Why:** Microsoft Learn states the MI back-end "maintain[s] a cache per resource URI for around 24 hours" and "it's currently not possible to force a managed identity's token to be refreshed before its expiration." So the platform served a cached token; the break is **real but deferred** up to ~24 h until a refresh must traverse the firewall. *This is a better, more honest teaching moment than the predicted instant break.* See §6 for the doc-verified answer.
2. **`disableLocalAuth=true` also blocks `listKeys`.** Once keys are disabled, `az cognitiveservices account keys list` returns `BadRequest: Failed to list key. disableLocalAuth is set to be true` — so an attacker with control-plane read still can't retrieve a key.
3. **Both token scopes work for inference** (open question 1): `https://ai.azure.com/.default` **and** the legacy `https://cognitiveservices.azure.com/.default` each returned 200 from the app. *(Confirmed.)*
4. **The exact "network denied" body** (open question 3) is **403 "Public access is disabled. Please configure private endpoint."** for the private build, and **403 "Access denied due to Virtual Network/Firewall rules."** for the public IP-allowlist variant. *(Confirmed.)*
5. **Firewall Basic has no DNS proxy**, so external name resolution still succeeds from inside the app (DNS queries leave via Azure DNS). Data exfil over HTTP/S is blocked, but DNS-tunnel-style exfil is not closed by Basic. *(Confirmed — see pen test P2.3 / TP-X3.)*
6. **Egress to an *allowed* FQDN succeeds at the network layer.** A POST to `login.microsoftonline.com` (allowed for Entra) reached the endpoint (HTTP 400 from the service). Any allowed domain that accepts uploads could stage data. *(Confirmed — TP-X4.)*

---

## 5. Answers to the research brief's open questions
1. **Does the legacy scope still work?** **Yes** — both `ai.azure.com` and `cognitiveservices.azure.com` audiences authenticated and returned inference 200. *(Confirmed.)*
2. **Does Cognitive Services OpenAI User authorize the routes?** **Yes** for the classic `/openai/deployments/.../chat/completions` route on this OpenAI-kind resource. *(Confirmed.)* (Foundry-kind v1 routes not tested — this lab used an OpenAI-kind account.)
3. **Exact outside-caller error with public disabled?** **403 "Public access is disabled. Please configure private endpoint."** (for an authorized identity). *(Confirmed.)*
4. **Foundry portal playground with disableLocalAuth?** Not tested (no portal session in this automated build). Still open.
5. **Minimal Entra FQDN set for MI token through the firewall?** The app kept working on a cached token, so the firewall allow set (`login.microsoftonline.com`, `login.microsoft.com`, `login.windows.net`, `*.login.microsoftonline.com`, `*.login.microsoft.com`) was **not exercised by a live token refresh** in-window. Allowed `westus3.login.microsoft.com` / `login.microsoftonline.com` *were* seen allowed in the firewall log. Treat the set as sufficient; confirm on a forced refresh (>24 h). Partially open.
6. **gpt-4.1-mini GlobalStandard available?** Yes in West US 3 (and East US 2), version 2025-04-14. *(Confirmed.)*
7–11. Not settled by this build (policy initiative name, Defender plan mapping, BCDR, Mooncrack) — carried forward.

---

## 6. Firewall ↔ managed-identity token: the verified answer
**Question:** with `outboundVnetRouting.allTraffic=true`, do App Service MI token requests traverse the VNet/firewall, or did caching mask it?
**Answer (doc-verified):** **Caching masked it.** `allTraffic` does route managed-identity traffic into the VNet (App Service VNet-integration routing doc; the deployed app shows `managedIdentityTraffic: true`). **But** the MI back-end caches a token per resource URI for **~24 h** and **cannot be force-refreshed** ([Learn: App Service managed identity](https://learn.microsoft.com/en-us/azure/app-service/overview-managed-identity)). During the lab the app served that cached token, so no token-acquisition call hit the default-deny firewall, and keyless sign-in kept working even after an app restart. The dependency is genuine and will surface on the next token refresh (≤24 h); the Entra sign-in FQDN allow rule is therefore required for steady-state operation. **For the video:** show the cached-token nuance, not an instant break.

---

## 7. Public vs Private comparison (Phase D)
Phase D reconfigured the *same* AOAI resource as the "public but locked down" variant (`publicNetworkAccess=Enabled`, `networkAcls.defaultAction=Deny`, IP allowlist, keys still disabled), then restored the private build.

| # | Test (public variant) | Result | Label |
|---|---|---|---|
| D4 | Endpoint discoverable | Public DNS resolves to a **public IP**; `pna=Enabled` | Confirmed |
| D1 | Valid Entra token from an **allowed** IP | **HTTP 200** | Confirmed |
| D3 | API key from an allowed IP | **HTTP 401** (local auth disabled) | Confirmed |
| D2 | Valid token from a **non-allowed** IP | **HTTP 403** "Access denied due to Virtual Network/Firewall rules." | Confirmed |

| Dimension | Public + locked down | Private (Pattern A1) |
|---|---|---|
| Internet exposure | Endpoint is **discoverable** (public DNS→public IP); relies on IP allowlist + identity | **No public access**; DNS→private IP; 403 from the internet |
| What blocks an attacker | Identity (keys off) **+** an IP allowlist (brittle: NAT pools, changing IPs) | Identity **+** network isolation **+** egress firewall (defense in depth) |
| Cost | Cheapest (no firewall/PE strictly required) | + Private endpoint (~$0.01/hr) + firewall (~$0.40/hr) |
| Complexity | Low (one resource setting) | Higher (VNet, PE, DNS, firewall, routing) |
| Blocks stolen key | Yes (401) | Yes (401) |
| Blocks reaching the model from the internet | Only from non-allowed IPs (403) | Yes, entirely (403) |
| Blocks data phoning home | No (no egress control) | Yes (firewall deny + log) |
| Best for | Quick hardening / dev | Production / sensitive workloads |

*Lab note:* the box egresses from a small NAT pool (<test-ip>/.21), so the single-IP allowlist was flaky until widened to `<test-egress-range>` — itself a real-world illustration of why IP allowlists are brittle.

---

## 8. Teardown — SUPERSEDED (the lab is now LEFT RUNNING for portal capture; see §10)
*(Kept for reference; the teardown below was run for the Basic build. Tonight's Standard build is intentionally left running.)*
The lab was **deleted** after all tests, artifacts, and a syntax-checked rebuild script were saved (kept so it could be rebuilt later).
```bash
# 1. delete the resource group (removes all 20 resources)
az group delete -n rg-bt-a1-private-ai --yes --no-wait
# 2. purge the soft-deleted Cognitive Services account so the name is reusable
az cognitiveservices account purge -g rg-bt-a1-private-ai -l westus3 -n bt-a1-aoai-<earlier-sfx>
# 3. verify nothing A1-related remains / is billing
az group exists -n rg-bt-a1-private-ai            # -> false
az cognitiveservices account list-deleted --query "[?name=='bt-a1-aoai-<earlier-sfx>']"   # -> []
```
**To rebuild (one command, deploys the final private state in West US 3):**
```bash
SFX=<sfx> bash rebuild.sh
```
Expected duration **~25–35 min** (Azure Firewall Basic ~7–15 min; AOAI account + model ~3–5 min; the rest a few minutes). See A1_BUILD_GUIDE.md for per-step detail and the portal blades to screenshot.

---

## 9. Recordings (terminal captures with timing for video rendering)
`lab/recordings/<ID>.{typescript,timing,txt}` — `script(1)` format, replayable with `scriptreplay <ID>.timing <ID>.typescript`.
T1/T2/T3/T6-before; T2/T3/T4/T5/T6-after; T3-after-private; B-firewall-break; P1-external; P2-insider; P-promptinjection; P-firewall-log; D-public-variant; D-public-variant-blocked; T4-keyrevoke (external poll), T4-inside.


---

## 10. Tonight's rebuild — Firewall Standard + the DNS-gap fix (proven)

Rebuilt from `rebuild.sh` (now **Standard**) in West US 3, suffix **`<sfx>`**. Build time **~39 min** (18:53:17 → 19:32:29 EST); firewall provisioning was ~22 min of that.

**Why Standard, not an in-place upgrade:** Microsoft Learn (*/azure/firewall/change-sku*) is explicit — *"Upgrading from Basic to Standard isn't supported."* Basic can't change SKU in place, so the firewall is deployed **as Standard** directly. The earlier Basic recordings remain the "gap" baseline.

### Resource names (suffix <sfx>) · region West US 3
- AOAI **`bt-a1-aoai-<sfx>`**, deployment `gpt-41-mini` (GlobalStandard, cap 50)
- App **`app-bt-a1-<sfx>`** — hostname **app-bt-a1-<sfx>.azurewebsites.net** · receiver **`rcv-bt-a1-<sfx>`**
- Firewall **`fw-bt-a1`** — **SKU Standard**, private IP **10.0.1.4**, **DNS proxy on**; policy `fwpol-bt-a1`
- DNS security policy **`dnspol-bt-a1`** (rule `block-exfil`, domain list `dl-exfil-block`) → linked to **vnet-hub**
- Private endpoint `pe-aoai` (10.1.2.4); 3 privatelink zones linked to **spoke AND hub** (so the firewall proxy resolves privatelink FQDNs)
- Log Analytics **`law-bt-a1-<sfx>`**

### Core after-tests (tonight — all Confirmed)
| Test | Result | Evidence |
|---|---|---|
| keyless — app /ask via managed identity | **HTTP 200** "lab ok" (auth_mode entra) | recordings/T-keyless-after-std |
| key-401 — fake/stolen api-key vs model (local auth off) | **HTTP 401** "invalid subscription key…" | recordings/T-key401-after-std |
| outside-403 — valid AUTHORIZED Entra token from the internet | **HTTP 403** "Public access is disabled." | recordings/T-outside403-after-std |
| exfil — insider POSTs masked loot to receiver | **HTTP 000 / blocked** (hostname + direct IP) | recordings/T-exfil-after-std |

### The DNS-gap fix — three states (before → after)
| State | example.com resolution | Blocked? | Logged? | Evidence |
|---|---|---|---|---|
| **Firewall Basic** (earlier) | resolves (no DNS proxy) | ❌ no | ❌ no | recordings/P2-insider (F10 baseline) |
| **Firewall Standard + DNS proxy** | resolves (2606:4700:10::ac42:93f3) | ❌ no — *forwards only* | ✅ **yes** (AZFWDnsQuery) | recordings/P-dns-standard-proxy |
| **+ Azure DNS security policy (Block)** | **no address returned** | ✅ **yes — blocked** | ✅ yes (DnsResponse) | recordings/P-dns-security-policy-block |

**What each does / doesn't stop (verified on Microsoft Learn):**
- *Standard DNS proxy* (*/azure/firewall/dns-settings*): forwards + **logs** every query and enables FQDN filtering, but **does not block** resolution.
- *Azure DNS security policy* (*/azure/dns/dns-security-policy*): a VNet-level **Block/Allow/Alert** on domain lists that **actually denies resolution** and logs it. I used a **blocklist** (example.com/exfil.example.com) linked to the **hub** VNet (where the firewall proxy resolves). Proven: listed domains no longer resolve; a non-listed domain (bing.com) still does; the app still reaches the model.
  - **Blocklist vs allowlist (honest limit):** a blocklist stops known-bad/Threat-Intel domains (add the `AzureDnsThreatIntel` managed list for Microsoft's feed); a **brand-new** attacker domain would still resolve. To stop *arbitrary* unknown tunnel domains you invert to an **allowlist** (block `.`, allow only the Azure/Entra names the firewall and app need) — stronger but operationally heavier and risks breaking Azure dependencies. Documented, not applied.

### FQDN filtering vs the "POST to allowed FQDN" finding (F11)
Standard FQDN filtering **narrows** it: a POST to the allow-listed `login.microsoftonline.com` still reaches it (HTTP 400), but a POST to a **non-allowed** FQDN (`graph.microsoft.com`) is **denied (000)**. **Not fully closed** — Standard has **no TLS/body inspection**, so data can still ride in a request body to an allow-listed sink. Full closure needs **Firewall Premium (TLS inspection)** or egress DLP. recordings/P-fqdn-allowed-std.

### Cost of the fix
Firewall **Standard ≈ +$0.85/hr** over Basic; Azure **DNS security policy ≈ $0.60/million queries + $0.50/mo per 1,000 domains** (prorated hourly) — pennies. See cost_log.md.

---

## 11. Microsoft Foundry resource — A1 now builds on Microsoft's latest resource type (2026-12-31, 20:06–20:26 EST)

A1 was updated to match Microsoft's latest direction. The lab now has a **Microsoft Foundry resource** next to the classic Azure OpenAI resource, locked the same way, and **the app now points at the Foundry resource**. Both resources are left RUNNING for portal capture.

### 11.1 What was created (verified against Microsoft Learn)
| Item | Value | Source / label |
|---|---|---|
| Foundry resource | **`bt-a1-foundry-<sfx>`**, kind **AIServices**, SKU S0, custom subdomain, **system-assigned identity**, **`allowProjectManagement=true`** | Learn *Quickstart: Set up Microsoft Foundry resources* (`az cognitiveservices account create --kind AIServices --assign-identity --allow-project-management true`). Confirmed |
| Project | **`proj-a1`** (`bt-a1-foundry-<sfx>/proj-a1`), system-assigned identity, endpoint `https://bt-a1-foundry-<sfx>.services.ai.azure.com/api/projects/proj-a1` | `az cognitiveservices account project create` (CLI ≥ 2.80). Confirmed |
| Model | deployment **`gpt-41-mini`**, gpt-4.1-mini 2025-04-14, **GlobalStandard, capacity 10** | Confirmed |
| Defaults at creation (before locking) | `disableLocalAuth=null` (keys ON), `publicNetworkAccess=Enabled`, **`networkAcls=null`** | Confirmed |
| Locks | `disableLocalAuth=true`, `publicNetworkAccess=Disabled`, **`networkAcls={bypass:"None", defaultAction:"Deny"}`** | Confirmed |
| Private endpoint | **`pe-foundry`**, groupId **`account`**, Approved, in `snet-private-endpoints`; DNS zone group `zg-foundry` with all 3 zones | Learn *Azure Private Endpoint private DNS zone values*: Foundry Tools, sub-resource `account`, zones privatelink.cognitiveservices / privatelink.openai / privatelink.services.ai .azure.com. Confirmed |
| Private IPs | **10.1.2.5** (cognitiveservices), **10.1.2.6** (openai), **10.1.2.7** (services.ai) | Confirmed |
| Role for app MI | **Cognitive Services OpenAI User** on the Foundry resource | see 11.3. Confirmed working |
| Diagnostics | `diag-foundry` → `law-bt-a1-<sfx>` (Audit, RequestResponse, AllMetrics) | Confirmed present; rows not yet ingested at 20:26 EST (first-ingestion lag) |
| App | `AZURE_OPENAI_ENDPOINT=https://bt-a1-foundry-<sfx>.openai.azure.com`, `AUTH_MODE=entra`, scope `https://ai.azure.com/.default` | Confirmed |

### 11.2 Core tests on the Foundry resource (recorded)
| Test | Result | Evidence | Label |
|---|---|---|---|
| Keyless — app `/ask` via managed identity | **HTTP 200**, answer "lab ok", auth_mode entra | recordings/F-keyless-foundry | Confirmed |
| Fake/stolen api-key from inside the app | **HTTP 401** "Access denied due to invalid subscription key or wrong API endpoint…" | recordings/F-key401-foundry | Confirmed |
| Authorized Entra token from the internet, `openai.azure.com` | **HTTP 403** "Public access is disabled. Please configure private endpoint." | recordings/F-outside403-foundry | Confirmed |
| Same, `services.ai.azure.com` and `cognitiveservices.azure.com` hostnames | **HTTP 403** same message (both) | recordings/F-outside403-foundry | Confirmed |
| Same, v1 route `/openai/v1/chat/completions` on services.ai | **HTTP 403** same message | recordings/F-outside403-foundry | Confirmed |
| No credential, from the internet | **HTTP 401** | recordings/F-outside403-foundry | Confirmed |
| DNS inside the app | openai → **10.1.2.6**, services.ai → **10.1.2.7**, cognitiveservices → **10.1.2.5** | recordings/F-dns-foundry | Confirmed |
| Insider exfil to receiver (hostname and direct IP) | **HTTP 000 / blocked** (both) | recordings/F-exfil-foundry | Confirmed |

The outside-403 test used the signed-in CLI user, which already holds **Foundry User** at subscription scope, so it is an authorized identity. **No temporary role was granted**, so none had to be removed. The only role assignments on either model resource are the app's managed identity (Cognitive Services OpenAI User).

Extra route/scope checks from inside the app (recordings/F-routes-foundry): the app's MI token (scope `https://ai.azure.com/.default`) got **200** on the legacy route and the v1 route on **all three** hostnames; a token for the legacy scope `https://cognitiveservices.azure.com/.default` also got **200**. Learn *Endpoints for Microsoft Foundry Models*: the base URL accepts both `https://<resource>.openai.azure.com/openai/v1/` and `https://<resource>.services.ai.azure.com/openai/v1/`, and "Tokens must be issued with scope `https://ai.azure.com/.default`".

### 11.3 Role choice: Cognitive Services OpenAI User vs Foundry User (formerly Azure AI User)
Role definitions read from this tenant:
- **Cognitive Services OpenAI User** (`5e0bd9bd-7b93-4f28-af87-19fc36ad61bd`): read on the resource plus OpenAI inference data actions (chat completions, completions, embeddings, responses, assistants…). **No `listKeys`.**
- **Foundry User** (`53ca6127-db72-4b80-b1b0-d745d6d5456d`, previously **Azure AI User**; Learn notes the rename keeps role IDs and permissions): data actions `Microsoft.CognitiveServices/*` (all Foundry data actions, including agents) **and** the control-plane action **`Microsoft.CognitiveServices/accounts/listkeys/action`** plus `projects/connections/listsecrets/action`.

**Choice: Cognitive Services OpenAI User.** It is the least-privilege role for an app that only calls an OpenAI model, and it worked on the Foundry resource (200 on every route tested). Foundry User is the role Learn recommends for developers building agents in a project; it is broader than A1 needs. Note `disableLocalAuth=true` blocks `listKeys` anyway, so the listKeys permission in Foundry User is contained, but least privilege still favours the OpenAI User role.

### 11.4 Classic Azure OpenAI vs Microsoft Foundry resource
| Dimension | Classic `bt-a1-aoai-<sfx>` | Foundry `bt-a1-foundry-<sfx>` |
|---|---|---|
| kind / project management | `OpenAI`, `allowProjectManagement=false` | `AIServices`, `allowProjectManagement=true`, project `proj-a1` |
| Identity on the resource | none | system-assigned (required for project management) |
| Endpoints exposed | only `<name>.openai.azure.com` | `<name>.openai.azure.com`, `<name>.services.ai.azure.com`, `<name>.cognitiveservices.azure.com` (+ regional speech/translator endpoints listed) |
| Private endpoint | `pe-aoai`, groupId `account`, **1 private IP** (10.1.2.4); zone group lists 3 zones but only the openai zone got an A record | `pe-foundry`, groupId `account`, **3 private IPs** (10.1.2.5/.6/.7), one A record per zone |
| Inference endpoint used by the app | `https://<name>.openai.azure.com/openai/deployments/gpt-41-mini/chat/completions?api-version=2024-10-21` | **same route works unchanged** |
| Token scope | `https://ai.azure.com/.default` (legacy cognitiveservices scope also worked) | same |
| Least-privilege role | Cognitive Services OpenAI User | Cognitive Services OpenAI User (same) |
| Locks | keys off, public off, bypass None | same |
| Keyless 200 / key 401 / outside 403 / exfil blocked | yes (earlier recordings) | yes (F-* recordings) |
| Extra capability | OpenAI models | broader model catalog, agents, evaluations, Foundry Tools (Learn *Upgrade Azure OpenAI to Microsoft Foundry*) |

**Upgrade note (Learn):** an existing classic resource can be upgraded in place (kind → AIServices, allowProjectManagement → true) and keeps its name, endpoint, keys and network settings. Resources that already have private endpoints can't be upgraded from the portal; the private endpoints must be deleted and recreated, or the upgrade done with Bicep/Terraform. After upgrade the private endpoint must be recreated so the services.ai and cognitiveservices IP configurations exist. Not performed here; both resources were built side by side.

### 11.5 Trusted-services exception (portal finding) — fixed on both
- **Portal:** classic resource → Networking → Disabled, and under **Exceptions** the box **"Allow Azure services on the trusted services list to access this cognitive services account"** was **checked** (portal/raw/02_aoai_networking.png, 20:01 EST).
- **API:** the same resource returned **`networkAcls: null`** on every API version tried (2023-05-01, 2024-10-01, 2025-06-01, 2025-09-01, previews). So the earlier pen-test line "bypass=null, no trusted-services exception present" (F4) read the API too literally. The portal shows the default as checked.
- **Foundry default at creation:** also `networkAcls=null` (same default).
- **Fix:** PATCH `networkAcls = {bypass: "None", defaultAction: "Deny"}` on both. Learn (*Configure Virtual Networks for Foundry Tools*, "Grant access to trusted Azure services for Azure OpenAI"): "To revoke the exception, set `networkAcls.bypass` to `None`"; the exception lets listed trusted services reach the resource "while maintaining network rules for other apps", and those services "use managed identity to authenticate". Learn lists Foundry Tools (`Microsoft.CognitiveServices`), Azure Machine Learning (`Microsoft.MachineLearningServices`) and Foundry IQ / Azure AI Search (`Microsoft.Search`). The resource's own `TrustedServices` capability also lists `Microsoft.VideoIndexer`.
- **Why A1 turns it off:** A1's promise is that the private endpoint is the only way in. The exception is another way in for other Azure services that hold a managed identity with a role on the resource. The lab app reaches the model through the private endpoint, so it does not need the exception.
- **Retest:** app → Foundry with bypass None: **200**. App → classic with bypass None: **200** (RequestResponse log shows the app's calls at 20:15 and 20:18 EST from 10.1.1.254). App restored to Foundry: **200**. recordings/F-bypass-none-retest, F-bypass-none-retest-classic.
- **Limit:** the lab cannot originate a call *from* a trusted service, so it shows the setting and the app still working, not a blocked trusted-service call. Label: setting Confirmed; exploit path not exercised.

### 11.6 Lab-only attack tooling on the public web app
The web app is **publicly reachable by design** (`publicNetworkAccess=Enabled`, access restrictions "Allow all" for main and SCM, `httpsOnly=false`). It carries lab-only tooling used to simulate a compromised insider:
- **`/internal/exec`** (POST) and **`/internal/miprobe`**, guarded by the **`LAB_EXEC_TOKEN`** app setting (without the token → 403). Lab pen-test harness only.
- **`COLLECTOR_URL`** app setting → the lab receiver `rcv-bt-a1-<sfx>` (fake attacker collector), read by **`lab_stealer.py`** (simulated poisoned package).

These are **excluded from the production IaC** (`iac/main.bicep`, `iac/main.tf` declare none of them) and must be excluded from the GitHub-ready app package (ship `app.py` without the `/internal/*` routes and without `lab_stealer.py`). `rebuild.sh` labels them **LAB-ONLY** and `LAB_TOOLS=0` builds without them. **Production** puts a WAF in front of the app (Azure Front Door or Application Gateway WAF), adds App Service access restrictions so only the WAF can reach it, and turns on HTTPS only.

### 11.7 Other observations
- The Foundry private endpoint uses **three** private IPs, one per hostname; the classic one uses one. Worth a caption on the private-endpoint DNS screen.
- The signed-in CLI identity holds **Foundry User** at subscription scope (pre-existing). Not changed.

## 12. Pre-teardown evidence check (2026-12-31, ~20:40 EST)

### 12.1 The 8 Audit "ListKey" rows on bt-a1-aoai-<sfx>
**Answer: all 8 were my own portal screenshot session, made by the signed-in lab account (a user identity, the same object ID as the Azure CLI login). None came from the app's managed identity, and none came from the earlier "stolen key" test setup.**

- **Log Analytics** (`AzureDiagnostics`, Category `Audit`, OperationName `ListKey`, Resource `BT-A1-AOAI-<SFX>`): 8 rows between **20:00:31 and 20:04:10 EST**. `CallerIPAddress`, `Caller_s`, the UPN claim and the app-id claim columns are **empty** for these rows. The only identity recorded is `properties_s` → `objectId`, which equals the signed-in user of the lab's Azure CLI session (checked with `az ad signed-in-user show`). The object ID and email are masked and not written here.
- **Activity log** has the same 8 operations at the same seconds, with caller = the signed-in user (`idtyp: user`), and adds the client app, source IP and result:

| Time (EST) | Client app (activity log `appid`) | Source IP | API version | Result |
|---|---|---|---|---|
| 20:00:31 | Azure Portal | <browser-ip> (screenshot browser) | 2025-07-01-preview | Failed — `BadRequest: Failed to list key. disableLocalAuth is set to be true` |
| 20:01:25 | Azure Portal | <browser-ip> | 2025-07-01-preview | Failed — same |
| 20:02:13 | Azure Portal | 2600:1700:… (second browser session) | 2025-07-01-preview | Failed — same |
| 20:02:23 | Azure Portal | 2600:1700:… | 2025-07-01-preview | Failed — same |
| 20:02:27 | Azure Portal | 2600:1700:… | 2025-07-01-preview | Failed — same |
| 20:02:38 | Azure AI Studio app (Foundry portal, ai.azure.com) | 2600:1700:… | 2022-10-01 | **Succeeded (OK)** |
| 20:03:34 | Azure Portal | <browser-ip> | 2025-07-01-preview | Failed — same |
| 20:04:10 | Azure OpenAI Studio (oai.azure.com) | <browser-ip> | 2022-10-01 | **Succeeded (OK)** |

- **Timing matches the capture:** `portal/raw/01_aoai_keys.png` (Keys and Endpoint blade of bt-a1-aoai-<sfx>) was saved at 20:00:49 EST, 18 seconds after the first ListKey. The other classic-resource screenshots run from 20:01 to 20:04 EST. The blade itself shows "API key authentication is disabled by your resource owner" in KEY 1 and KEY 2, so the portal displayed no key.
- **Not the stolen-key setup:** the earlier CLI `keys list` calls were on the first build (`bt-a1-aoai-<earlier-sfx>`, 17:12–17:36 EST, Azure CLI client app). No CLI listKeys call appears on the `<sfx>` resources.
- **Later, Foundry:** the Foundry Keys blade (11_foundry_keys.png, 20:29 EST) produced more listKeys calls at 20:29–20:30 EST, all **Failed** with the same disableLocalAuth error (Azure Portal once, then the Foundry portal nine times). These are in the activity log only; Foundry diagnostics had not reached Log Analytics.

**Finding worth a caption (needs care in the script):** 6 of the 8 calls, all on API version 2025-07-01-preview, were refused because local auth is disabled. **2 calls, both on the older API version 2022-10-01 and both from the AI Studio / OpenAI Studio client apps, are logged as Succeeded (OK)** on the same locked resource. The activity log does not record the response body, so this check cannot say whether a key was actually returned. Treat it as **an open question, not a proven bypass**: retest on a future build by calling `listKeys` with `api-version=2022-10-01` and recording only the HTTP status and whether the body contains key fields (never the values). Until then, do not narrate "listKeys is always refused when keys are disabled"; say "the portal and current API refuse to list keys when key sign-in is disabled".

### 12.2 Azure Policy compliance (portal/raw/27_policy_compliance.png, `az policy state list -g rg-bt-a1-private-ai`)
- The **3 A1 audit assignments** on the resource group are **Compliant**, each 100% (1 of 1): `a1-key-disabled`, `a1-net-restrict`, `a1-private-link`. They evaluated the classic resource bt-a1-aoai-<sfx> only; the Foundry resource bt-a1-foundry-<sfx> had no policy state yet.
- The inherited **Defender for Cloud default initiative** (`ASC Default`, subscription scope, shown as "ASC Default (subscription: …)") is **Non-compliant: 4 of 5 resources non-compliant** (20% compliant). Portal totals: 4 non-compliant policies out of 213.

Non-compliant recommendations from the default initiative (Production Readiness segment):

| Recommendation | Non-compliant resources | Note |
|---|---|---|
| App Service apps should only be accessible over HTTPS | app-bt-a1-<sfx>, rcv-bt-a1-<sfx> | Lab app left `httpsOnly=false` on purpose; production turns HTTPS Only on (see §11.6). |
| App Service apps should have resource logs enabled | app-bt-a1-<sfx>, rcv-bt-a1-<sfx> | App Service diagnostic logs not wired to Log Analytics in the lab. Production should send them. |
| App Service apps should use managed identity | rcv-bt-a1-<sfx> | The receiver is the lab's fake collector and has no identity. The real app is compliant. |
| Azure DDoS Protection should be enabled | vnet-hub, vnet-spoke | DDoS Network Protection is a paid plan; a production decision, not part of A1's core controls. |

Compliant in the same initiative for these resources: AI Services restrict network access, AI Services diagnostic logs enabled, AI Services key access disabled, AI Services use Private Link, App Service managed identity (app), FTPS only, CORS not open, remote debugging off, latest TLS version, Network Watcher enabled (both VNets).

## 13. Teardown (2026-12-31)

- Resource group delete started 20:44 EST. Azure Firewall `fw-bt-a1` delete succeeded 20:52:09 EST. Resource group `rg-bt-a1-private-ai` delete succeeded 20:55:22 EST.
- Soft-deleted Cognitive Services accounts `bt-a1-aoai-<sfx>` and `bt-a1-foundry-<sfx>` were purged (`az cognitiveservices account purge`); purge finished by 21:03 EST.
- Verification at 21:03 EST: `az group exists` for `rg-bt-a1-private-ai` returned false. `az cognitiveservices account list-deleted` returned 0 accounts. No policy assignments with `a1` in the name remain.
- Remaining subscription resources, left in place because they are not part of this lab: Network Watcher instances in `NetworkWatcherRG` (eastus, westus2, eastus2, westus3), including `NetworkWatcher_westus3`, which is the subscription's regional watcher and is not named bt-a1. Also left: `rg-bt-p2-lab`, the DefaultResourceGroup groups, and one unrelated Cognitive Services account in `DefaultResourceGroup-CUS`.
