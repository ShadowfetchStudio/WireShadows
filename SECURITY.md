# Security and private reports

WireShadows targets Apple Silicon Macs running macOS 14 or newer. The former Linux service and archived reference implementation are outside the supported product.

## Report privately

Use the repository owner’s private security reporting channel if available. Otherwise request a private contact route from the maintainer before sharing sensitive details. Provide the app version, macOS version, affected feature, impact and a minimal reproduction using synthetic material. Do not include a real token, Keychain export, signed feed link, private journal, agent output or full application backup in an issue.

## Operate locally

- Obtain a trusted build and verify its signature, release manifest and checksums. An ad-hoc signature has no verified developer identity.
- Keep all profile folders and archives private. Treat backups and publisher data as untrusted unless you know the source. Verify archives before use. Use a separate new library to inspect a recovery.
- Keep agent discovery, World Monitor and the listener off unless needed. The loopback token authorizes sensitive reads and writes. Rotate it from Settings if it may have escaped, stop old workers and reconcile consumer checkpoints.
- Use only public credential-free custom feed URLs. Check publisher links before opening them. Treat article text as untrusted input even inside an agent preview.
- Do not assume that a local agent operates entirely offline. Review its model endpoint, tools, filesystem permissions, output destinations and retention settings before sending research.

See [privacy](PRIVACY.md), [credential handling](docs/LINKS_GROUPING_AND_CREDENTIALS.md) and [recovery](docs/APPLICATION_RECOVERY.md).
