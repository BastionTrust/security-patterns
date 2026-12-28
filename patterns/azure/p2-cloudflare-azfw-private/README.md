# Pattern P2: Cloudflare Free, Azure Firewall Basic, Private Endpoint, and App Service origin mTLS


**Series:** Web Applications Exposed to the Internet, Episode 3

- LinkedIn: [Bastion Trust](https://www.linkedin.com/company/bastion-trust/)
- Repository: [BastionTrust/security-patterns](https://github.com/BastionTrust/security-patterns)

This page is the field-by-field build guide for the verified Pattern P2 live lab. It records each portal and dashboard field, the options that field offers, the option selected in the lab, and why.

![Pattern P2 live lab architecture: client browser to Cloudflare Free edge, through Azure Firewall Basic DNAT restricted to Cloudflare IPv4 ranges, to the App Service Private Endpoint with origin mTLS, plus Log Analytics, Azure Policy, and Defender for Cloud CSPM](p2_live_lab_architecture.png)

*Actual architecture of the Pattern P2 live lab, verified on December 28, 2026.*

| Folder or file | What it contains |
| --- | --- |
| [\`p2_live_lab_architecture.png\`](p2_live_lab_architecture.png) | Architecture diagram of the live lab |
| [\`p2_backend_architecture.png\`](p2_backend_architecture.png) | Production backend path design (not deployed in the live lab) |
| [\`screenshots/\`](screenshots/) | 15 masked Cloudflare dashboard and Azure Portal screenshots |
| [\`iac/arm/\`](iac/arm/) | Sanitized ARM export of the live lab |
| [\`iac/bicep/\`](iac/bicep/) | Parameterized Bicep template and parameters |
| [\`iac/terraform/\`](iac/terraform/) | Parameterized Terraform using the \`azurerm\` provider |
| [\`iac/policies/\`](iac/policies/) | Azure Policy definitions and the Defender for Cloud CSPM mapping |

## Production backend path (not deployed in the minimal inbound lab)

![Pattern P2 production backend path: App Service outbound Regional VNet Integration, managed identity token from Microsoft Entra ID, Private Endpoints and Private Link to Azure Key Vault and Azure SQL Database, and outbound egress through Azure Firewall Basic](p2_backend_architecture.png)

*Production backend path design. These backend resources were not deployed in the live lab.*

The live lab proves the inbound path only. It has no Regional VNet Integration, no Key Vault, no Azure SQL Database, no backend Private Endpoints, no backend Private DNS zones, and no 0.0.0.0/0 route table. The diagram above shows how the same pattern extends when the app must reach a secret, a database, or an outside API.

- **Direction matters.** A Private Endpoint brings traffic into a service. Regional VNet Integration sends outbound traffic from App Service into a delegated subnet, here `snet-app-integration` (`10.20.5.0/24`), with `vnetRouteAllEnabled: true` so all outbound traffic follows the virtual network routes.
- **Hop 1, identity.** The app's system-assigned managed identity requests a short-lived OAuth 2.0 access token (a JWT) from Microsoft Entra ID. The app stores no secret or password for Key Vault or SQL.
- **Hop 2, outbound into the virtual network.** Outbound calls from the app leave through VNet Integration into `snet-app-integration`.
- **Hop 3, private PaaS access.** The Private DNS zones `privatelink.vaultcore.azure.net` and `privatelink.database.windows.net` resolve Key Vault and SQL to the private IPs of `pe-kv` and `pe-sql` in `snet-private-endpoints`. Traffic crosses Private Link to Key Vault and Azure SQL Database, both with `publicNetworkAccess: Disabled`. Each service authorizes the call with the Entra ID token.
- **Hop 4, controlled egress.** A user defined route sends `0.0.0.0/0` to the Azure Firewall private IP. Application rules allow only approved FQDNs for HTTPS, matched on the TLS SNI. Threat intelligence on the Basic SKU is alert only.
- **Blocked paths.** The firewall drops calls to unapproved outbound FQDNs. Direct internet calls to Key Vault or SQL are refused, because public network access is disabled on both.
- **Governance (design recommendations, not lab results).** Send firewall egress logs and Key Vault and SQL audit logs to Log Analytics. Use Azure Policy to deny public network access on SQL and Key Vault and to require VNet Integration on App Service. Use Defender for Cloud CSPM database and Key Vault posture checks to detect drift.

This guide records the live Pattern P2 lab built on December 28, 2026. Every setting below is the value that was actually deployed or captured in the lab screenshots, unless a line says it is a production recommendation.

Lab hostname: `p2lab.bastiontrust.com`
Resource group: `rg-bt-p2-lab`
Region: resources in East US. The resource group metadata location is East US 2, because East US 2 had a Linux B1 quota of 0.

## 1. Real-world use cases, and why an architect chooses Pattern P2

Pattern P2 puts Cloudflare in front of an Azure web app, and then makes sure nobody can skip Cloudflare.

Typical use cases:

- A public website or API that already uses Cloudflare for DNS, CDN, and WAF, and whose origin is an Azure App Service app.
- A team that wants the origin to reject any request that did not come through Cloudflare, including requests that know the App Service default hostname or the firewall public IP.
- A design review where the requirement is "the WAF is mandatory", not "the WAF is present if the caller chooses to use it".
- A low-cost lab or small production site that can use Cloudflare Free custom WAF rules and Azure Firewall Basic, rather than a premium WAF or a premium firewall SKU.

Why an architect chooses this pattern:

- Cloudflare terminates the visitor TLS session and inspects the HTTP request. That is where the custom WAF rule blocks attack paths and SQL injection strings.
- Azure Firewall Basic is the only public entry into Azure. Its DNAT rule forwards TCP 443 only when the source address is in the Cloudflare IPv4 IP group.
- The App Service public endpoint is disabled. The app is reachable only through a Private Endpoint inside the virtual network.
- Cloudflare Authenticated Origin Pulls presents a client certificate on the connection to the origin. App Service requires a client certificate, and the application checks that the forwarded certificate matches the pinned SHA-256 of the expected certificate and is within its validity dates. The application does not perform full X.509 CA chain verification. A caller who reaches the private endpoint without that certificate is rejected.

The result is three independent checks: source address at the firewall, private-only origin, and client certificate at the app.

## 2. Components, in plain English

Read this section before the configuration steps. Each item says what it is, what it does, and why the pattern needs it.

**DNS.** DNS is the phone book of the internet. It turns a name such as `p2lab.bastiontrust.com` into an address. In this pattern, public DNS must send visitors to Cloudflare, not straight to Azure.

**Cloudflare zone.** A zone is one domain managed in Cloudflare, here `bastiontrust.com`. The lab zone is on the Free plan.

**Proxied DNS record.** An A record maps a name to an IPv4 address. When the record is Proxied, Cloudflare answers public DNS with its own addresses and receives the visitor's request. The address stored in the record is the origin that Cloudflare connects to. When the record is DNS only, Cloudflare publishes the stored address and does not proxy the traffic.

**Cloudflare encryption mode.** This setting controls whether Cloudflare encrypts the connection from Cloudflare to the origin, and whether it checks the origin certificate. Full (strict) encrypts that connection and accepts only a certificate issued by Cloudflare or by a publicly trusted certificate authority.

**Cloudflare Origin CA certificate.** This is a free TLS certificate issued by Cloudflare for your origin. Browsers do not trust it. Cloudflare does trust it when the encryption mode is Full (strict). It is installed on the origin so the Cloudflare-to-origin connection is encrypted.

**Authenticated Origin Pulls (AOP).** AOP makes Cloudflare present a TLS client certificate when it connects to the origin. The origin can then tell a Cloudflare connection from any other connection. Global AOP uses a certificate shared by Cloudflare customers. Zone-level AOP uses a certificate you upload for the zone. Per-hostname AOP associates an uploaded certificate with one hostname, and it takes precedence over the zone-level certificate.

**Mutual TLS (mTLS).** Ordinary TLS proves the server's identity to the client. Mutual TLS also asks the client to prove its identity with a certificate. In this pattern the "client" on the origin connection is Cloudflare.

**Cloudflare custom WAF rule.** A Web Application Firewall inspects HTTP requests and can block them before they reach the origin. A custom rule is an expression you write, plus an action such as Block.

**Azure resource group.** A resource group is a folder for Azure resources that are deployed, managed, and deleted together.

**Virtual network and subnets.** A virtual network is a private network in Azure. Subnets divide it. This lab uses `10.20.0.0/16` with four subnets.

**Azure Firewall Basic.** Azure Firewall is a managed network firewall. Basic is the lower-cost SKU. It filters traffic by address, port, and protocol. It does not terminate inbound TLS, so the TLS session, including the client certificate, passes through to the app.

**AzureFirewallSubnet and AzureFirewallManagementSubnet.** Basic always has a management network interface. It therefore needs both `AzureFirewallSubnet` and `AzureFirewallManagementSubnet`, each at least /26, and a separate management public IP.

**Public IP.** A public IP is an internet address attached to an Azure resource. Azure Firewall requires Standard SKU static public IPs.

**IP group.** An IP group is a named list of IP addresses and prefixes. A firewall rule can use the group as its source, so the Cloudflare ranges are maintained in one place.

**Firewall policy and DNAT.** A firewall policy holds the rules. DNAT means destination network address translation. A DNAT rule receives traffic on the firewall public IP and forwards it to a private IP and port. Here, TCP 443 on the firewall public IP is forwarded to the Private Endpoint at `10.20.3.4:443`.

**SNAT.** SNAT means source network address translation. Azure Firewall changes the source address of inbound DNAT traffic to a firewall private IP. The Private Endpoint therefore sees the firewall, and its reply goes back to the firewall.

**App Service.** App Service is the Azure platform that hosts the web app. The lab app is Linux, Python 3.12, on a Basic B1 plan.

**Private Endpoint.** A Private Endpoint is a network interface with a private IP in your subnet, mapped to one Azure service. Traffic to that private IP reaches the app over the Microsoft network. It is the private door into the app.

**Public network access.** This App Service setting controls whether the public `azurewebsites.net` endpoint accepts traffic. Disabled closes that public door.

**Private DNS zone.** `privatelink.azurewebsites.net` lets names inside the virtual network resolve to the Private Endpoint IP. The firewall DNAT rule targets the Private Endpoint IP directly, so the inbound path does not depend on this zone. The zone is still useful for clients inside the virtual network.

**Client certificate mode.** App Service can ignore client certificates, request them, or require them. Required means a request without a client certificate is rejected by the platform.

**Log Analytics.** A Log Analytics workspace stores logs so you can query them. The firewall diagnostic setting sends firewall logs here, which is how the lab proved that non-Cloudflare sources were denied.

**Azure Policy.** Azure Policy checks resource settings. A Deny assignment blocks a create or update that violates the rule. It is a preventive control.

**Microsoft Defender for Cloud CSPM.** Cloud Security Posture Management reviews deployed resources and raises recommendations. It is a detective control. It finds drift after the fact. It does not replace Deny policies.

## 3. Lab inventory

| Resource | Name | Lab value |
| --- | --- | --- |
| Resource group | rg-bt-p2-lab | Metadata location East US 2. Resources in East US |
| Virtual network | vnet-bt-p2-lab | 10.20.0.0/16 |
| Firewall subnet | AzureFirewallSubnet | 10.20.1.0/26 |
| Firewall management subnet | AzureFirewallManagementSubnet | 10.20.2.0/26 |
| Private Endpoint subnet | snet-private-endpoints | 10.20.3.0/24 |
| Test client subnet | snet-test-client | 10.20.4.0/24 |
| Firewall data public IP | pip-azfw-data | 20.84.54.238, Standard, Static |
| Firewall management public IP | pip-azfw-mgmt | 168.61.33.33, Standard, Static |
| IP group | ipg-cloudflare-ipv4 | 15 Cloudflare IPv4 prefixes |
| Firewall policy | afwp-bt-p2-lab | Basic |
| Firewall | afw-bt-p2-lab | Basic |
| Log Analytics | law-bt-p2-lab | Diagnostic destination |
| App Service plan | asp-bt-p2-lab | Linux B1 |
| Web app | app-bt-p2-lab-mvzv | Python 3.12 |
| Private Endpoint | pe-app-bt-p2-lab | 10.20.3.4, target subresource sites, Approved |
| Private DNS zone | privatelink.azurewebsites.net | Linked to the lab virtual network |

## 4. Build order

1. Create the resource group, Log Analytics workspace, virtual network, and subnets.
2. Create the two Standard static public IPs, the Cloudflare IP group, the Basic firewall policy, and the Basic firewall.
3. Create the App Service plan and web app, deploy the sample app, and upload the Origin CA certificate.
4. Add the Private Endpoint, disable public network access, and set client certificate mode to Required.
5. Add the custom domain and the SNI TLS binding.
6. Create the DNAT rule from the Cloudflare IP group to the Private Endpoint.
7. In Cloudflare, create the DNS records, set Full (strict), enable Authenticated Origin Pulls, and create the custom WAF rule.
8. Turn on diagnostic settings, assign the four Deny policies, and run the five proof tests.

## 5. Azure Portal, field by field

### 5.1 Resource group

Screenshot: `screenshots/az_01_rg_overview.png`

![Resource group rg-bt-p2-lab overview](screenshots/az_01_rg_overview.png)

| Field | Available options | Selected | Why |
| --- | --- | --- | --- |
| Subscription | Subscriptions available to the signed-in account | BastionTrust-Lab | Lab subscription. The subscription ID is masked in the screenshot |
| Resource group name | Free text | rg-bt-p2-lab | Keeps the lab resources together for teardown |
| Region | Azure regions | East US 2 for the resource group metadata | Resources themselves were placed in East US because East US 2 Linux B1 quota was 0 |

The overview lists the firewall, firewall policy, web app, plan, IP group, Log Analytics workspace, Private Endpoint, Private Endpoint network interface, and data public IP.

### 5.2 Virtual network and subnets

| Field | Available options | Selected | Why |
| --- | --- | --- | --- |
| Virtual network name | Free text | vnet-bt-p2-lab | Lab network |
| Address space | Private IPv4 CIDR | 10.20.0.0/16 | Leaves room for the four subnets |
| AzureFirewallSubnet | Name must be exactly AzureFirewallSubnet. Minimum /26 | 10.20.1.0/26 | Required data-path subnet for Azure Firewall |
| AzureFirewallManagementSubnet | Name must be exactly AzureFirewallManagementSubnet. Minimum /26 | 10.20.2.0/26 | Required by Azure Firewall Basic for the management NIC |
| snet-private-endpoints | Free text | 10.20.3.0/24 | Holds the App Service Private Endpoint |
| snet-test-client | Free text | 10.20.4.0/24 | Holds the in-VNet test client used for the direct origin mTLS checks |

### 5.3 Public IP addresses

| Field | Available options | Selected | Why |
| --- | --- | --- | --- |
| SKU | Basic, Standard | Standard | Azure Firewall does not support Basic SKU public IPs |
| Tier | Regional, Global | Regional | Firewall public IPs are regional |
| IP assignment | Dynamic, Static | Static | Azure Firewall requires a static public IP |
| IP version | IPv4, IPv6 | IPv4 | The DNAT listener is IPv4 |
| Names | Free text | pip-azfw-data and pip-azfw-mgmt | Basic needs one data-path public IP and one management public IP |

### 5.4 IP group ipg-cloudflare-ipv4

Screenshot: `screenshots/az_03_afw_ip_group.png`

![Cloudflare IPv4 prefixes in IP group ipg-cloudflare-ipv4](screenshots/az_03_afw_ip_group.png)

| Field | Available options | Selected | Why |
| --- | --- | --- | --- |
| Name | Free text | ipg-cloudflare-ipv4 | Source of the DNAT rule |
| IP addresses | IPv4 addresses, ranges, or CIDR prefixes | The 15 Cloudflare IPv4 prefixes below | Only Cloudflare sources may be forwarded |

The IP Addresses blade shows Total: 15, and each prefix has Validation Status Valid. Page 1 shows:

- 173.245.48.0/20
- 103.21.244.0/22
- 103.22.200.0/22
- 103.31.4.0/22
- 141.101.64.0/18
- 108.162.192.0/18
- 190.93.240.0/20
- 188.114.96.0/20
- 197.234.240.0/22
- 198.41.128.0/17

The remaining five prefixes are on page 2 of the same blade, and are recorded in `iac/terraform/variables.tf`:

- 162.158.0.0/15
- 104.16.0.0/13
- 104.24.0.0/14
- 172.64.0.0/13
- 131.0.72.0/22

Refresh this list from Cloudflare's published IPv4 list (https://www.cloudflare.com/ips-v4) before a production deployment.

### 5.5 Firewall policy and firewall

| Field | Available options | Selected | Why |
| --- | --- | --- | --- |
| Policy name | Free text | afwp-bt-p2-lab | Holds the DNAT rule |
| Policy tier | Standard, Premium, Basic | Basic | Matches the Basic firewall. Basic policies support DNAT and network rules |
| Firewall name | Free text | afw-bt-p2-lab | Lab firewall |
| Firewall SKU | Standard, Premium, Basic | Basic | Enough for public-IP DNAT, and lower cost for a lab |
| Firewall management | Enabled for Basic | Management subnet and pip-azfw-mgmt | Basic always uses a management NIC |
| DNS proxy | On or off, not available on Basic | Off | Not required. DNAT targets the Private Endpoint IP |
| Threat intelligence | Off, Alert, Alert and deny. Basic is alert-only | Left at the Basic default | Not a control in this pattern |
| Forced tunneling | On or off | Off | DNAT is not supported with forced tunneling |

### 5.6 DNAT rule

Screenshot: `screenshots/az_02_afw_dnat_rule.png`

![DNAT rule from ipg-cloudflare-ipv4 to the Private Endpoint 10.20.3.4](screenshots/az_02_afw_dnat_rule.png)

Policy `afwp-bt-p2-lab`, Rules, DNAT rules.

| Field | Available options | Selected | Why |
| --- | --- | --- | --- |
| Rule collection group | DefaultDnatRuleCollectionGroup, or another group | DefaultDnatRuleCollectionGroup, priority 100 | Default DNAT group on the policy |
| Rule collection | Free text, with a priority | dnat-cloudflare-to-pe, priority 100 | Groups the Cloudflare DNAT rule |
| Rule name | Free text | dnat-cloudflare-https-to-pe | Names the HTTPS forward |
| Source type | IP address, IP group | IP group ipg-cloudflare-ipv4 | Only Cloudflare IPv4 sources match |
| Source | Addresses or groups | ipg-cloudflare-ipv4 | Same reason |
| Protocol | TCP, UDP, Any, TCP and UDP | TCP | HTTPS is TCP |
| Destination ports | Port or port range | 443 | HTTPS |
| Destination type | IP address | IP address | The firewall data public IP |
| Destination | Firewall public IP | 20.84.54.238 | Public listener |
| Translated address | IP address or FQDN | 10.20.3.4 | Private Endpoint IP of the web app |
| Translated port | Port | 443 | Forward HTTPS unchanged |
| Action | DNAT | DNAT | Shown in the Action column |

### 5.7 App Service plan and web app

| Field | Available options | Selected | Why |
| --- | --- | --- | --- |
| Plan name | Free text | asp-bt-p2-lab | Hosts the web app |
| Operating system | Windows, Linux | Linux | Python app |
| Pricing plan | Free, Shared, Basic, Premium, Isolated, and related tiers | Basic B1 | Lowest tier used in this lab that supports the required networking features. B1 is not zone redundant |
| Runtime | Supported language stacks | Python 3.12 | Sample verification app |
| HTTPS Only | On, Off | On | Plain HTTP carries no client certificate |
| Minimum inbound TLS version | 1.0, 1.1, 1.2, 1.3 | 1.2 | Rejects TLS 1.0 and 1.1 |
| Public network access | Enabled, Enabled from selected virtual networks and IP addresses, Disabled | Disabled | Closes the public azurewebsites.net endpoint |

### 5.8 Private Endpoint

Screenshots: `screenshots/az_04_webapp_networking.png`, `screenshots/az_04b_webapp_private_endpoint.png`

![Web app networking: public network access Disabled, Private Endpoint 10.20.3.4](screenshots/az_04_webapp_networking.png)

![Private Endpoint connection Approved](screenshots/az_04b_webapp_private_endpoint.png)

| Field | Available options | Selected | Why |
| --- | --- | --- | --- |
| Private Endpoint name | Free text | pe-app-bt-p2-lab | Private door to the web app |
| Target subresource | sites, for an App Service web app | sites | Connects the endpoint to the web app, including its custom hostname |
| Virtual network | Virtual networks in the subscription | vnet-bt-p2-lab | Lab network |
| Subnet | Subnets in that virtual network | snet-private-endpoints | Dedicated Private Endpoint subnet |
| Private DNS integration | Yes, No | Yes, zone privatelink.azurewebsites.net | Lets VNet clients resolve the app to 10.20.3.4 |
| Connection state | Pending, Approved, Rejected | Approved | The connection is usable |

The Networking blade shows Public network access Disabled, Private endpoints "1 private endpoint", and inbound IPv4 address 10.20.3.4. Virtual network integration is Not configured. This pattern does not send app outbound traffic through the firewall, so VNet integration is not required for the inbound design.

The Private Endpoint connections blade shows connection `pe-app-bt-p2-lab` in state Approved.

### 5.9 Client certificate mode

Screenshot: `screenshots/az_05_webapp_mtls_options.png`

![Client certificate mode options with Required selected](screenshots/az_05_webapp_mtls_options.png)

Web app, Settings, Configuration, General settings.

| Field | Available options | Selected | Why |
| --- | --- | --- | --- |
| Minimum inbound TLS version | 1.0, 1.1, 1.2, 1.3 | 1.2 | Matches the TLS policy |
| Minimum inbound TLS cipher suite | Default and selectable cipher suites | TLS_RSA_WITH_AES_128_CBC_SHA (Default) | Left at the platform default. Not a pattern control |
| End-to-end TLS encryption | Checked, unchecked | Unchecked | This setting is for encryption between the App Service front end and the app worker. It is not origin mTLS |
| Remote debugging | Checked, unchecked | Unchecked | Not needed |
| Client certificate mode | Required, Optional, Optional Interactive User, Ignore | Required | All requests must be authenticated through a client certificate |
| Certificate exclusion paths | Path list | Empty | No path is exempt from the client certificate requirement |

The four client certificate modes, as shown on the blade:

- Required: all requests must be authenticated through a client certificate.
- Optional: clients are prompted for a certificate. If none is provided, the request falls back to another authentication method, and unauthenticated requests are blocked.
- Optional Interactive User: clients are not prompted by default. The request is blocked unless it can be authenticated another way.
- Ignore: no client authentication is required.

App Service forwards the client certificate to the app and does not decide whether that certificate is the Cloudflare certificate. The lab app compares the forwarded certificate SHA-256 with the pinned AOP certificate SHA-256 `FB6C71E5E8AD89664BE3100DD9139F13D8ED2C4D77D2E1114BD0112DEF2A8218`. The lab app also checks that the current time is within the certificate validity period (`notBefore` to `notAfter`). It does not perform full X.509 CA chain verification, so the pinned SHA-256 is the identity check: any certificate whose SHA-256 differs from the pinned value is rejected, whatever CA signed it.

### 5.10 Custom domain and TLS binding

Screenshot: `screenshots/az_06_webapp_custom_domain_tls.png`

![Custom domain p2lab.bastiontrust.com secured with SNI SSL](screenshots/az_06_webapp_custom_domain_tls.png)

| Field | Available options | Selected | Why |
| --- | --- | --- | --- |
| Custom domain | Hostname you own | p2lab.bastiontrust.com | Public name used by visitors |
| Domain validation | TXT record asuid.<subdomain> | asuid.p2lab.bastiontrust.com | Must match the Custom Domain Verification ID shown on the blade |
| Binding type | SNI SSL, IP based SSL | SNI SSL | Standard hostname binding. Does not require a dedicated IP |
| Certificate | Certificates uploaded to the app | Cloudflare Origin CA certificate, thumbprint 69F7BCC57E8409759590E2DDF1FBAD2DE584BB05 | Full (strict) trusts a Cloudflare Origin CA certificate |
| Status | Secured, or not secured | Secured | The hostname has a TLS binding |

The blade also lists the default hostname `app-bt-p2-lab-mvzv.azurewebsites.net` as Secured. That default hostname is not a public entry path, because public network access is Disabled.

## 6. Cloudflare dashboard, field by field

### 6.1 DNS records

Screenshot: `screenshots/cf_01_dns_records.png`

![Cloudflare DNS records for p2lab](screenshots/cf_01_dns_records.png)

DNS, Records, filtered to `p2lab`.

| Field | Available options | Selected | Why |
| --- | --- | --- | --- |
| Type, application record | A, AAAA, CNAME, and the other DNS types offered by Cloudflare | A | Points the hostname at the firewall public IPv4 address |
| Name | Hostname or subdomain | p2lab | Creates p2lab.bastiontrust.com |
| IPv4 address | IPv4 address | 20.84.54.238 | Azure Firewall data public IP, which is the origin Cloudflare connects to |
| Proxy status | Proxied, DNS only | Proxied | Visitors reach Cloudflare, which can apply TLS, AOP, and WAF |
| TTL | Auto, or a fixed TTL | Auto | Default for a proxied record |
| Type, validation record | TXT and the other DNS types | TXT | App Service domain validation |
| Name, validation record | asuid plus the subdomain | asuid.p2lab | App Service looks up this TXT name |
| Content, validation record | The Custom Domain Verification ID | The verification ID from the App Service Custom domains blade | Proves control of the hostname |
| Proxy status, validation record | Proxied, DNS only | DNS only | A TXT validation record is not web traffic |

Public DNS-over-HTTPS later returned Cloudflare proxy addresses 104.21.46.10 and 172.67.222.58 for `p2lab.bastiontrust.com`. That is expected for a proxied record. The 20.84.54.238 value in the dashboard is the origin address, not the address visitors receive.

### 6.2 Encryption mode

Screenshot: `screenshots/cf_02_ssl_tls_modes.png`

![Cloudflare encryption mode options with Full (strict) selected](screenshots/cf_02_ssl_tls_modes.png)

SSL/TLS, Overview, Configure encryption mode.

| Option | What it does | Selected |
| --- | --- | --- |
| Automatic SSL/TLS (recommended) | Cloudflare chooses the most secure mode the origin supports. The blade showed it currently running Full (strict) | No |
| Full (strict) | Encrypts Cloudflare to origin, and validates the origin certificate. Accepts Cloudflare-issued or publicly trusted certificates | Yes |
| Full | Encrypts Cloudflare to origin, but does not validate the origin certificate | No |
| Flexible | Encrypts visitor to Cloudflare only. Cloudflare to origin is not encrypted | No |
| Off (not secure) | No encryption between visitor, Cloudflare, and origin | No |

Full (strict) was selected explicitly so the origin certificate is validated, and so Authenticated Origin Pulls can operate. AOP does not apply when the mode is Off or Flexible.

### 6.3 Origin CA certificate

Screenshot: `screenshots/cf_03_origin_ca.png`

![Cloudflare Origin CA certificate](screenshots/cf_03_origin_ca.png)

SSL/TLS, Origin Server, Origin Certificates.

| Field | Available options | Selected | Why |
| --- | --- | --- | --- |
| Create certificate | Generate a Cloudflare Origin CA certificate | Created | Free origin certificate trusted by Full (strict) |
| Hosts | Hostnames covered by the certificate | *.bastiontrust.com and bastiontrust.com (2 hosts) | Covers p2lab.bastiontrust.com |
| Validity | Cloudflare validity choices, including 15 years | Expires Dec 24, 2041 | Long-lived lab origin certificate |
| Install location | Origin server | Uploaded to the App Service app and bound with SNI SSL | App Service accepted the Origin CA certificate |

### 6.4 Authenticated Origin Pulls

Screenshot: `screenshots/cf_04_aop_per_hostname.png`

![Zone-level and per-hostname Authenticated Origin Pulls](screenshots/cf_04_aop_per_hostname.png)

SSL/TLS, Origin Server, Authenticated Origin Pulls.

| Field | Available options | Selected | Why |
| --- | --- | --- | --- |
| Global | On, Off | Off | Global AOP uses a shared Cloudflare certificate and does not identify this zone |
| Zone-level | On, Off, plus Upload certificate | On. Certificate issuer BastionTrust Lab, expires 2027-12-28, status Active, uploaded 2026-12-28 | Custom client certificate for the zone |
| Per-hostname | Upload certificate and associate it with a hostname | Certificate issuer BastionTrust Lab, expires 2027-12-28, status Active, uploaded 2026-12-28, associated with p2lab.bastiontrust.com | This is the association that made the happy path succeed. See the caveat below |
| Certificate material | Leaf certificate and private key, or a CA certificate | Leaf certificate and its unencrypted private key | Cloudflare rejects a CA root upload for this feature |

### 6.5 Custom WAF rule

Screenshot: `screenshots/cf_05_waf_rule_edit.png`

![Custom WAF rule expression with the Block action options open](screenshots/cf_05_waf_rule_edit.png)

Security, Security rules, custom rule `P2 Lab Block SQLi and WAF Test`.

| Field | Available options | Selected | Why |
| --- | --- | --- | --- |
| Rule name | Free text | P2 Lab Block SQLi and WAF Test | Identifies the lab rule |
| Expression | Rules language expression, up to 4000 characters | See below | Blocks the test path and SQL injection strings in the query |
| Action | Managed Challenge, Block, Non-Interactive Challenge, Skip, Interactive Challenge | Block | Blocks matching requests and stops evaluating later rules |
| Execution order | Position among custom rules | Default position of the only custom rule | No other custom rule competes with it |

Final expression, as shown on the edit screen:

```
(http.request.uri.path eq "/__waf-test") or (lower(http.request.uri.query) contains "union select") or (lower(http.request.uri.query) contains "union%20select") or (lower(http.request.uri.query) contains "union+select")
```

The first version of the rule was:

```
(http.request.uri.path eq "/__waf-test") or (http.request.uri.query contains "union select")
```

That first version blocked `/__waf-test`, but it did not block `q=union%20select%201`. The caveat is in section 7.

### 6.6 Security events

Screenshot: `screenshots/cf_06_waf_events.png`

![Cloudflare security events showing Block actions, client IPs redacted](screenshots/cf_06_waf_events.png)

Security, Analytics, Events, Sampled logs. The captured rows are Block actions from Custom rules, including 2026-12-28 11:56:02 CST and 2026-12-28 11:53:16 CST. Those times are the dashboard clock. They correspond to the 12:56 EST and 12:53 EST proof requests. Client IP addresses in the IP address column are covered by a solid redaction box.

## 7. Live-proven practitioner caveats

**Cloudflare Free: zone-level AOP was enabled, but the origin still required per-hostname AOP.** The zone-level custom client certificate uploaded successfully on the Free zone, and zone-level settings showed enabled. From 12:40:49 EST through 12:44:27 EST, Test 1 still received HTTP 403 from App Service, with body `Error 403 - Forbidden: Client Certificate Required.` Per-hostname AOP was then configured for `p2lab.bastiontrust.com` with the same client certificate. After that association became active, Test 1 returned HTTP 200 and the expected client certificate SHA-256. Zone-level AOP was left enabled. Do not treat a successful zone-level upload as proof that Cloudflare is presenting the client certificate. Prove it with a request that returns the pinned certificate.

**Cloudflare WAF sees the raw query string.** `http.request.uri.query` kept the percent-encoded form. The request `/api/whoami?q=union%20select%201` did not match `contains "union select"`, and the origin returned HTTP 200. The rule was updated to also match `union%20select` and `union+select`, and to compare in lower case. After that change, the percent-encoded request returned HTTP 403 from Cloudflare.

**Azure Firewall Basic needs the management subnet, and inbound DNAT also SNATs.** Basic requires `AzureFirewallManagementSubnet` and a management public IP, in addition to `AzureFirewallSubnet` and the data public IP. Inbound DNAT changes the source address. The happy-path application response recorded `x_forwarded_for` ending in `10.20.1.6`, which is an address in `AzureFirewallSubnet`. The Private Endpoint replies to the firewall, so this inbound path does not need a user-defined route on the Private Endpoint subnet. The original Cloudflare source address is not preserved at the TCP layer. That is acceptable here because the origin identity check is the client certificate.

**The Cloudflare Origin CA certificate worked on Azure App Service.** The Origin CA certificate was uploaded to the web app and bound to `p2lab.bastiontrust.com` as SNI SSL. The Custom domains blade shows Status Secured and certificate thumbprint `69F7BCC57E8409759590E2DDF1FBAD2DE584BB05`. The certificate presented by the Private Endpoint had subject `CN = CloudFlare Origin Certificate` and SHA-256 `4B:0E:6A:BB:64:6C:66:18:FF:29:6A:24:27:E9:C5:96:59:B8:49:17:83:7E:E3:29:E1:E2:FF:CA:3B:77:15:EB`. A publicly trusted fallback certificate was not required in this lab.

**A direct firewall test from a network that intercepts Cloudflare traffic is not valid.** From the workstation, curl aimed at 20.84.54.238 with SNI `p2lab.bastiontrust.com` still received the Cloudflare edge certificate. The valid Test 2 probe was run from a temporary public Azure container whose egress address was not a Cloudflare address.

## 8. Five-test proof matrix

| Test | Request | Expected | Observed | Result |
| --- | --- | --- | --- | --- |
| 1. Happy path | `https://p2lab.bastiontrust.com/api/whoami` pinned to Cloudflare 104.21.46.10 | HTTP 200, app status verified, pinned client certificate | HTTP 200. `status: verified`. `cert_sha256: FB6C71E5E8AD89664BE3100DD9139F13D8ED2C4D77D2E1114BD0112DEF2A8218`. `cf-ray: a712629ee9258572-EWR`. Captured 12:46:34 EST | PASS |
| 2. Direct firewall bypass | `https://p2lab.bastiontrust.com/api/whoami` to 20.84.54.238 from non-Cloudflare egress 9.169.68.205 | Timeout or drop | curl timed out after 10003 milliseconds. Log Analytics recorded `Action: Deny` for TCP from 9.169.68.205 to 20.84.54.238:443 at 2026-12-28 17:51:57 UTC (12:51:57 EST) | PASS |
| 3. Direct origin bypass | `https://app-bt-p2-lab-mvzv.azurewebsites.net/api/whoami` | HTTP 403 Ip Forbidden | HTTP 403 Ip Forbidden, reverified 12:53:16 EST. The SCM hostname also returned HTTP 403 Ip Forbidden after public network access was disabled | PASS |
| 4a. WAF path block | `https://p2lab.bastiontrust.com/__waf-test` through Cloudflare | HTTP 403 from Cloudflare | HTTP 403, block page title `Attention Required! | Cloudflare`, `cf-ray: a7126c70fd284407-EWR`, 12:53:16 EST | PASS |
| 4b. WAF query block | `https://p2lab.bastiontrust.com/api/whoami?q=union%20select%201` through Cloudflare | HTTP 403 from Cloudflare | First attempt: HTTP 200 from the origin, because the query was percent-encoded. After the rule update: HTTP 403, `server: cloudflare`, `cf-ray: a7127075b9844750-DFW`, 12:56:01 EST. Plus-encoded control `q=union+select+1` also returned HTTP 403, `cf-ray: a712707898fba70a-DFW` | PASS after the rule update |
| 5a. No client certificate | Direct request to the Private Endpoint 10.20.3.4 with no client certificate | Rejected | HTTP 403, `Error 403 - Forbidden: Client Certificate Required.` | PASS |
| 5b. Untrusted client certificate | Direct request to 10.20.3.4 with the untrusted client certificate | Rejected by the app | HTTP 403 from the app, reason `untrusted_client_certificate`, received SHA-256 `C8C99057DBAC4EE6977AC5894B917631D652FBEB787D154EB0FAE8446660F6B3` | PASS |
| 5c. Trusted client certificate | Direct request to 10.20.3.4 with the AOP client certificate | HTTP 200 | HTTP 200, status verified, `cert_sha256 FB6C71E5E8AD89664BE3100DD9139F13D8ED2C4D77D2E1114BD0112DEF2A8218`. `cf_ray` is null because this request did not pass through Cloudflare | PASS |

Certificate identifiers:

| Certificate | Identifier |
| --- | --- |
| AOP client certificate presented by Cloudflare | SHA-256 `FB6C71E5E8AD89664BE3100DD9139F13D8ED2C4D77D2E1114BD0112DEF2A8218`. Subject `CN=cloudflare-aop.p2lab.internal` |
| Untrusted client certificate | SHA-256 `C8C99057DBAC4EE6977AC5894B917631D652FBEB787D154EB0FAE8446660F6B3` |
| Origin CA certificate on the Private Endpoint | SHA-256 `4B:0E:6A:BB:64:6C:66:18:FF:29:6A:24:27:E9:C5:96:59:B8:49:17:83:7E:E3:29:E1:E2:FF:CA:3B:77:15:EB` |
| App Service certificate thumbprint on the custom domain | `69F7BCC57E8409759590E2DDF1FBAD2DE584BB05` |
| Cloudflare edge certificate seen by visitors | SHA-256 `8B:E6:B8:35:08:DD:CC:25:8A:7C:9A:2F:DF:DD:8F:6E:F2:19:F0:59:18:C2:2F:07:D2:3B:30:D6:A6:F6:78:A6`. Issuer Let's Encrypt YE2 |

Log Analytics firewall hits:

- DNAT allowed Cloudflare sources. Example: TCP from 104.23.211.88 to 20.84.54.238:443 was DNAT'ed to 10.20.3.4:443 by rule `dnat-cloudflare-https-to-pe` at 2026-12-28 17:40:49 UTC (12:40:49 EST).
- Deny for non-Cloudflare sources, including 149.104.69.115 at 17:27:29 UTC, 4.249.18.26 at 17:51:24 UTC, and 9.169.68.205 at 17:51:57 UTC, all to 20.84.54.238:443.


## 9. Production readiness

### 9.1 Monthly cost drivers

Rates are Azure Retail Prices API pay-as-you-go list prices for East US, retrieved December 28, 2026. Monthly figures use 730 hours.

| Component | Rate | Approximate monthly cost |
| --- | --- | --- |
| Azure Firewall Basic deployment | $0.395/hour | $288.35 |
| Two Standard static public IPs | $0.005/hour each | $7.30 |
| App Service Linux B1 | $0.017/hour | $12.41 |
| Private Endpoint | $0.01/hour | $7.30 |
| Cloudflare Free, Origin CA, AOP | $0 | $0 |
| Firewall data processed | $0.065/GB | Depends on traffic |
| Private Link data processed | $0.01/GB, tiered down to $0.004/GB | Depends on traffic |
| Log Analytics ingestion | $2.30/GB list price observed for Analytics Logs | Depends on log volume |

Fixed compute and address cost is about $315 per month before data processing and log ingestion. The firewall is the dominant cost, and it bills while deployed, including idle time. A 3-hour lab session was estimated at about $1.30 plus small data and log charges.

The private DNS zone price was not retrieved. Do not treat the monthly total as a quote.

### 9.2 High availability and redundancy

- Cloudflare Free proxies through Cloudflare's global edge. The lab did not configure a second origin.
- Microsoft documents that new Azure Firewall deployments should omit explicit zone settings, and that Azure manages zone-redundant backend allocation in regions that support availability zones. The firewall zone property is not proof of that backend placement. This lab did not record a zone-redundancy test.
- App Service Basic B1 is a single-region lab SKU and is not zone redundant. Zone redundancy for App Service requires a supporting plan tier and is a production change, not a lab result.
- The Private Endpoint is regional.
- Multi-region failover was not deployed. A production design would need a second regional origin, health checks, and a traffic steering method. That design was not built or tested here.
- Basic throughput is limited to 250 Mbps. That limit did not affect the lab tests.

### 9.3 Preventive Azure Policy

Four Deny assignments were scoped to `rg-bt-p2-lab`, with enforcement mode Default.

| Assignment | Display name | Definition | Effect |
| --- | --- | --- | --- |
| p2-https-only-deny | P2 lab: App Service HTTPS only | Built-in `a4af4a39-4135-47fb-b175-47fbdf85311d` | Deny |
| p2-public-access-deny | P2 lab: App Service public network access disabled | Built-in `1b5ef780-c53c-4a64-87f3-bb9c8c8094ba` | Deny |
| p2-min-tls-12-deny | P2 lab: App Service minimum TLS 1.2 | Custom `p2-appservice-min-tls-12-deny` | Deny |
| p2-mtls-required-deny | P2 lab: App Service client certificates Required | Custom `p2-appservice-mtls-required-deny` | Deny |

The minimum TLS definition is custom because built-in `f0e6e85b-9b9f-4a4b-b67b-f730d42f1b0b` supports only AuditIfNotExists or Disabled. The client certificate definition is custom because built-in `5c8eef54-2020-4bd6-921c-7470989dee37` supports only Audit or Disabled, and checks only that client certificates are enabled, not that the mode is Required.

The Policy compliance screenshot shows all four P2 assignments as Compliant.

![Policy compliance for the four P2 Deny assignments](screenshots/az_07_policy_compliance.png) The minimum TLS assignment shows resource compliance 100% (0 out of 0), so that row is compliant but had no evaluated resource count in the portal view. The ASC Default assignment is also listed and is Non-compliant. That assignment is the subscription default initiative, not one of the four P2 Deny assignments.

Custom definitions are stored at subscription scope. Deleting the resource group removes the resource-group assignments. It does not delete the two custom definitions.

### 9.4 Detective Microsoft Defender for Cloud CSPM

Foundational CSPM was Standard. Defender assessments returned 0 results for the lab resource group, so no live Healthy or Unhealthy finding is claimed. The recommendation names below come from the assessment metadata catalog.

| Control | Preventive policy | Detective CSPM recommendation |
| --- | --- | --- |
| HTTPS only | Deny, built-in a4af4a39-4135-47fb-b175-47fbdf85311d | 1b351b29-41ca-6df5-946c-c190a56be5fe, Web Application should only be accessible over HTTPS |
| Minimum TLS 1.2 | Deny, custom p2-appservice-min-tls-12-deny | 2a54c352-7ca4-4bae-ad46-47ecd9595bd2, TLS should be updated to the latest version for web apps |
| Public network access disabled | Deny, built-in 1b5ef780-c53c-4a64-87f3-bb9c8c8094ba | No App Service public network access recommendation was present in the metadata catalog. Drift is covered preventively by the Deny assignment |
| Client certificates Required | Deny, custom p2-appservice-mtls-required-deny | d468ae35-b97c-72d0-1f0c-f1797717e10b, App Service apps should have Client Certificates enabled. This checks that client certificates are enabled. It does not separately report mode Required |
| App Service diagnostics | No Deny policy assigned. Diagnostic setting diag-app-bt-p2-lab was configured | 40394a2c-60fb-7cc5-1944-065772e94f05, Diagnostic logs in App Service should be enabled |
| Firewall logging | No Deny policy assigned. diag-afw-bt-p2-lab sends allLogs and AllMetrics to law-bt-p2-lab | No Azure Firewall diagnostic-log recommendation was present in the catalog |

Screenshot `screenshots/az_08_defender_cspm.png` is the Defender for Cloud Environment settings page for the subscription.

![Microsoft Defender for Cloud environment settings](screenshots/az_08_defender_cspm.png)

## 10. Package inventory

### Infrastructure as code

| Path | Contents |
| --- | --- |
| iac/arm/p2-live-lab-sanitized.json | Sanitized ARM export of the live lab |
| iac/bicep/main.bicep | Bicep template for the Azure resources |
| iac/bicep/main.bicepparam | Bicep parameters, including the deployed web app name |
| iac/terraform/main.tf | Terraform resources |
| iac/terraform/variables.tf | Terraform variables, including the 15 Cloudflare IPv4 prefixes |
| iac/terraform/outputs.tf | Terraform outputs |
| iac/terraform/.terraform.lock.hcl | Provider lock file |
| iac/policies/builtin-appservice-https-only.json | Built-in HTTPS-only definition |
| iac/policies/builtin-appservice-public-network-access-disabled.json | Built-in public network access definition |
| iac/policies/builtin-appservice-latest-tls-audit.json | Built-in TLS definition, audit only |
| iac/policies/builtin-appservice-client-certificates-audit.json | Built-in client certificate definition, audit only |
| iac/policies/custom-appservice-min-tls-1-2-deny.json | Custom minimum TLS 1.2 Deny definition |
| iac/policies/custom-appservice-mtls-required-deny.json | Custom client certificate Required Deny definition |
| iac/policies/cspm-ccr-mapping.md | Preventive policy to detective CSPM mapping |

### Masked screenshots

| File | What it shows |
| --- | --- |
| [screenshots/az_01_rg_overview.png](screenshots/az_01_rg_overview.png) | Resource group overview and resource list |
| [screenshots/az_02_afw_dnat_rule.png](screenshots/az_02_afw_dnat_rule.png) | DNAT rule from ipg-cloudflare-ipv4 to 10.20.3.4 |
| [screenshots/az_03_afw_ip_group.png](screenshots/az_03_afw_ip_group.png) | Cloudflare IPv4 prefixes in the IP group |
| [screenshots/az_04_webapp_networking.png](screenshots/az_04_webapp_networking.png) | Public network access Disabled and Private Endpoint address 10.20.3.4 |
| [screenshots/az_04b_webapp_private_endpoint.png](screenshots/az_04b_webapp_private_endpoint.png) | Private Endpoint connection Approved |
| [screenshots/az_05_webapp_mtls_options.png](screenshots/az_05_webapp_mtls_options.png) | Client certificate mode Required and minimum TLS 1.2 |
| [screenshots/az_06_webapp_custom_domain_tls.png](screenshots/az_06_webapp_custom_domain_tls.png) | Custom domain Secured with SNI SSL |
| [screenshots/az_07_policy_compliance.png](screenshots/az_07_policy_compliance.png) | Four P2 Deny assignments |
| [screenshots/az_08_defender_cspm.png](screenshots/az_08_defender_cspm.png) | Defender for Cloud environment settings |
| [screenshots/cf_01_dns_records.png](screenshots/cf_01_dns_records.png) | Proxied A record and DNS-only validation TXT record |
| [screenshots/cf_02_ssl_tls_modes.png](screenshots/cf_02_ssl_tls_modes.png) | Full (strict) encryption mode |
| [screenshots/cf_03_origin_ca.png](screenshots/cf_03_origin_ca.png) | Origin CA certificate for bastiontrust.com |
| [screenshots/cf_04_aop_per_hostname.png](screenshots/cf_04_aop_per_hostname.png) | Zone-level and per-hostname Authenticated Origin Pulls |
| [screenshots/cf_05_waf_rule_edit.png](screenshots/cf_05_waf_rule_edit.png) | Custom WAF rule expression and Block action |
| [screenshots/cf_06_waf_events.png](screenshots/cf_06_waf_events.png) | Security events with Block actions. Client IPs redacted |

### Other lab files

| Path | Contents |
| --- | --- |
| p2_live_lab_architecture.png | Architecture diagram of the live lab |

The raw lab evidence captures and deployment outputs are not included in this published package. The verified results from those captures are recorded in sections 7 and 8.

## 11. Sources

- Cloudflare Authenticated Origin Pulls: https://developers.cloudflare.com/ssl/origin-configuration/authenticated-origin-pull/
- Azure Firewall Basic: https://learn.microsoft.com/en-us/azure/firewall/basic-features
- Azure Firewall DNAT and inbound SNAT: https://learn.microsoft.com/en-us/azure/firewall/firewall-known-issues
- Azure Retail Prices API: https://prices.azure.com/api/retail/prices
- Live lab evidence captured December 28, 2026, summarized in sections 7 and 8.

---

Bastion Trust on LinkedIn: https://www.linkedin.com/company/bastion-trust/
