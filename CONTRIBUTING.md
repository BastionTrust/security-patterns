# Contributing to BastionTrust

Thanks for helping build a library of enterprise security architecture patterns that practitioners can trust. Contributions come in three forms: issues, pull requests, and episode requests.

## Ways to contribute

- **Propose a pattern** with the [Propose a Pattern](https://github.com/BastionTrust/security-patterns/issues/new?template=propose-pattern.yml) form. Describe the services, the threat model, the reference architecture, and any real-world gotchas.
- **Report a live portal gotcha** with the [Report a Live Portal Gotcha](https://github.com/BastionTrust/security-patterns/issues/new?template=portal-gotcha.yml) form. Example: a creation wizard says a setting is disabled, but the settings page shows it on.
- **Request an episode** with the [Request an Episode](https://github.com/BastionTrust/security-patterns/issues/new?template=request-episode.yml) form.
- **Improve an existing pattern** by opening a pull request against `main`.

## Technical accuracy rules

Every community pull request is reviewed against these four rules.

1. **Verify against primary vendor documentation.** Cite the vendor's own docs (for example Microsoft Learn, AWS documentation, or Google Cloud documentation) for every technical claim, SKU or tier requirement, default, DNS zone, and portal label. Community posts, blogs, and forum threads are useful for spotting candidate gotchas, but a caveat is included only after the primary docs confirm it. If something cannot be confirmed, mark it as unverified.
2. **Note real-world portal defaults and catches, with the date verified.** Record the exact portal label, the value you observed, and the date you observed it (for example, "Verified live, December 26, 2026"). Portal labels and defaults change, so an undated observation cannot be trusted later.
3. **Include developer impact.** Say what the control breaks or changes for developers and pipelines: deployments, log streaming, DNS resolution, CI/CD runners, legacy FTP clients, and similar. A control that silently breaks releases will be bypassed.
4. **Never include raw tenant or subscription IDs, or secrets.** No tenant IDs, subscription IDs, directory names, account emails, real hostnames, connection strings, keys, tokens, or publishing credentials, in text or in screenshots. Mask them before attaching anything.

## How ARB-style peer review works

Reviews follow the same discipline as an Architecture Review Board.

1. **Open an issue or pull request.** New patterns start as an issue so scope and threat model can be agreed before anyone writes the guide.
2. **Reviewers check the evidence.** A reviewer confirms each claim against the cited primary documentation and checks that portal labels, defaults, and gotchas carry a verification date.
3. **Reviewers check developer impact and safety.** The change must explain operational impact and must contain no identifiers or secrets.
4. **Discussion happens in the thread.** Disagreements are resolved with sources, not preference. If the docs conflict, the pattern says so and tells readers to check their own environment.
5. **Merge.** A maintainer merges once the four rules are satisfied. Merged patterns are listed in the [pattern catalog](README.md#pattern-catalog).

## Pattern guide structure

A pattern guide should include:

- Scope, and the date and environment the portal was verified in
- Portal paths, using the exact labels shown in the portal
- Inbound controls, outbound controls, and publishing and transport hardening
- Plan or tier limitations
- Developer impact
- A copy-pasteable ARB sign-off checklist using `- [ ]` checkboxes
- Sources

- LinkedIn: [Bastion Trust](https://www.linkedin.com/company/bastion-trust/)

## License

By contributing, you agree that your contributions are licensed under the [MIT License](LICENSE).
