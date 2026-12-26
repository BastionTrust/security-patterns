# BastionTrust

**Open-source collaborative platform for enterprise security architecture patterns, live-verified cloud checklists, and Architecture Review Board (ARB) review templates.**

Every pattern here is walked through on the live cloud portal, checked against the vendor's primary documentation, and written so a team can drop the checklist straight into a pull request or a Jira ticket.

- YouTube: [@BastionTrust](https://www.youtube.com/@BastionTrust)
- Channel intro: [Welcome to BastionTrust | Practical End-to-End Cloud Security Architecture Patterns](https://youtu.be/nRkjm2dTP3k)
- Website: [www.bastiontrust.com](https://www.bastiontrust.com)

## Pattern catalog

Series: **Web Applications Exposed to the Internet**

| Episode | Pattern | Cloud | Status | Watch | Guide |
|---|---|---|---|---|---|
| 1 | Azure Web Apps & Function Apps security basics: every networking setting explained | Azure App Service | **Live** | [Episode 1](https://youtu.be/e_XXlaKNeoA) | [Reference guide & ARB checklist](patterns/azure/app-service-networking-basics/README.md) |
| 2 | All-native Azure pattern: Front Door WAF, hub firewall & private endpoints | Azure | Upcoming | — | — |
| 3 | Commercial WAF & next-generation firewall pattern (Imperva + NGFW) | Azure + Commercial | Upcoming | — | — |

Want a different pattern next? [Request an episode](https://github.com/BastionTrust/security-patterns/issues/new?template=request-episode.yml).

## How to contribute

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
