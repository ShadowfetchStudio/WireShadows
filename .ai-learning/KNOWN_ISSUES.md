# Known issues (verified in code, not yet fixed)

The ranked list with fix ideas is in [IMPROVEMENT_BACKLOG](IMPROVEMENT_BACKLOG.md). Open release checks are listed in [VALIDATION → Remaining checks](../docs/VALIDATION.md#remaining-checks).

Fixed in 1.6.0 (each with a regression test in `tests/test_integrity.py`): the `FreshnessStore.markBatch` unchecked steps and COMMIT, the `seen.sqlite` open on the main actor, NUL truncation in SQLite text binds, the missing bridge `Host` check, and the write lock taken by `library()`/`editorial()`.

- **Redirect compatibility** needs live validation. Build 9 replaced the separate redirect DNS lookup with socket checks on the public redirect leg. Test real publisher chains, proxy-only environments and IPv6-only connections before broad distribution.
- **Keychain reads run on the main actor** when agents are enabled (`SettingsStore.readCredential`, used by `HermesClient` request building and `NewsEngine.agentIdentity`). Agents are off by default, so a normal launch does not hit this.
- **`source-health.sqlite` uses the rollback journal**, not WAL. Each call opens a short connection with `BEGIN IMMEDIATE` and a 5 s busy timeout, so a long refresh can briefly block the Sources sheet. Switching needs the recovery helpers checked for `-wal` files first.
- **Resident memory after launch is noisy** (80–170 MiB across runs of the same build on a loaded machine). The 1.6.0 median was about 17 MiB higher than 1.5.0 on the seeded library; not yet attributed.
