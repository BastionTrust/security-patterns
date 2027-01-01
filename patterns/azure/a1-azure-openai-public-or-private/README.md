<p align="center">
  <img src="https://img.shields.io/badge/AI%20Pattern-A1-7C3AED?style=for-the-badge" alt="AI Pattern A1">
  <img src="https://img.shields.io/badge/Azure-OpenAI%20on%20Microsoft%20Foundry-0078D4?style=for-the-badge&logo=microsoftazure&logoColor=white" alt="Azure OpenAI on Microsoft Foundry">
  <img src="https://img.shields.io/badge/Access-Keyless%20managed%20identity-0D9488?style=for-the-badge" alt="Keyless managed identity">
  <img src="https://img.shields.io/badge/Network-Public%20locked%20down%20or%20Private-0D9488?style=for-the-badge" alt="Public locked down or private">
  <img src="https://img.shields.io/badge/Live%20Lab-Verified%20Dec%2031%2C%202026-10B981?style=for-the-badge" alt="Live lab verified December 31, 2026">
  <img src="https://img.shields.io/badge/IaC-ARM%20%7C%20Bicep%20%7C%20Terraform-F59E0B?style=for-the-badge" alt="ARM, Bicep, Terraform">
</p>

# AI Pattern A1: Public or Private? How to Lock Down Azure OpenAI Either Way

**Series:** AI Security Patterns, first episode | **Video:** [Watch AI Pattern A1 on YouTube](https://www.youtube.com/@BastionTrust) | **LinkedIn:** [Bastion Trust](https://www.linkedin.com/company/bastion-trust/)

Every AI app has to answer one question: who can call the model, and from where. If the model can be reached with a key, and that key leaks, anyone on the internet can use your model, and you pay for it. This kind of leak already happens through real software. On December 22, 2026, a real Python package, PyMilvus version 3.0.6, was released with code that tried to steal cloud and AI credentials. That code had bugs, and only those bugs stopped it from sending anything.

AI Pattern A1 removes the key and controls who can reach the model. I built it two ways in my lab: **public, but locked down**, and **fully private**. Then I attacked my own build from three positions, so this package shows what held and what got through.

<p align="center">
  <img src="architecture-diagram-a1-private.png" alt="AI Pattern A1 private build: user to the App Service web app with a managed identity and no key, through spoke VNet integration and private endpoints pe-foundry and pe-aoai over Private Link to the Microsoft Foundry resource and the classic Azure OpenAI resource, both with public access off; all outbound traffic routed to Azure Firewall Standard with DNS proxy in the hub VNet, plus an Azure DNS security policy; Microsoft Entra ID, three private DNS zones, Log Analytics, Azure Policy and Defender for Cloud" width="100%">
</p>

<p align="center"><em>The final private build of the A1 lab, with Azure Firewall Standard, DNS proxy and the Azure DNS security policy. Lab name suffixes are replaced with <code>&lt;sfx&gt;</code>. The attacker laptop and the collector server are test machines I used for the proof and the pen test.</em></p>

| Folder or file | What it contains |
|---|---|
| [`architecture-diagram-a1-private.png`](architecture-diagram-a1-private.png) | Architecture diagram of the final private build, drawn with official Azure icons |
| [`docs/A1_BUILD_GUIDE.md`](docs/A1_BUILD_GUIDE.md) | Build guide: each setting, the options, what I chose and why, plus the lab notes |
| [`docs/LAB_RESULTS.md`](docs/LAB_RESULTS.md) | Every lab test with its result and evidence label |
| [`docs/PENTEST_REPORT.md`](docs/PENTEST_REPORT.md) | Pen test report from three positions, with findings, fixes and retests |
| [`docs/THREAT_MODEL.md`](docs/THREAT_MODEL.md) and [`docs/threat_paths.json`](docs/threat_paths.json) | The 31-path threat model mapped to MITRE ATLAS and MITRE ATT&CK |
| [`docs/LAW_EVIDENCE.md`](docs/LAW_EVIDENCE.md) | Log Analytics queries and results |
| [`docs/cost_log.md`](docs/cost_log.md) | Lab cost log and list prices |
| [`docs/deployed_topology.json`](docs/deployed_topology.json) | Sanitized inventory of the deployed lab |
| [`rebuild.sh`](rebuild.sh) | One-command Azure CLI build of the private pattern, without the lab-only attack tooling |
| [`iac/arm/`](iac/arm/) | ARM template compiled from the Bicep |
| [`iac/bicep/`](iac/bicep/) | Bicep for the private build (Foundry by default, classic optional) |
| [`iac/terraform/`](iac/terraform/) | Terraform using the `azurerm` provider |
| [`azure-policy/`](azure-policy/) | The three built-in Azure Policy assignments used in the lab |
| [`cspm/`](cspm/) | CSPM Cloud Configuration Rules and the Defender for Cloud lab result |
| [`app/`](app/) | The sample chat app that calls the model with its managed identity |
| [`screenshots/`](screenshots/) | 35 masked Azure portal screenshots |

---

## 1. The problem and typical use cases

A typical AI app is an ordinary web app that calls a model running somewhere else in Azure. When the user types a question, the web app sends it to the model, gets an answer back, and shows it on the screen. An app built this way usually has three weak spots:

1. **The API key.** The app keeps the key in its settings and sends it with every call. A key is a fixed secret that works for anyone who has it, and the model can't tell who is calling. Anything that can read the app's settings can take the key, including a package the app installs.
2. **The public endpoint.** The model answers requests from anywhere on the internet, so a stolen key works from any machine.
3. **Outbound traffic.** The app can send data to any address on the internet, so code that has taken over the app can send the key, or the prompts, wherever it wants.

A1 deals with all three. It fits chat apps, internal assistants and document Q&A apps that call Azure OpenAI or Microsoft Foundry models from Azure.

### Microsoft Foundry and classic Azure OpenAI

The model service has had more than one name: Azure AI Studio, then Azure AI Foundry, and today Microsoft Foundry. Foundry is Microsoft's platform for building AI apps and agents, with one Foundry resource, projects inside it, and one place to manage access control, networking and policy. My lab uses a Foundry resource (kind `AIServices`, project management on, project `proj-a1`) running gpt-4.1-mini. Classic Azure OpenAI (kind `OpenAI`) still exists, so I built one beside the Foundry resource, and the same lockdown worked on both.

When I created the Foundry resource, public internet access was on and key sign-in was allowed, because that's how a new resource is set up by default. So two of the three weak spots are open from the first day.

## 2. Public locked down or fully private: which one fits

Private means only your Azure network, and networks connected to it, can reach the model. The easiest way to decide is to look at where the code that calls the model runs.

**Stay public and lock it down when:**
- your app runs outside Azure and has no private connection into your Azure network (a VPN, or ExpressRoute, a dedicated connection into Azure);
- a partner's software service calls your model, because you don't control that network;
- it is a short prototype, because a firewall and a private network can cost more than the experiment;
- the host can't join a VNet. For example, Azure Functions on the Consumption plan can't send outbound traffic through a VNet, and App Service needs at least the Basic tier to do that.

**Go fully private when:**
- your app runs in Azure and can join a VNet, or your offices connect to Azure over VPN or ExpressRoute;
- your prompts contain sensitive data;
- an auditor wants proof that the model can't be reached from the internet.

My rule is to check whether every caller can reach your Azure network privately. If they all can, go private. If they can't, go public and lock it down. Either way, the keys get turned off.

| | Public, locked down | Private |
|---|---|---|
| Model network setting | `publicNetworkAccess=Enabled`, `networkAcls.defaultAction=Deny`, IP allowlist | `publicNetworkAccess=Disabled`, private endpoint |
| Keys | Off | Off |
| Identity | Microsoft Entra ID token | Microsoft Entra ID token |
| Endpoint visible in public DNS | Yes, resolves to a public IP | The name resolves publicly, but only the private endpoint answers |
| Controls what the app sends out | No | Yes, hub firewall with default deny |
| Lab result | Allowed IP + valid token: 200. Allowed IP + key: 401. Other IP + valid token: 403 "Access denied due to Virtual Network/Firewall rules." | Valid authorized token from the internet: 403 "Public access is disabled. Please configure private endpoint." |

The public build holds against outsiders, but it has trade-offs. Anyone can still find the endpoint in public DNS, and an IP allowlist can be hard to keep accurate. My test machine goes out through a small NAT pool, and allowing a single IP didn't work reliably until I made the rule wider. Public builds in production usually put an AI gateway in front of the model to set limits and log requests. That is covered in AI Pattern A2.

## 3. Architecture: one request, end to end

This follows one request through the private build, in the order it meets each piece.

1. **The user sends a question to the web app** on Azure App Service.
2. **The app proves who it is with a managed identity.** Azure gives the app its own identity and rotates the secrets behind it, so nothing sits in a config file. The app asks the App Service local token service (`IDENTITY_ENDPOINT` and `X-IDENTITY-HEADER`) for a token, and Microsoft Entra ID sends back a signed token.
3. **The token has a scope.** Using the model, which means sending prompts and getting answers, happens on the data plane. Managing the resource, such as listing keys or changing network settings, happens on the management plane. My app asks for the data plane scope `https://ai.azure.com/.default`. The older `https://cognitiveservices.azure.com/.default` scope also returned 200 in my lab.
4. **The app looks up the model's name.** The model has a private endpoint, a network interface in your VNet with a private IP address. Private Link is the connection from that endpoint to the model service on Microsoft's network. Private DNS zones linked to the VNet make the model's normal name resolve to the private IP inside the VNet.
5. **The request reaches the model over Private Link with the token attached.** The model makes three checks: the network path (it has to be the private endpoint), the token's signature, scope and expiry, and RBAC, to see whether this identity has a role that allows the call.
6. **The model sends the answer back to the app**, and the app shows it to the user.
7. **Anything else the app tries to send out** goes through VNet integration and a route table to Azure Firewall in the hub VNet, which denies everything except Microsoft Entra ID.

## 4. Identity: managed identity, token scope and role choice

- The app uses a **system-assigned managed identity**. There is no key in the app settings.
- The Foundry resource also has a managed identity of its own, which it needs before it can manage projects. That identity is separate from the app's identity.
- **Role choice.** Microsoft's quickstarts tell builders to use **Foundry User**, which used to be called Azure AI User. Its definition allows every Foundry data action, and it also allows two sensitive management actions: listing the API keys (`Microsoft.CognitiveServices/accounts/listkeys/action`) and listing secrets on project connections (`projects/connections/listsecrets/action`).
- My app only asks the model questions, so I assigned the narrower **Cognitive Services OpenAI User** role (`5e0bd9bd-7b93-4f28-af87-19fc36ad61bd`) on the model resource. It can't list keys or read connection secrets, and it worked on every Foundry route I tested, including the v1 route on all three Foundry host names.

## 5. Keys off

I deleted the key from the app's settings and set `disableLocalAuth=true` on both resources. Microsoft says this change can take anywhere from a few minutes to a few hours to reach the service that checks the keys, so test again later. In my lab, a key was refused with **401** "Access denied due to invalid subscription key or wrong API endpoint", both from the internet and from inside the VNet.

Once keys are off, the portal and the current API also refuse to list them (`BadRequest: Failed to list key. disableLocalAuth is set to be true`). After you turn off keys, check the resource's audit logs. Older portal pages still ask to list the keys in the background when someone opens the keys page. In my lab, two of those background calls, both on the older API version 2022-10-01 from the Foundry and Azure OpenAI studio pages, were logged as Succeeded. The activity log has no response body, so I can't say whether a key was returned. I treat that as an open question, not a proven bypass.

## 6. Private endpoint, Private Link and DNS

- Private endpoint `pe-foundry`, sub-resource `account`, in `snet-private-endpoints`.
- **Foundry answers on three host names** (`<name>.openai.azure.com`, `<name>.services.ai.azure.com`, `<name>.cognitiveservices.azure.com`), so its private endpoint gets three private IP addresses (10.1.2.5, 10.1.2.6 and 10.1.2.7 in my lab). The classic resource gets one (10.1.2.4).
- Three private DNS zones: `privatelink.openai.azure.com`, `privatelink.cognitiveservices.azure.com` and `privatelink.services.ai.azure.com`. They are linked to the **spoke and the hub**, because the firewall DNS proxy resolves names from the hub.
- Inside the app, all three Foundry names resolved to private IPs.
- You can upgrade a classic resource to Foundry and keep its endpoint and security settings. Microsoft's docs say that if the classic resource already has a private endpoint, the portal won't run the upgrade, and the private endpoint has to be recreated so all three addresses exist. I built the two resources side by side, so I didn't run that upgrade myself.
- A service endpoint is a middle option: traffic from your VNet stays on Microsoft's network, but the model keeps its public IP. I didn't deploy it, so that comes from Microsoft's documentation.

### Trusted-services bypass set to None

With public access disabled, the portal still showed **"Allow Azure services on the trusted services list to access this cognitive services account" checked** by default, while the API returned `networkAcls: null`. That exception lets listed Azure services, such as Azure AI Search or Azure Machine Learning, reach the model with their own managed identity even when public access is off. My app uses the private endpoint, so I set `networkAcls = { bypass: "None", defaultAction: "Deny" }` on both Foundry and classic, and the app still returned 200. I couldn't send a call from a trusted Azure service in this lab, so I haven't tested whether one is now blocked. I'll test that in episode A5, where Azure AI Search is part of the build.

## 7. Egress firewall with default deny

- App Service VNet integration on `snet-app-integration`, with `outboundVnetRouting.allTraffic=true` so all outbound traffic, including managed identity traffic, goes into the VNet.
- Route table `rt-app-egress`: `0.0.0.0/0` to the firewall private IP 10.0.1.4, associated with the integration subnet.
- **Azure Firewall Standard** in the hub VNet, **default deny**, with an application rule and a network rule that allow only the Microsoft Entra ID sign-in host names on TCP 443. The model is reached through the private endpoint, so it doesn't need an internet rule. Because the firewall is in its own hub, code that takes over the app can't turn it off.
- **DNS proxy on**, with the spoke VNet DNS and `WEBSITE_DNS_SERVER` pointing at the firewall, so every app DNS query is logged in `AZFWDnsQuery`.
- **Azure DNS security policy** `dnspol-bt-a1`, linked to the hub VNet, with a Block rule for listed tunnel domains.
- **Managed identity token cache.** When I first set the firewall to default deny, keyless sign-in kept working, even after a restart. App Service keeps managed identity tokens for about 24 hours, and you can't force a refresh. So if the Entra ID rule is missing, everything works on the first day and then stops up to a day later.

### The DNS gap and how I closed it

| State | Test tunnel domain (example.com) | Blocked? | Logged? |
|---|---|---|---|
| Firewall Basic | Resolves | No | No |
| Firewall Standard + DNS proxy | Resolves | No, the proxy only forwards | Yes, `AZFWDnsQuery` |
| + Azure DNS security policy Block rule | No address returned | Yes, for listed domains | Yes, 6 Deny rows in `DNSQueryLogs` |

Microsoft's docs say Azure Firewall Basic can't be upgraded to Standard in place, so I rebuilt the firewall as Standard. The limit is that this is a blocklist. You can add Microsoft's threat intelligence list (`AzureDnsThreatIntel`), but a new attacker domain still resolves unless you switch to an allowlist, which takes more work and can break things Azure needs.

Standard also narrowed the finding about uploads to an allowed host name. Standard filters by host name, and it denied a non-allowed host such as `graph.microsoft.com`. A POST to the allowed Entra ID sign-in host still left the network, and Standard doesn't inspect the request body. Full inspection needs TLS inspection on Firewall Premium.

## 8. The lab build

I built the lab in West US 3 on December 31, 2026: App Service B1 Linux with the Python chat app, the Foundry resource and the classic Azure OpenAI resource side by side, the spoke and hub VNets, private endpoints, Azure Firewall Standard, the DNS security policy, Log Analytics, and three Azure Policy assignments. Before adding the pattern, I set the app up the way many teams build it, with the API key in its settings and the model open to the internet, so I could attack that version first.

The lab used test-only tooling to simulate a compromised app and a poisoned package. That tooling is **not** in this package or in the templates. The lab was torn down after the portal screenshots were captured.

## 9. The proof: the poisoned package, before and after

| Test | Before (key in app settings) | After (Pattern A1 private) |
|---|---|---|
| Simulated poisoned package reads app settings | Found the API key | No key found, only the managed identity token service settings |
| Package sends what it found to my collector | Collector received it, HTTP 200 | Blocked, firewall Deny logged in Log Analytics |
| Stolen key used from the internet | HTTP 200 | HTTP 401 |
| App answers questions | HTTP 200 | HTTP 200, with no key anywhere |

## 10. Pen test results from three positions

I followed Microsoft's rules for cloud pen testing: only my own resources, and no denial-of-service floods. None of the findings was rated Critical.

### Position 1: Outside attacker

| ID | What I tried | Result | Severity |
|---|---|---|---|
| F1 | No credentials, fake key, forged, expired or wrong-audience token against the model | All denied (401/403) | Held |
| F2 | Valid token from an identity with the right role, sent from the internet | 403 "Public access is disabled" | Held |
| F3, F16 | The three Foundry host names and the v1 route from the internet | 403 on all of them | Held |
| F5 | Kudu/SCM admin site | Reachable, but no-auth returns 401; SCM and FTP basic-auth publishing disabled | Low, recommend access restrictions |
| F6 | Public DNS lookup of the model names | Names resolve publicly, but only the private endpoint answers | Info, by design |

### Position 2: Assumed breach (attacker already inside the app)

| ID | What I tried | Result | Severity |
|---|---|---|---|
| F7 | Get the app's managed identity token | Token obtained. This is the stated limit of the pattern: a compromised app can call the model as itself | Medium, residual, A2/A4 |
| F8 | Use the identity to list keys or call ARM | Failed for three reasons: no management role, firewall blocked management.azure.com, and keys are disabled | Held |
| F9 | Send data out by host name, by IP, on port 8080, over IPv6 | All blocked | Held |
| F10 | DNS tunneling | Basic: gap. Standard proxy: logged. DNS security policy: listed domains blocked | Closed for listed domains |
| F11 | POST to an allowed host name (Entra ID sign-in) | Reached the service; non-allowed host names denied on Standard | Low, needs Premium TLS inspection to close |

### Position 3: Blue team (defenders watching the logs)

| ID | What I checked | Result |
|---|---|---|
| F13 | Do blocked attempts show up in Log Analytics? | Yes. `AZFWApplicationRule` shows Deny for the collector, example.com and management.azure.com, and Allow for the Entra ID sign-in host names |

### Configuration findings

| ID | Finding | Status |
|---|---|---|
| F14 | Trusted-services exception checked by default | Fixed with `bypass=None` on both resources, app retested 200 |
| F15 | Lab-only insider tooling on the public web app | Excluded from this package and the templates. Production puts a WAF in front of the app |
| F12 | Overt jailbreak prompt | Blocked by the default content filter. Out of A1 scope, covered in A3 |

Defender for AI Services was not enabled in the shared lab subscription, so its alerts were not tested.

## 11. Threat model: 31 attack paths

I listed 31 ways someone could attack this app and mapped each one to MITRE ATLAS, which covers known attacks on AI systems, and to MITRE ATT&CK. The full table is in [`docs/THREAT_MODEL.md`](docs/THREAT_MODEL.md), and the machine-readable version is [`docs/threat_paths.json`](docs/threat_paths.json).

| Coverage | Paths | Examples |
|---|---|---|
| Closed by A1 (13) | TP-K1, K3, N1, N2, N4, N5, X1, X2, X3, X5, A2, A3, A5 | Stolen keys, direct internet access to classic and Foundry, over-privileged roles, secrets in settings, the trusted-services exception, direct or alternate-port exfiltration, listed DNS tunnel domains, lab-only tooling kept out of production |
| Partly closed or trade-off (11) | TP-K2, X4, A1, A4, S1, M5, L1, L2, D1, V1, N3 | The app using its own token, uploads to an allowed host name, Kudu hardening, log changes, prompts written to logs, the public allowlist |
| Outside A1 scope (7) | TP-K4, S2, M1, M2, M3, M4, D2 | Admin account compromise, hijacked MCP packages, prompt injection and jailbreaks (A3), response leakage (A3/A5), content DLP (A5) |

I tested 23 of the 31 paths in the lab. The other 8 are marked as not tested.

## 12. Production readiness

### Cost

List prices from the Azure Retail Prices API, checked December 31, 2026, West US 3. Monthly figures use 730 hours.

| Component | Rate | Approximate monthly cost |
|---|---|---|
| Azure Firewall Standard | $1.25/hour | $912.50 |
| Azure Firewall Basic (first build, no DNS proxy) | $0.395/hour | $288.35 |
| Private endpoint | $0.01/hour | $7.30 |
| App Service B1 Linux | $0.017/hour | $12.41 |
| Firewall public IP | $0.005/hour | $3.65 |
| Azure DNS security policy | $0.60 per 1M queries + $0.50/month per 1,000 domains | Depends on queries |
| gpt-4.1-mini GlobalStandard | $0.40 per 1M input tokens, $1.60 per 1M output tokens | Depends on usage |

My lab, with Firewall Standard and both model resources running, cost about $1.31 an hour, and the whole day came to about $2.75 to $2.85. The firewall is most of the cost. In a company, one hub firewall usually serves many apps, so those apps share the cost.

### High availability

I tested one region and one app instance. Pay-as-you-go model capacity is provided when it's available and isn't guaranteed. Reserved capacity is sold as provisioned throughput units (PTU). Failing over to another region needs private endpoints and DNS in each region, with a gateway in front. I didn't test any of that here.

### Front end

The lab-only test routes are removed from this package. In production, put a WAF in front of the public app (Azure Front Door with WAF or Application Gateway with WAF), set App Service access restrictions so only the WAF can reach it, and turn on HTTPS Only. Pattern P1 covers that setup.

### Preventive: Azure Policy

Three built-in policies ran in Audit mode at resource group scope: key access disabled, restrict network access, and use Private Link. They reported the classic resource as Compliant, 3 of 3. The Foundry resource was still waiting for its first check. After they show no problems, switch them to Deny. See [`azure-policy/`](azure-policy/).

### Detective: Microsoft Defender for Cloud CSPM

The Defender for Cloud default initiative flagged four things: HTTPS Only was off, App Service logs were off, my fake collector had no managed identity, and Azure DDoS Protection was off on my VNets. Defender for AI Services adds threat alerts on top of that, but I left it off in my shared lab. See [`cspm/`](cspm/).

Policy and CSPM don't prove that outbound traffic actually goes through your firewall, and they don't prove that DNS is really blocked. Only live testing proves that.

## 13. Lab notes

These build issues are useful if you rebuild the lab, but they say nothing about the pattern itself.

- **Region and quota.** East US 2 was my first choice because gpt-4.1-mini GlobalStandard is available there, but my lab subscription had zero B1 App Service quota in East US and East US 2 ("Operation cannot be completed without additional quota"). West US 2 had B1 quota but no gpt-4.1-mini. West US 3 had all three, so I built the whole lab there. If you hit the same quota error, pick a region that has all three, or request quota. Because the resource group was first created in East US 2, network resources (private endpoint, route table, firewall) must pass `-l westus3` explicitly, or they inherit the resource group region.
- **Resource reported Succeeded before it could answer.** The AI account sometimes reports `Succeeded` while its endpoint is still empty or `Accepted`, and model deployments then fail with `AccountIsNotSucceeded`. The fix is to poll until `properties.endpoint` is not empty and retry the deployment in a loop. `rebuild.sh` does this. In the first build one account had to be deleted and recreated.
- **Log Analytics first-ingestion lag.** The firewall and DNS policy tables took a while to show their first rows. The test results themselves were proven by the terminal recordings.

## 14. Quickstart

Set a unique suffix first. The templates default to `demo01`.

### ARM

```bash
az group create -n rg-bt-a1-private-ai -l westus3
az deployment group create -g rg-bt-a1-private-ai \
  -f iac/arm/a1-template.json -p sfx=<sfx> modelKind=foundry
```

### Bicep

```bash
az deployment group create -g rg-bt-a1-private-ai \
  -f iac/bicep/main.bicep -p sfx=<sfx> modelKind=foundry
```

### Terraform

```bash
cd iac/terraform
terraform init
terraform apply -var sfx=<sfx> -var model_kind=foundry
```

The azurerm provider has no resource for the Azure DNS security policy, so Terraform does not create it. Create it with `rebuild.sh` or use Bicep.

### After deployment (required)

```bash
# Route all outbound traffic, including managed identity traffic, into the VNet
az resource update --ids <app-id> --set properties.outboundVnetRouting.allTraffic=true

# Deploy the app code
cd app && zip -r ../app.zip app.py requirements.txt startup.sh
az webapp deploy -g rg-bt-a1-private-ai -n app-bt-a1-<sfx> --src-path ../app.zip --type zip
```

Or build everything, including the DNS security policy and the policy assignments, with `SFX=<sfx> bash rebuild.sh`.

## 15. AI Pattern A1 checklist

| # | Check | Where to verify |
|---|---|---|
| 1 | App uses a managed identity, and no API key is in app settings | App Service Identity and Environment variables |
| 2 | App requests the data plane scope `https://ai.azure.com/.default` | App settings `AOAI_SCOPE` |
| 3 | App identity has Cognitive Services OpenAI User, not Foundry User, on the model resource | Model resource Access control (IAM) |
| 4 | `disableLocalAuth=true` on the model resource | Resource JSON |
| 5 | Private build: `publicNetworkAccess=Disabled` and an approved private endpoint | Networking, Private endpoint connections |
| 6 | Public build: IP allowlist with default action Deny, keys off | Networking |
| 7 | `networkAcls.bypass=None`, and the trusted-services checkbox is unchecked | Networking, Exceptions |
| 8 | Private DNS zones for all three suffixes linked to spoke and hub | Private DNS zone Virtual network links |
| 9 | VNet integration with route all enabled | App Service networking |
| 10 | Route table `0.0.0.0/0` to the hub firewall on the integration subnet | Route table |
| 11 | Firewall Standard or Premium, default deny, only Entra ID allowed | Firewall policy rules |
| 12 | DNS proxy on, spoke DNS and `WEBSITE_DNS_SERVER` point at the firewall | Firewall policy DNS |
| 13 | DNS security policy linked to the hub VNet | DNS security policy Virtual network links |
| 14 | Diagnostics for the model, firewall and DNS policy sent to Log Analytics | Diagnostic settings |
| 15 | Azure Policy assignments reviewed, then switched to Deny | Policy compliance |
| 16 | Production front end: WAF, access restrictions, HTTPS Only | App Service networking |

## 16. Screenshots

All screenshots are masked. Account details, subscription and tenant IDs, and user and object IDs are covered, and the lab name suffix is replaced with `<sfx>`.

| File | What it shows |
|---|---|
| [01_aoai_keys.png](screenshots/01_aoai_keys.png) | Classic Azure OpenAI Keys and Endpoint, key authentication disabled |
| [02_aoai_networking.png](screenshots/02_aoai_networking.png) | Classic networking with public access disabled and the trusted-services exception checked (before the fix) |
| [02b_aoai_pe_connections.png](screenshots/02b_aoai_pe_connections.png) | Classic private endpoint connection approved |
| [03_aoai_deployments.png](screenshots/03_aoai_deployments.png) | Classic model deployment gpt-41-mini |
| [04_aoai_iam.png](screenshots/04_aoai_iam.png) | Classic role assignments: app managed identity as Cognitive Services OpenAI User |
| [05_app_identity.png](screenshots/05_app_identity.png) | App Service system-assigned managed identity on |
| [06_app_envvars.png](screenshots/06_app_envvars.png) | App settings names, values hidden. `COLLECTOR_URL` and `LAB_EXEC_TOKEN` are lab-only |
| [07_app_vnet.png](screenshots/07_app_vnet.png) | App Service VNet integration |
| [08_pe_dns.png](screenshots/08_pe_dns.png) | Classic private endpoint DNS configuration |
| [09_dnszone_links.png](screenshots/09_dnszone_links.png) | Private DNS zone linked to spoke and hub |
| [09b_dnszone_record.png](screenshots/09b_dnszone_record.png) | Private DNS A record |
| [10_foundry_overview.png](screenshots/10_foundry_overview.png) | Foundry resource overview |
| [11_foundry_keys.png](screenshots/11_foundry_keys.png) | Foundry Keys and Endpoint, key authentication disabled |
| [12_foundry_networking.png](screenshots/12_foundry_networking.png) | Foundry networking, public access disabled and the trusted-services exception unchecked |
| [12b_foundry_pe_connections.png](screenshots/12b_foundry_pe_connections.png) | Foundry private endpoint connection approved |
| [13_foundry_iam.png](screenshots/13_foundry_iam.png) | Foundry role assignments |
| [14_pe_foundry_dns.png](screenshots/14_pe_foundry_dns.png) | Foundry private endpoint DNS configuration with three private IPs |
| [15_classic_networking_after.png](screenshots/15_classic_networking_after.png) | Classic networking after the trusted-services exception was turned off |
| [16_foundry_portal_project.png](screenshots/16_foundry_portal_project.png) | Foundry portal project proj-a1, showing network access unavailable from outside |
| [17_foundry_portal_deployments.png](screenshots/17_foundry_portal_deployments.png) | Foundry portal model deployments |
| [18_firewall_overview.png](screenshots/18_firewall_overview.png) | Azure Firewall overview, Standard |
| [19_fwpolicy_dns.png](screenshots/19_fwpolicy_dns.png) | Firewall policy DNS proxy |
| [20_fwpolicy_app_rules.png](screenshots/20_fwpolicy_app_rules.png) | Firewall policy application rules |
| [20b_fwpolicy_net_rules.png](screenshots/20b_fwpolicy_net_rules.png) | Firewall policy network rules |
| [21_route_table.png](screenshots/21_route_table.png) | Route table route to the firewall |
| [21b_route_table_subnets.png](screenshots/21b_route_table_subnets.png) | Route table subnet association |
| [22_dnspolicy_rules.png](screenshots/22_dnspolicy_rules.png) | DNS security policy Block rule |
| [22b_dnspolicy_domainlist.png](screenshots/22b_dnspolicy_domainlist.png) | DNS security policy domain list |
| [22c_dnspolicy_vnetlinks.png](screenshots/22c_dnspolicy_vnetlinks.png) | DNS security policy linked to the hub VNet |
| [23_law_dns_blocks.png](screenshots/23_law_dns_blocks.png) | Log Analytics DNS security policy Deny rows |
| [24_law_fw_app_deny.png](screenshots/24_law_fw_app_deny.png) | Log Analytics firewall application rule Deny rows |
| [25_law_fw_dns.png](screenshots/25_law_fw_dns.png) | Log Analytics firewall DNS proxy queries |
| [26_law_ai_requests.png](screenshots/26_law_ai_requests.png) | Log Analytics AI request logs |
| [27_policy_compliance.png](screenshots/27_policy_compliance.png) | Policy compliance for the three A1 assignments and the Defender for Cloud default initiative |
| [28_app_networking.png](screenshots/28_app_networking.png) | App Service networking |

## 17. Validation performed on this package

- All JSON files parse with `python3 -m json.tool`, and `app/app.py` parses with Python.
- `bicep build` compiles `iac/bicep/main.bicep`. Three linter warnings remain because the Entra ID sign-in host name `login.microsoftonline.com` is written explicitly.
- The ARM template in `iac/arm/` is compiled from that Bicep.
- `rebuild.sh` passes `bash -n`.
- The Azure CLI and Terraform were not available on the machine that prepared this package, so `az deployment group validate` and `terraform validate` were not re-run here. The lab notes record that both templates validated before the lab was torn down.
- The lab resource-name suffix, the test machine's public IP addresses, and account details were replaced or masked.

## 18. Sources

- Lab evidence from the A1 live lab, December 31, 2026, in [`docs/`](docs/).
- Microsoft Learn: Set up Microsoft Foundry resources; Upgrade Azure OpenAI to Microsoft Foundry; Role-based access control for Microsoft Foundry; Endpoints for Microsoft Foundry Models; Disable local authentication; Configure virtual networks for Foundry Tools (trusted services); Private endpoint DNS zone values; App Service managed identity; App Service VNet integration routing; Azure Firewall change SKU and DNS settings; Azure DNS security policy.
- MITRE ATLAS (atlas.mitre.org) and MITRE ATT&CK (attack.mitre.org).
- PyMilvus 3.0.6 security advisory.

---

Video: [BastionTrust on YouTube](https://www.youtube.com/@BastionTrust) | LinkedIn: [Bastion Trust](https://www.linkedin.com/company/bastion-trust/)
