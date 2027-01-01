# A1 Standard build — Log Analytics evidence (KQL)

Workspace: law-bt-a1-<sfx> (West US 3). Diagnostic settings confirmed wired:
- Firewall fw-bt-a1 → diag-fw: AZFWApplicationRule, AZFWNetworkRule, AZFWDnsQuery
- DNS policy dnspol-bt-a1 → diag-dnspol: DnsResponse
- AOAI bt-a1-aoai-<sfx> → diag-aoai: Audit, RequestResponse

## KQL used
```kusto
// DNS queries seen by the Standard firewall DNS proxy (should include example.com)
AZFWDnsQuery | where QueryName has 'example' | project TimeGenerated, QueryName, ResponseCode

// Egress denied by application rules (receiver, graph.microsoft.com)
AZFWApplicationRule | where Action == "Deny" | summarize n=count() by Fqdn

// Egress denied by network rules
AZFWNetworkRule | where Action == "Deny" | summarize n=count() by DestinationIp, DestinationPort

// DNS security policy block actions (example.com / exfil.example.com)
DnsResponse | where ResponseCode != 0 or QueryName has 'example' | project TimeGenerated, QueryName, ResponseCode
```

## Result at handoff (2026-12-31 ~19:52 EST)
All four tables returned **0 rows / not yet created**. This is **Log Analytics first-ingestion lag**, not a misconfiguration:
Azure Firewall resource-specific tables (AZFW*) and the DnsResponse table commonly take **20–60+ minutes** to first appear
after the firewall is created and traffic starts. The diagnostic settings are verified present (above), the lab is **left running**,
and traffic was generated repeatedly (DNS block tests, exfil attempts, app calls), so these tables will populate for the portal capture.

**The test OUTCOMES are independently proven by the terminal recordings** (HTTP status codes and DNS resolution results), which do
not depend on log ingestion:
- keyless 200, key 401, outside 403, exfil 000/blocked — recordings/T-*-after-std
- Standard DNS proxy resolves example.com (logged) — recordings/P-dns-standard-proxy
- DNS security policy blocks example.com (no resolution) — recordings/P-dns-security-policy-block
- FQDN filtering: allowed FQDN 400, non-allowed 000 — recordings/P-fqdn-allowed-std

## Update 2026-12-31 20:27 EST — tables now populated
AZFWApplicationRule, AZFWDnsQuery, AzureDiagnostics, AzureMetrics and DNSQueryLogs now return rows (the earlier first-ingestion lag cleared).
- AZFWApplicationRule: Deny for rcv-bt-a1-<sfx>.azurewebsites.net, dummy, dc.services.visualstudio.com; Allow for westus3.login.microsoft.com.
- AzureDiagnostics (classic AOAI): RequestResponse from 10.1.1.254 (the app) including the bypass=None retest at 20:15 and 20:18 EST; Audit ListKey entries and one Vnet entry.
- Foundry resource diagnostics (diag-foundry) had not ingested yet at 20:26 EST.

```kusto
// AI requests by resource (classic vs Foundry) and caller
AzureDiagnostics | where ResourceProvider == "MICROSOFT.COGNITIVESERVICES"
| summarize n=count() by Resource, Category, OperationName, CallerIPAddress
```
Note: DNS security policy logs appear in **DNSQueryLogs** here, not DnsResponse.

DNS security policy blocks are in **DNSQueryLogs** with `ResolverPolicyRuleAction == "Deny"`: 6 rows, including `example.com.` (A and AAAA), `exfil.example.com.` and `d1-masked1234.example.com.`, between 19:45 and 19:49 EST. Use this for the portal capture:

```kusto
DNSQueryLogs | where ResolverPolicyRuleAction == "Deny"
| project TimeGenerated, QueryName, QueryType, ResolverPolicyRuleAction, ResponseCode
| order by TimeGenerated desc
```

## Update 2026-12-31 ~20:40 EST — who made the 8 Audit "ListKey" rows
All 8 `ListKey` Audit rows on `BT-A1-AOAI-<SFX>` (20:00:31–20:04:10 EST) came from the **signed-in lab user account during the portal screenshot capture**, not from the app identity and not from the earlier stolen-key test.
- LAW: `CallerIPAddress`, `Caller_s`, UPN and app-id claim columns are empty; `properties_s` holds the caller's `objectId`, which matches the lab's signed-in CLI user (email and object ID masked).
- Activity log (same timestamps): caller = signed-in user (`idtyp: user`). 6 calls from the **Azure Portal** client (API 2025-07-01-preview) **Failed** with `disableLocalAuth is set to be true`; 2 calls **Succeeded (OK)** on API **2022-10-01**, one from the Azure AI Studio app (20:02:38 EST) and one from Azure OpenAI Studio (20:04:10 EST). Source IPs were the screenshot browser sessions.
- `portal/raw/01_aoai_keys.png` (Keys and Endpoint) was saved at 20:00:49 EST and shows "API key authentication is disabled by your resource owner".
- Open question: whether the two Succeeded calls on the older API version returned key material. The activity log has no response body. Retest later and record status only.

```kusto
AzureDiagnostics
| where Category == "Audit" and OperationName == "ListKey"
| project TimeGenerated, Resource, OperationName, properties_s, CallerIPAddress
| order by TimeGenerated asc
```
