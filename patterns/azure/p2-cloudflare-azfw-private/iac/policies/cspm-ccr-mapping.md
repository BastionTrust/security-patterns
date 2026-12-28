# Pattern P2 preventive policy and detective CSPM mapping

Scope of assignments: resource group `rg-bt-p2-lab` only.

Custom policy definitions are stored at subscription scope. Deleting `rg-bt-p2-lab` removes the resource-group assignments. It does not delete the two custom definitions `p2-appservice-min-tls-12-deny` and `p2-appservice-mtls-required-deny`.

| Control | Preventive Azure Policy | Effect | Detective Microsoft Defender for Cloud CSPM |
| --- | --- | --- | --- |
| HTTPS only | Built-in `a4af4a39-4135-47fb-b175-47fbdf85311d`, App Service apps should only be accessible over HTTPS. Assignment `p2-https-only-deny`. | Deny | Recommendation metadata `1b351b29-41ca-6df5-946c-c190a56be5fe`, Web Application should only be accessible over HTTPS. |
| Minimum TLS 1.2 | Custom `p2-appservice-min-tls-12-deny`. The built-in `f0e6e85b-9b9f-4a4b-b67b-f730d42f1b0b`, App Service apps should use the latest TLS version, supports only AuditIfNotExists and Disabled, so it cannot deny. Assignment `p2-min-tls-12-deny`. | Deny | Recommendation metadata `2a54c352-7ca4-4bae-ad46-47ecd9595bd2`, TLS should be updated to the latest version for web apps. |
| Public network access disabled | Built-in `1b5ef780-c53c-4a64-87f3-bb9c8c8094ba`, App Service apps should disable public network access. Assignment `p2-public-access-deny`. | Deny | No App Service public network access recommendation was present in the live assessment metadata catalog returned by `az security assessment-metadata list`. Drift for this setting is covered preventively by the Deny assignment. |
| Client certificates Required | Custom `p2-appservice-mtls-required-deny`, which checks `clientCertEnabled` and `clientCertMode: Required`. The built-in `5c8eef54-2020-4bd6-921c-7470989dee37` supports only Audit and checks `clientCertEnabled` only. Assignment `p2-mtls-required-deny`. | Deny | Recommendation metadata `d468ae35-b97c-72d0-1f0c-f1797717e10b`, App Service apps should have Client Certificates (Incoming client certificates) enabled. That recommendation checks that client certificates are enabled. It does not separately report `clientCertMode: Required`. |
| Diagnostic settings | Not assigned as a Deny policy in this step. Live diagnostic settings are `diag-afw-bt-p2-lab` and `diag-app-bt-p2-lab`. | None | Recommendation metadata `40394a2c-60fb-7cc5-1944-065772e94f05`, Diagnostic logs in App Service should be enabled. |
| Firewall logging | Not assigned as a Deny policy in this step. Firewall diagnostics send `allLogs` and `AllMetrics` to `law-bt-p2-lab`. | None | No Azure Firewall diagnostic-log recommendation was present in the assessment metadata catalog. `Virtual networks should be protected by Azure Firewall` (`f67fb4ed-d481-44d7-91e5-efadf504f74a`) is a different check and does not verify firewall logging. |

Live `az security assessment list` returned 0 assessment results after Microsoft.Security was registered. The recommendation names above are from the assessment metadata catalog, not from evaluated findings on `rg-bt-p2-lab`.
