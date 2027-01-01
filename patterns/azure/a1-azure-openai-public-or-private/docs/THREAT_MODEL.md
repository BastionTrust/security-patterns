# A1 Private AI App — Threat Model (attack-path inventory)

Full inventory of the ways an attacker could go after this AI app, mapped to **MITRE ATLAS** (AI) and **MITRE ATT&CK** (enterprise), with what Pattern A1 does about each. ATLAS IDs verified against the ATLAS data repo (atlas.mitre.org); ATT&CK IDs against attack.mitre.org. The machine-readable version for the animated attack map is `threat_paths.json` (each path has a `variant` field: `private`, `public`, or `both`).

**Legend — A1 coverage:** ✅ mitigated · ⚠️ partial · ❌ not mitigated (out of A1 scope).
**Tested in this lab:** the pen-test / proof-test IDs in column *Tested*; "out of scope" items are named for the episode that covers them.

## 1. Key & identity
| Path | ATLAS | ATT&CK | A1 | Control | Tested | Later |
|---|---|---|---|---|---|---|
| Stolen API key reused anywhere (LLMjacking) | AML.T0055, AML.T0012, AML.T0034 | T1552, T1078, T1496 | ✅ | `disableLocalAuth`: no key exists; keys can't even be listed | T3/T4, P1.3 | A1 |
| Theft of the MI token from inside the app | AML.T0055 | T1528 | ⚠️ | Token bound to app; useless externally, can't be exfiltrated; still usable in-process (path C) | P2.1 | A2/A4 |
| Over-privileged RBAC (listKeys / modify) | AML.T0012 | T1098, T1078.004 | ✅ | MI = *Cognitive Services OpenAI User* only; listKeys blocked by disableLocalAuth + no role; ARM egress firewalled | P2.2 | A1 |
| Control-plane admin account compromise | AML.T0012 | T1078.004, T1098 | ❌ | Out of scope — Entra PIM/Conditional Access/MFA | — | identity track |

## 2. Network
| Path | ATLAS | ATT&CK | A1 | Control | Tested | Later |
|---|---|---|---|---|---|---|
| Direct internet access to the model | AML.T0012 | T1190 | ✅ | `publicNetworkAccess=Disabled`; only PE (10.1.2.4) answers; 403 from internet | T3/T5, P1.3 | A1 |
| Alternate Foundry hostnames | — | T1190 | ✅ | Same resource/ACL for all 3 suffixes; none connect; all 3 privatelink zones linked | P1.4 | A1 |
| Network-ACL bypass / trusted-services exception | — | T1562.007 | ✅ | `bypass=null`, no IP/VNet rules on the private build | P1.5 | A1 |

## 3. Exfiltration
| Path | ATLAS | ATT&CK | A1 | Control | Tested | Later |
|---|---|---|---|---|---|---|
| Exfil by direct hostname/IP | AML.T0025 | T1567, T1041 | ✅ | Default-deny firewall; deny logged (AZFWApplicationRule) | T2, P2.3 | A1 |
| Exfil over alt port / HTTP | AML.T0025 | T1571, T1048 | ✅ | Default-deny covers all ports; 8080 blocked | P2.3 | A1 |
| Exfil by DNS tunnelling | AML.T0025 | T1048.001, T1071.004 | ✅ | Firewall **Standard** DNS proxy logs every query (AZFWDnsQuery); **Azure DNS security policy** Block rule denies resolution of listed tunnel domains (blocklist) | P-dns-standard-proxy, P-dns-security-policy-block | A1 (blocklist; arbitrary domains → allowlist / AzureDnsThreatIntel) |
| Exfil via an **allowed** FQDN | AML.T0025 | T1567, T1071.001 | ⚠️ | Standard FQDN filtering limits egress to allow-listed FQDNs (non-allowed **denied**); no TLS/body inspection on Standard, so an allow-listed sink is still abusable | P-fqdn-allowed-std | Premium TLS inspection / A2 DLP |
| Egress over IPv6 | AML.T0025 | T1048 | ✅ | No IPv6 egress; attempt returned 000 | P2.3 | A1 |

## 4. App / platform
| Path | ATLAS | ATT&CK | A1 | Control | Tested | Later |
|---|---|---|---|---|---|---|
| Kudu/SCM command-site abuse | — | T1059, T1190 | ⚠️ | SCM no-auth → 401; AAD Contributor can run commands (expected); recommend access restrictions | P1.6 | A1 rec |
| Basic-auth publishing creds / FTP | — | T1078.004, T1133 | ✅ | scm+ftp basic-auth policies = false (disabled) | P1.6 | A1 |
| Secrets in app settings | AML.T0055 | T1552.001 | ✅ | No key in app settings after-state; only MI token service env vars | T1-after | A1 |
| SSH / in-container execution (compromised app) | — | T1059 | ⚠️ | Runs with MI but network+egress locks constrain it; in-process abuse remains | P2.1-P2.3 | A2/A4 |

## 5. Supply chain
| Path | ATLAS | ATT&CK | A1 | Control | Tested | Later |
|---|---|---|---|---|---|---|
| Malicious/poisoned package (PyMilvus-style cred stealer) | AML.T0010, AML.T0055 | T1195.002 | ⚠️ | A1 blocks the phone-home egress and removes the key it would steal; doesn't stop it running | T2-after | A4 + CI/CD |
| Hijacked MCP server package | AML.T0010 | T1195.002 | ❌ | Out of scope; A4 covers MCP allow-lists + human approval | — | A4 |

## 6. Model level
| Path | ATLAS | ATT&CK | A1 | Control | Tested | Later |
|---|---|---|---|---|---|---|
| Prompt injection (direct) | AML.T0051.000 | — | ❌ | Out of scope. Lab: default content filter caught an overt jailbreak | P2.4 | A3 |
| Prompt injection (indirect/documents) | AML.T0051.001 | — | ❌ | Out of scope; A3 Spotlighting | — | A3 |
| Jailbreak | AML.T0054 | — | ❌ | Out of scope; content filter observed blocking | P2.4 | A3 |
| Sensitive data leakage in responses | AML.T0057, AML.T0056 | — | ❌ | Out of scope; output filtering | — | A3 |
| Model DoS / wallet (cost) abuse | AML.T0029, AML.T0034 | T1496 | ⚠️ | Stolen-key cost path removed; legitimate-caller cost abuse remains | — (no DoS) | A2 |

## 7. Logging / defense evasion & data
| Path | ATLAS | ATT&CK | A1 | Control | Tested | Later |
|---|---|---|---|---|---|---|
| Disable diagnostics / impair logging | — | T1562.008, T1562.001 | ⚠️ | Diagnostics on; app MI can't change them; admin could — recommend locks+alerts | P2.2 | A1 rec |
| Delete logs | — | T1070 | ⚠️ | App MI has no workspace access; admin could — recommend immutable/locked workspace | — | A1 rec |
| Prompt/response logs contain sensitive data | AML.T0057 | T1530 | ⚠️ | RequestResponse logging can capture prompts; treat workspace as sensitive | — | A1 note |
| **DLP / PII content inspection of prompts & responses** | AML.T0057 | — | ❌ | **Not in the A1 lab — covered in A5** (grounding-data protection & content DLP) | — | **A5** |

## 8. Public variant (Phase D)
| Path | ATLAS | ATT&CK | A1 | Control | Tested | Variant |
|---|---|---|---|---|---|---|
| IP-allowlist bypass from a non-allowed network | AML.T0012 | T1190 | ⚠️ | Public variant relies on allowlist+identity; endpoint internet-discoverable; weaker than private | D1-D4 | **public** |

## Summary
A1 **closes** the key-theft, direct-network, and straightforward-exfil paths, and **contains** an over-privileged identity. With **Firewall Standard + DNS proxy + an Azure DNS security policy Block rule**, DNS-tunnel exfil of listed domains is now **blocked** (and all DNS is logged); allowed-FQDN egress is **narrowed** to the allow-list (closing it fully needs Premium TLS inspection). It still **partially** addresses in-app token misuse (hooks for A2/A4), and **explicitly defers** all model-level risks to A3 and DLP/PII content inspection to **A5**. The animated attack map should colour paths by status: closed (green), residual/partial (amber, tagged with the episode), out-of-scope (grey, tagged A3/A4/A5).

---

## Addendum — Foundry resource and portal findings (2026-12-31)

| Path | ATLAS | ATT&CK | A1 | Control | Tested | Status |
|---|---|---|---|---|---|---|
| **TP-N4** Trusted-services exception left on by default | — | T1199, T1562.007 | ✅ | Portal shows "Allow Azure services on the trusted services list" **checked** by default even with public access Disabled (API reports `networkAcls: null`). A1 sets **`bypass=None`** on classic and Foundry; app still 200 on both. Supersedes the earlier TP-N3 "closed" reading. | F14 | closed (trusted-service call not exercised) |
| **TP-N5** Foundry alternate hostnames from the internet | — | T1190 | ✅ | pe-foundry + 3 privatelink zones; all three hostnames 403 from internet; private IPs 10.1.2.5/.6/.7 inside | F-outside403-foundry, F-dns-foundry | closed |
| **TP-A5** Lab-only insider tooling shipped to production | — | T1059, T1190 | ✅ | `/internal/exec`, `/internal/miprobe` (LAB_EXEC_TOKEN, 403 without it), `COLLECTOR_URL`, `lab_stealer.py` are lab-only; excluded from production IaC and GitHub package; production uses WAF + access restrictions | F15 | closed for production by exclusion |

Attack-map note: colour TP-N4 green with a "default you didn't know about" callout; TP-A5 grey/lab-only.
