# Improvement backlog (ranked)

**Round 12 · 1.8.1 build 19** · [Review](CRUCIBLE_2026-12-17_R12.md). Show progress or results during a long rebuild and time the five core jobs for new and returning users. Repeat the rebuild while a feed refresh writes continuously and record the longest writer wait.

**Round 11 · 1.8.1 build 18** · [Review](CRUCIBLE_2026-12-17_R11.md). Interrupt a large live reindex and retry while another process merges stories. Verify rollback, saved state and a matching first page after retry.

**Round 10 · 1.8.1 build 17** · [Review](CRUCIBLE_2026-12-17_R10.md). Refresh live while an upgraded library is open, then reopen it. Measure the one-time rebuild at 30,000 stories and decide whether it needs progress feedback.

**Round 9 · 1.8.1 build 16** · [Review](CRUCIBLE_2026-12-17_R9.md). Exercise upgrade, live updates and restore across two application versions. Compare search results against the authoritative rows and check saved and unread state.

**Round 8 · 1.8.1 build 15** · [Review](CRUCIBLE_2026-12-17_R8.md). Compare a library with stale titles and merged reports against authoritative payloads. Verify order, saved state, open target and latency on reopen.

**Round 7 · 1.8.1 build 14** · [Review](CRUCIBLE_2026-12-17_R7.md). Measure cold and warm reopen with missing, stale and merged catalog entries separately. Preserve saved and read states and verify ordered results against authoritative stories.

**Round 6 · 1.8.1 build 13** · [Review](CRUCIBLE_2026-12-17_R6.md). Time database open, index preparation and first page separately at 30,000 stories. Compare p95 across fresh libraries and verify saved IDs and result order before accepting a speedup.

**Round 5 · 1.8.1 build 13** · [Review](CRUCIBLE_2026-12-16_R5.md). [Five follow-up experiments](LEARNING_LOOP.md) include a decision check for each pass. Interrupting a notes edit and migrating an offline library still need checks.

[Continuous review](LEARNING_LOOP.md) · Run `python3 -B .ai-learning/loop.py` for the current priorities, evidence and next experiments.

Done in 1.6.0: markBatch transaction handling, lazy `seen.sqlite` open, NUL-safe binding, bridge Host allowlist, read-only `library()`/`editorial()`. See [SESSION_HANDOFF](SESSION_HANDOFF.md).

1. **Hands-on UI pass** (needs a person): J/K/N/M/S/O/Space in the real window, ⌘K/⌥⌘K and ⌘Z/⇧⌘Z in the menus, the Undo banner and its VoiceOver announcement, ⌘F presenting the toolbar field, ⌃⌘I, VoiceOver order, Full Keyboard Access, Increase Contrast. Then add XCUITest-style automation if an Xcode project is ever introduced.
2. **Measure first launch to a populated feed** on a real network with a temp `WIRESHADOWS_HOME`, and consider showing stories per desk as they arrive instead of after the whole refresh.
3. **Exercise the public HTTPS redirect path on real networks.** Build 9 uses socket-checked libcurl after the first redirect. Verify the publisher inventory, including proxy and IPv6-only behavior. Keep credentialed requests separate.
4. **Move Keychain reads off the main actor** (`SettingsStore.readCredential` callers in `HermesClient`, `Engine.agentIdentity`).
5. **`source-health.sqlite` WAL** after checking `tools/recovery` copies `-wal`/`-shm` correctly.
6. **Attribute the RSS difference** (Instruments allocations, seeded library, 1.5.0 vs 1.6.0).
7. **Clean up `build.sh` staging folders** after a successful build. Only with owner sign-off, because the script deliberately avoids recursive deletes.
8. **Release work** (owner decision): Developer ID signing, notarization, a macOS 14 runtime pass, hosted CI confirmation, and a version tag.

9. **Retained-library search at scale** (Crucible D5): consider an FTS5 index over `reader_catalog.terms` behind a controlled, recoverable migration, and a partial-state cursor for N and Mark All on very large libraries. Measure with `tests/manual/crucible.sh` scale mode first.
10. **Shorter ingest lock holds** (Crucible D6) without weakening durability: prepare story payloads before taking the lock, then recheck under it.

Verified and fixed by the 2026-12-16 Crucible: the hidden DOCTYPE in non-ASCII-compatible encodings (UTF-7, EBCDIC).
