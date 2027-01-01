# A1 Lab Cost Log

**Subscription:** BastionTrust-Lab  **Region:** West US 3  **Budget alert:** $20
**Build window:** 2026-12-31 ~16:28-18:10 EST (~1 h 40 m, including an East US 2 false start + relocation to West US 3).

Prices are Azure pay-as-you-go (USD), cross-checked against the research brief (Azure Retail Prices API, 2026-12-31). West US 3 list prices match East US 2 for these SKUs.

| Resource | SKU | Unit price | Up-time this session | Est. cost |
|---|---|---|---|---|
| Azure Firewall | **Basic** | $0.395/hr + $0.065/GB | ~26 min (17:44-18:10) | **~$0.17** |
| Public IP x2 (data+mgmt) | Standard static | $0.005/hr each | ~26 min | ~$0.004 |
| Private endpoint | - | $0.01/hr + $0.01/GB | ~1.5 hr | ~$0.02 (partial hrs billed whole) |
| App Service plan | **B1 Linux** | $0.017/hr | ~1.5 hr | ~$0.03 |
| Azure OpenAI gpt-4.1-mini | GlobalStandard | $0.40/1M in, $1.60/1M out | ~40-60 test calls | < $0.02 |
| Log Analytics | pay-go | $2.76/GB ingest | < 0.05 GB | < $0.15 |
| Defender for AI Services | - | NOT enabled (see note) | - | $0.00 |
| **Session total (actual)** | | | | **~$0.35-0.45** |

**Running cost while fully deployed:** ~**$0.44/hour** (firewall dominates: $0.395/hr). An 8-hour build day ≈ **$3.50-4.00**, matching the estimate and well under the $20 budget alert.

**Notes**
- The firewall is the dominant cost; it was deployed last and torn down first, as planned.
- **Defender for AI Services was NOT enabled.** The 30-day free trial is genuinely free, but enabling a Defender plan is a **subscription-scope** change (needs Owner) that affects other resources' billing posture. Left as a documented recommendation rather than flipped on in a shared subscription. See LAB_RESULTS T8.
- No egress data charges of note (all exfil was blocked; test traffic was tiny).


---

## Tonight's rebuild — Firewall **Standard** + DNS security policy (2026-12-31, ~18:53 EST onward)

About $7 extra was approved to run Firewall Standard and prove the DNS-gap fix. Resource suffix `<sfx>`.

| Resource | SKU | Unit price | Notes |
|---|---|---|---|
| Azure Firewall | **Standard** | **$1.25/hr** + $0.016/GB | replaces Basic ($0.395/hr) — **+$0.85/hr** |
| Public IP (data only) | Standard static | $0.005/hr | Standard needs **no** management IP (Basic did) |
| **Azure DNS security policy** | resolver policy | **$0.60 / 1M queries** (when rules configured) | + domain lists **$0.50/mo per 1,000 domains** prorated hourly. Lab has 2 domains → **~$0.0007/hr**. Pennies. |
| App Service plan | B1 Linux | $0.017/hr | unchanged |
| Azure OpenAI gpt-4.1-mini | GlobalStandard | $0.40/1M in, $1.60/1M out | a few test calls, < $0.02 |
| Private endpoint | — | $0.01/hr + $0.01/GB | unchanged |
| Log Analytics | pay-go | $2.76/GB ingest | < $0.15 |

**Running cost while fully deployed (Standard):** ≈ **$1.28–1.30/hour** (firewall dominates at $1.25/hr). 
- Per **8-hour** capture day ≈ **$10.3–10.5**. Per **24 h** ≈ **~$31**. Still under the $20 **daily** posture if kept to working hours; if left 24/7 it exceeds $20/day, so tear down or stop after the portal screenshots.
- The DNS security policy and the single public IP are rounding errors; **the Standard firewall is essentially the entire running cost.**

**What keeps billing if the lab is left up:** Azure Firewall Standard (largest), App Service B1 plan, the private endpoint, the public IP, Log Analytics ingestion/retention, and the DNS security policy (query volume). The AOAI account bills only per token on actual calls.

**Azure DNS security policy limits noted:** policy↔VNet is 1:N (a VNet can link to only one resolver policy at a time); rules are priority 100–65000; a `.` rule applies to all domains (use carefully); Threat Intelligence (`AzureDnsThreatIntel`) is available as a managed domain list. Region West US 3 is supported (verified against the `Microsoft.Network/dnsResolverPolicies` provider locations).
## Foundry addition (2026-12-31, from 20:06 EST)
| Resource | Cost | Notes |
|---|---|---|
| Foundry resource bt-a1-foundry-<sfx> (S0) | no hourly charge | billed per token |
| Project proj-a1 | none | |
| gpt-41-mini on Foundry (GlobalStandard, capacity 10) | $0.40/1M input, $1.60/1M output tokens | a handful of test calls, well under $0.01 |
| Private endpoint pe-foundry | ~$0.01/hr | second PE while both resources run side by side |

Running total while everything stays up for capture: **≈ $1.31/hr** (firewall Standard still dominates). Tear down after portal capture. Both model resources are soft-deleted on deletion; purge them so names can be reused.

## Teardown and final session cost (2026-12-31)

- Firewall Standard `fw-bt-a1` create started 19:11 EST and delete succeeded 20:52:09 EST: about 1 h 41 m × $1.25/hr ≈ **$2.10**.
- App Service B1, two private endpoints, and the firewall public IP ran from about 18:53 to 20:55 EST (about 2 h) ≈ **$0.10**.
- Model tokens, Log Analytics ingestion, and the DNS security policy: **under $0.20**.
- Standard + Foundry rebuild estimate: **about $2.40**.
- Earlier afternoon Basic-firewall session (already logged above): **about $0.35–0.45**.
- **Day total for AI Pattern A1: about $2.75–2.85**, well under the $20 budget alert.
- After teardown nothing from rg-bt-a1-private-ai remains billing. The soft-deleted model accounts were purged.
