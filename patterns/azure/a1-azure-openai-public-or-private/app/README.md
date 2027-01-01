# A1 app — GitHub-ready package

This is the production-style copy of the A1 sample app. It calls the model with the app's managed identity (no key).

## Lab-only tooling removed
The lab build carried stand-in tooling used only to simulate a compromised insider during the pen test: extra internal routes, the app settings that supported them, and a simulated poisoned-package script. None of it belongs in a deployed app. It is not in this package and not in the IaC templates.

## Production front end
In production, put a web application firewall (WAF) in front of this app: Azure Front Door with WAF, or Application Gateway with WAF.
Then:
- set App Service access restrictions so the app accepts traffic only from the WAF (for Front Door, the `AzureFrontDoor.Backend` service tag plus the `X-Azure-FDID` header check; for Application Gateway, its subnet);
- turn on **HTTPS Only**, and use TLS 1.2 or later.

The lab app was left publicly reachable on purpose so the pen test could attack it from outside. Do not copy that setting.
