# AI Pattern A1 Azure Policy

Azure Policy is the preventive side of A1. In the lab I assigned three built-in policies at resource group scope, all in Audit mode:

| Assignment | Built-in definition | Effect in the lab |
|---|---|---|
| `a1-key-disabled` | Azure AI Services resources should have key access disabled (disable local authentication), `71ef260a-8f18-47b7-abcb-62d0673d94dc` | Audit |
| `a1-net-restrict` | Azure AI Services resources should restrict network access, `037eea7a-bd0a-46c5-9a66-03aea78705d3` | Audit |
| `a1-private-link` | Azure AI Services resources should use Azure Private Link, `d6759c02-b87f-42b7-892e-71b3f471d782` | Audit |

`a1-policy-assignments.json` lists the assignments and the commands used in `rebuild.sh`.

Lab result: all three assignments were Compliant, each 100% (1 of 1), on the classic Azure OpenAI resource. The Microsoft Foundry resource had no policy state yet before the lab was torn down. See [../screenshots/27_policy_compliance.png](../screenshots/27_policy_compliance.png).

Start in Audit, review the results, and then switch to Deny once everything is clean.

Policy does not check the trusted-services exception (`networkAcls.bypass`), and it does not prove that outbound traffic goes through the firewall or that DNS tunneling is blocked. Check those with the live tests in the pen test report.
