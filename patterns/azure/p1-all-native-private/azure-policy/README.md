# 🧭 Azure Policy for Pattern P1

- LinkedIn: [Bastion Trust](https://www.linkedin.com/company/bastion-trust/)

Guardrails that keep a Pattern P1 deployment (All-Native Azure, Private Origin) in its verified state. Every definition and the initiative default to **Audit**, so you can see compliance before enforcing **Deny**.

## Definitions

| File | Checks | Non-compliant when |
|---|---|---|
| [`definitions/deny-webapp-public-network-access.json`](definitions/deny-webapp-public-network-access.json) | `Microsoft.Web/sites` `publicNetworkAccess` | Not `Disabled` (or missing). App Service Environments excluded. |
| [`definitions/deny-webapp-basic-auth-and-ftp.json`](definitions/deny-webapp-basic-auth-and-ftp.json) | SCM/FTP basic publishing credentials, `ftpsState`, `httpsOnly` | Basic authentication allowed, FTPS state not `Disabled`, or HTTPS only not `true` |
| [`definitions/audit-webapp-vnet-route-all.json`](definitions/audit-webapp-vnet-route-all.json) | `vnetRouteAllEnabled` / `outboundVnetRouting` | Route All not enabled |
| [`definitions/deny-keyvault-public-network-access.json`](definitions/deny-keyvault-public-network-access.json) | `Microsoft.KeyVault/vaults` `publicNetworkAccess` | Not `Disabled` (or missing) |
| [`definitions/deny-afd-waf-detection-mode.json`](definitions/deny-afd-waf-detection-mode.json) | Front Door WAF `policySettings.mode` | Not `Prevention` |

> [!IMPORTANT]
> The live lab showed that approving the Front Door Private Link connection left the Web App's public network access **Enabled**. The public network access policy is the guardrail for that gap.

Aliases follow the built-in Azure Policy definitions for the same properties (for example the built-in Web App public network access, FTPS, basic authentication, and Route All policies, and the Front Door WAF mode policy).

## Initiative

[`initiatives/p1-security-baseline-initiative.json`](initiatives/p1-security-baseline-initiative.json) bundles all five definitions. One `effect` parameter (`Audit`, `Deny`, or `Disabled`, default `Audit`) is passed to every member.

Each member references its definition as:

```
<scope>/providers/Microsoft.Authorization/policyDefinitions/<definition-name>
```

Replace `<scope>` with the scope where you created the definitions, for example `/subscriptions/<your-subscription-id>` or `/providers/Microsoft.Management/managementGroups/<your-management-group>`.

## Deploy

```bash
cd azure-policy

# 1. Create the custom definitions (subscription scope shown)
for f in definitions/*.json; do
  az policy definition create \
    --name "$(python3 -c "import json,sys;print(json.load(open('$f'))['name'])")" \
    --rules "$f" \
    --mode Indexed
done

# 2. Point the initiative at those definitions
SUB=$(az account show --query id -o tsv)
sed "s#<scope>#/subscriptions/$SUB#g" initiatives/p1-security-baseline-initiative.json > /tmp/p1-initiative.json

az policy set-definition create \
  --name bt-p1-security-baseline \
  --definitions /tmp/p1-initiative.json

# 3a. Assign in Audit mode (default) to review compliance first
az policy assignment create \
  --name p1-baseline-audit \
  --policy-set-definition bt-p1-security-baseline \
  --params '{ "effect": { "value": "Audit" } }'

# 3b. Later, enforce with Deny
az policy assignment create \
  --name p1-baseline-deny \
  --policy-set-definition bt-p1-security-baseline \
  --params '{ "effect": { "value": "Deny" } }'
```


## Audit vs Deny

| Mode | Behavior | Use when |
|---|---|---|
| **Audit** (default) | Marks non-compliant resources; nothing is blocked | Rollout, brownfield subscriptions, first compliance review |
| **Deny** | Blocks non-compliant create and update requests | After Audit shows only expected exceptions |
| **Disabled** | Policy not evaluated | Temporary exemption through the initiative parameter |

Deny does not change existing resources. Remediate those separately, and use exemptions for approved exceptions.

## Known limits

- Basic publishing credentials are child resources named `scm` and `ftp`. This definition evaluates those child resources when they are created or updated. Apps where the child resources were never created are better covered by the built-in definitions that disable local authentication for FTP and SCM deployments, which use `auditIfNotExists`.
- The Route All definition follows the built-in logic: it checks `vnetRouteAllEnabled` for API versions before 2024-11-01, and for later versions it is compliant if either `outboundVnetRouting.applicationTraffic` or `outboundVnetRouting.allTraffic` is true.
