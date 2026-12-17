# Known issues (verified in code, not yet fixed)

**[Round 13 · Search and recovery](CRUCIBLE_2026-12-17_R13.md)** · First setup still takes seconds. These are database observations during concurrent tests. UI responsiveness and time to correct a saved search remain open.

**Round 12 · 1.8.1 build 19** · [Review](CRUCIBLE_2026-12-17_R12.md). The first search after a large external edit still takes about three seconds without progress. Writers that poll are not guaranteed a turn between slices. Older backup readers may refuse this schema. Concurrent merge and bulk operations need a longer trial.

**Round 11 · 1.8.1 build 18** · [Review](CRUCIBLE_2026-12-17_R11.md). Large external edits can make the first refresh slow. Older backup readers may refuse this schema. Concurrent merge and bulk operations need a longer trial.

**Round 10 · 1.8.1 build 17** · [Review](CRUCIBLE_2026-12-17_R10.md). The backup tool in build 15 and earlier rejects a library opened by build 16 or later, so a downgrade needs a backup made by the newer app. The one-time rebuild adds about four seconds at 30,000 stories without a progress message. Live refresh before reopening remains open.

**Round 9 · 1.8.1 build 16** · [Review](CRUCIBLE_2026-12-17_R9.md). Existing stale entries predating trigger installation need a rebuild. Older backup validators reject this schema. Live refresh before reopening and cold setup latency remain open.

**Round 8 · 1.8.1 build 15** · [Review](CRUCIBLE_2026-12-17_R8.md). A mismatch requires restoration of the original story. There is no guided repair yet. Stale catalog fields on otherwise valid rows and large-library startup still need tests.

**Round 7 · 1.8.1 build 14** · [Review](CRUCIBLE_2026-12-17_R7.md). Startup cost needs matched measurements. Existing but stale search text, corrupt source records and interrupted migrations need separate recovery trials.

**Round 6 · 1.8.1 build 13** · [Review](CRUCIBLE_2026-12-17_R6.md). Cold setup took more than three seconds on the larger fixture. An upgrade of a saved offline library still needs a migration trial.

**Round 5 · 1.8.1 build 13** · [Review](CRUCIBLE_2026-12-16_R5.md). Interrupting a notes edit and migrating an offline library still need checks.

The ranked list with fix ideas is in [IMPROVEMENT_BACKLOG](IMPROVEMENT_BACKLOG.md). Open release checks are listed in [VALIDATION → Remaining checks](../docs/VALIDATION.md#remaining-checks).

Fixed in the 2026-12-16 Crucible (see [CRUCIBLE_2026-12-16](CRUCIBLE_2026-12-16.md)): built-in feeds in UTF-7 or EBCDIC carried a DTD past the byte check, and a damaged journal was reported as a storage-limit problem while writes continued on it.

Found by Crucible and left open (by design or low impact):

- **Retained-library filters scale linearly.** At 200,000 synthetic stories: absent search 289 ms, rare search 326 ms, desk filter with desk sort 164 ms, empty Unread page 679 ms, Mark All 744 ms, Undo 1.0 s, Redo 1.8 s, N at the deepest unread 1.1 s. Latest, Unread, counts and common search stay at 1–3 ms. A full-text index would change the schema.
- **Ingest holds the journal lock for about 0.4–1 s per batch,** half of it the checkpoint `F_FULLFSYNC` that makes each commit durable before the next reader. A read mark made during a refresh can wait that long (p95 654 ms in the concurrency run). Checkpoint batching was rejected because it weakens event durability.
- **A feed with more than 2,000 items is refused entirely,** not truncated. Tested and intentional.
- **Items dated more than five minutes ahead are dropped as old** outside preview. Matches the Python reference.
- **Damage SQLite hasn't read yet isn't detected.** Garbage in pages no operation touched went unnoticed until read. A backup runs a full integrity check.
- **An error response over 4 MiB reports a size error,** losing the status code and `Retry-After`.
- **The release packager has no notarized path.** `tools/package_release.py` compares the bundle with an exact file list and always writes `notarized: false`; a stapled ticket (`Contents/CodeResources`) would be refused. `scripts/install.sh` picks only Apple Development identities. Read from the code; notarization has not been attempted.
- **Large undo receipts stay on the undo stack:** about 86 MiB after Mark All at 200,000 stories, released when the entry leaves the stack.

Fixed in 1.6.0 (each with a regression test in `tests/test_integrity.py`): the `FreshnessStore.markBatch` unchecked steps and COMMIT, the `seen.sqlite` open on the main actor, NUL truncation in SQLite text binds, the missing bridge `Host` check, and the write lock taken by `library()`/`editorial()`.

- **Redirect compatibility** needs live validation. Build 9 replaced the separate redirect DNS lookup with socket checks on the public redirect leg. Test real publisher chains, proxy-only environments and IPv6-only connections before broad distribution.
- **Keychain reads run on the main actor** when agents are enabled (`SettingsStore.readCredential`, used by `HermesClient` request building and `NewsEngine.agentIdentity`). Agents are off by default, so a normal launch does not hit this.
- **`source-health.sqlite` uses the rollback journal**, not WAL. Each call opens a short connection with `BEGIN IMMEDIATE` and a 5 s busy timeout, so a long refresh can briefly block the Sources sheet. Switching needs the recovery helpers checked for `-wal` files first.
- **Resident memory after launch is noisy** (80–170 MiB across runs of the same build on a loaded machine). The 1.6.0 median was about 17 MiB higher than 1.5.0 on the seeded library; not yet attributed.
