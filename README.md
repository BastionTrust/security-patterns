<p align="center">
  <img src="assets/bastiontrust_github_banner.png" alt="BastionTrust: Open-Source Enterprise Security Architecture Patterns" width="100%">
</p>

<p align="center">
  <a href="https://www.youtube.com/@BastionTrust"><img src="https://img.shields.io/badge/YouTube-@BastionTrust-FF0000?style=for-the-badge&logo=youtube&logoColor=white" alt="YouTube @BastionTrust"></a>
  <a href="https://www.linkedin.com/company/bastion-trust/"><img src="https://img.shields.io/badge/LinkedIn-Bastion%20Trust-0A66C2?style=for-the-badge&logo=linkedin&logoColor=white" alt="LinkedIn: Bastion Trust"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-10B981?style=for-the-badge" alt="License: MIT"></a>
  <img src="https://img.shields.io/badge/Cloud-Azure-0078D4?style=for-the-badge&logo=microsoftazure&logoColor=white" alt="Cloud: Azure">
  <img src="https://img.shields.io/badge/Live--Portal-Verified-F59E0B?style=for-the-badge" alt="Live-Portal Verified">
  <a href="https://github.com/BastionTrust/security-patterns/discussions"><img src="https://img.shields.io/badge/Discussions-Open-7C3AED?style=for-the-badge&logo=github&logoColor=white" alt="Discussions Open"></a>
  <a href="CONTRIBUTING.md"><img src="https://img.shields.io/badge/PRs-Welcome-0D9488?style=for-the-badge" alt="PRs Welcome"></a>
</p>

# BastionTrust

**Open-source collaborative platform for enterprise security architecture patterns, live-verified cloud checklists, and Architecture Review Board (ARB) review templates.**

Every pattern here is walked through on the live cloud portal, checked against the vendor's primary documentation, and written so a team can drop the checklist straight into a pull request or a Jira ticket.

- YouTube: [@BastionTrust](https://www.youtube.com/@BastionTrust)
- LinkedIn: [Bastion Trust](https://www.linkedin.com/company/bastion-trust/)
- Channel intro: [Welcome to BastionTrust | Practical End-to-End Cloud Security Architecture Patterns](https://youtu.be/nRkjm2dTP3k)

> [!TIP]
> **Open-source ARB collaboration.** Treat this repository like a shared Architecture Review Board. Propose a pattern, report a live portal default that does not match the wizard, or request the next episode. Reviewers check every claim against the vendor's primary documentation, keep the verification date on portal labels, and reject anything that includes tenant IDs, subscription IDs, account emails, or secrets. Start with the [four technical accuracy rules](CONTRIBUTING.md#technical-accuracy-rules).

## Featured: Episode 1

<p align="center">
  <a href="https://youtu.be/e_XXlaKNeoA"><img src="assets/bastiontrust_ep01_card.png" alt="Watch Episode 1: Azure App Service Security Basics" width="720"></a>
</p>

<p align="center">
  <a href="https://youtu.be/e_XXlaKNeoA"><img src="https://img.shields.io/badge/Watch-Episode%201-FF0000?style=for-the-badge&logo=youtube&logoColor=white" alt="Watch Episode 1"></a>
  <a href="patterns/azure/app-service-networking-basics/README.md"><img src="https://img.shields.io/badge/Open-Reference%20Guide%20%26%20ARB%20Checklist-0078D4?style=for-the-badge" alt="Open the Episode 1 reference guide and ARB checklist"></a>
  <img src="https://img.shields.io/badge/Status-Live-10B981?style=flat-square" alt="Status: Live">
</p>

## Pattern catalog

Series: **Web Applications Exposed to the Internet**

| Episode | Pattern | Cloud | Status | Watch | Guide |
|---|---|---|---|---|---|
| 1 | Azure Web Apps & Function Apps security basics: every networking setting explained | Azure App Service | ![Live](https://img.shields.io/badge/Status-Live-10B981?style=flat-square) | [Episode 1](https://youtu.be/e_XXlaKNeoA) | [Reference guide & ARB checklist](patterns/azure/app-service-networking-basics/README.md) |
| 2 (`P1`) | **Pattern P1:** All-native Azure, Private Origin (Front Door Premium WAF, Private Link, Hub Azure Firewall) | Azure | ![IaC live](https://img.shields.io/badge/IaC-Live-10B981?style=flat-square) ![Episode live](https://img.shields.io/badge/Episode-Live-10B981?style=flat-square) | [Episode 2](https://youtu.be/mKDSJpBrjU0) | [Pattern P1 reference package](patterns/azure/p1-all-native-private/): live-lab diagram, ARM JSON, Bicep, Terraform, Azure Policy, and CSPM rules (live lab verified) |
| 3 (`P2`) | **Pattern P2:** Cloudflare Free WAF, Azure Firewall Basic DNAT restricted to Cloudflare IPv4 ranges, Private Endpoint origin, and App Service origin mTLS | Azure + Cloudflare | ![IaC live](https://img.shields.io/badge/IaC-Live-10B981?style=flat-square) | Not published | [Pattern P2 reference package](patterns/azure/p2-cloudflare-azfw-private/): live-lab diagram, masked portal screenshots, ARM JSON, Bicep, Terraform, Azure Policy, and CSPM mapping (live lab verified) |
| 4 (`P3`) | **Pattern P3:** Third-party WAF and NGFW, Private Origin (Imperva + Palo Alto NGFW → Private Endpoint) | Azure + 3rd Party | ![Upcoming](https://img.shields.io/badge/Status-Upcoming-64748B?style=flat-square) | Not published | Not published |
| 5 (`P4`) | **Pattern P4:** Third-party WAF and NGFW, Locked Public Origin (Imperva IP allowlist + custom header) | Azure + 3rd Party | ![Upcoming](https://img.shields.io/badge/Status-Upcoming-64748B?style=flat-square) | Not published | Not published |
| P6 | **Pattern P6:** Microsoft Teams and M365 Copilot Bot, All-native Azure (Azure Bot Service, Front Door Premium WAF, Private Link, 100% private App Service, Hub Firewall) | Azure | ![IaC live](https://img.shields.io/badge/IaC-Live-10B981?style=flat-square) ![Episode live](https://img.shields.io/badge/Episode-Live-10B981?style=flat-square) | [Pattern P6](https://youtu.be/c1jmjCQ07L8) ([Playlist](https://www.youtube.com/playlist?list=PLFMobo8Bqh48)) | [Pattern P6 reference package](patterns/azure/p6-teams-bot-frontdoor-private/): live-lab diagram, ARM JSON, Bicep, Terraform, Azure Policy, CSPM rules, and IT Helpdesk Bot (live lab verified) |
| A1 | **AI Pattern A1:** Public or Private? How to Lock Down Azure OpenAI Either Way (keyless managed identity, keys off, private endpoint or IP allowlist, hub Azure Firewall egress) | Azure OpenAI on Microsoft Foundry | ![IaC live](https://img.shields.io/badge/IaC-Live-10B981?style=flat-square) | [BastionTrust on YouTube](https://www.youtube.com/@BastionTrust) | [AI Pattern A1 reference package](patterns/azure/a1-azure-openai-public-or-private/): architecture diagram, masked portal screenshots, build guide, lab results, pen test report, 31-path threat model, ARM JSON, Bicep, Terraform, Azure Policy, and CSPM rules (live lab verified) |

Want a different pattern next? [Request an episode](https://github.com/BastionTrust/security-patterns/issues/new?template=request-episode.yml).

## Episode 1 security boundary

Inbound and outbound are separate controls. Locking the public site does not lock the Kudu back door, and a private endpoint only carries traffic coming in.

```mermaid
flowchart LR
  callers["Internet callers"]
  fd["Azure Front Door<br/>WAF"]
  main["Main site<br/>front door"]
  kudu["Advanced tool site<br/>Kudu back door<br/>open by default"]
  pe["Private endpoint<br/>inbound only"]
  app["Web App /<br/>Function App"]
  vnet["VNet integration<br/>outbound only"]
  subnet["Private subnet"]
  fw["Hub firewall<br/>or NAT gateway"]
  paas["Backend PaaS<br/>private endpoints"]

  callers --> main
  callers --> fd
  fd -->|"AzureFrontDoor.Backend + X-Azure-FDID"| main
  callers -.->|"separate door"| kudu
  pe --> app
  main --> app
  kudu --> app
  app --> vnet
  vnet --> subnet
  subnet --> fw
  subnet --> paas

  classDef azure fill:#0078D4,stroke:#38BDF8,color:#ffffff
  classDef front fill:#0EA5E9,stroke:#7DD3FC,color:#082F49
  classDef kudu fill:#B91C1C,stroke:#FCA5A5,color:#ffffff
  classDef priv fill:#047857,stroke:#6EE7B7,color:#ffffff
  classDef fw fill:#B45309,stroke:#FCD34D,color:#ffffff
  classDef callers fill:#1E3A5F,stroke:#94A3B8,color:#ffffff

  class callers callers
  class fd,main front
  class kudu kudu
  class pe,vnet,subnet,paas priv
  class fw fw
  class app azure
```

## Contribute

<p align="center">
  <a href="https://github.com/BastionTrust/security-patterns/issues/new?template=propose-pattern.yml"><img src="https://img.shields.io/badge/Propose%20a%20Pattern-0078D4?style=for-the-badge" alt="Propose a Pattern"></a>
  <a href="https://github.com/BastionTrust/security-patterns/issues/new?template=portal-gotcha.yml"><img src="https://img.shields.io/badge/Report%20a%20Live%20Portal%20Gotcha-F59E0B?style=for-the-badge" alt="Report a Live Portal Gotcha"></a>
  <a href="https://github.com/BastionTrust/security-patterns/issues/new?template=request-episode.yml"><img src="https://img.shields.io/badge/Request%20an%20Episode-7C3AED?style=for-the-badge" alt="Request an Episode"></a>
</p>

| I want to… | Start here |
|---|---|
| Propose an enterprise security architecture pattern | [Propose a Pattern](https://github.com/BastionTrust/security-patterns/issues/new?template=propose-pattern.yml) |
| Report a sneaky portal default or a wizard-vs-reality mismatch | [Report a Live Portal Gotcha](https://github.com/BastionTrust/security-patterns/issues/new?template=portal-gotcha.yml) |
| Vote on or request an upcoming episode | [Request an Episode](https://github.com/BastionTrust/security-patterns/issues/new?template=request-episode.yml) |
| Fix or extend an existing pattern | Open a pull request. See [CONTRIBUTING.md](CONTRIBUTING.md). |

Please read the [four technical accuracy rules](CONTRIBUTING.md#technical-accuracy-rules) before opening a pull request. Never paste tenant IDs, subscription IDs, account emails, hostnames from a real environment, or secrets.

## Repository layout

```
.
├── README.md
├── CONTRIBUTING.md
├── LICENSE
├── assets/
│   ├── bastiontrust_github_banner.png
│   └── bastiontrust_ep01_card.png
├── .github/ISSUE_TEMPLATE/
│   ├── propose-pattern.yml
│   ├── portal-gotcha.yml
│   ├── request-episode.yml
│   └── config.yml
└── patterns/
    └── azure/
        └── app-service-networking-basics/
            └── README.md
```

## License

[MIT](LICENSE) © 2026 Bastion Trust LLC
