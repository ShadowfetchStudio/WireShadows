# Test history

**[Round 13 · Search and recovery](CRUCIBLE_2026-12-17_R13.md)** · The opt-in load suite passed all 11 cases. A separate selection passed 90 tests covering the reader, application recovery, documented backups, integrity and recovery. These selections overlap the earlier checks. On 30,000 synthetic stories (942 MiB), first setup took 4.748 s. Across 25 queries per case, rare search measured 32.1 ms median and 36.4 ms p95. No-match p95 was 28.7 ms. Latest, saved, publisher and desk queries were at or below 7.6 ms p95. In a separate 6,000-entry interruption test, a merge waited 207 ms. Cancellation at 269.4 ms retained 1,822 entries. Retry took 664.2 ms.

**[Round 13 opening pass](CRUCIBLE_2026-12-17_R13.md)** · The first collection failed because the selected Python environment lacked feedparser. Using the existing WireShadows environment, 27 reader tests passed and one large opt-in test was skipped. Cases include a same-timestamp edit and a cancelled rebuild with an intervening merge.

**Round 12 · 1.8.1 build 19** · [Review](CRUCIBLE_2026-12-17_R12.md). The new interrupted rebuild test failed three times on the base and passed three times after the fix. The arm64 build had no warnings and passed signature verification. With historical migration, load tests and packaged helpers enabled, the complete result was 562 passed in 126.75s (0:02:06). Three ThreadSanitizer rounds had no reports.

**Round 11 · 1.8.1 build 18** · [Review](CRUCIBLE_2026-12-17_R11.md). The ten reader tests passed. The arm64 build passed signature verification. With historical migration, load tests and packaged helpers enabled, the complete result was 561 passed in 180.28s (0:03:00).

**Round 10 · 1.8.1 build 17** · [Review](CRUCIBLE_2026-12-17_R10.md). The arm64 build passed with no warnings. Pytest passed 560 with no skips, including the 10,000-story load test and the legacy writers. A cross-version run repeated the upgrade and restore with build 15 and build 17 harnesses.

**Round 9 · 1.8.1 build 16** · [Review](CRUCIBLE_2026-12-17_R9.md). The arm64 build passed. Pytest passed 558 with one skip. An additional reader run passed eight tests including the 30,000-story workload and page retry.

**Round 8 · 1.8.1 build 15** · [Review](CRUCIBLE_2026-12-17_R8.md). Arm64 build passed. Pytest passed 555 tests with one skip. The separate 30,000-story benchmark passed six tests. Each paired run checked the first 50 items and one unique search result.

**Round 7 · 1.8.1 build 14** · [Review](CRUCIBLE_2026-12-17_R7.md). All five reader load tests passed on the larger fixture. The full regression run passed 554 tests with one skip.

**Round 6 · 1.8.1 build 13** · [Review](CRUCIBLE_2026-12-17_R6.md). The full suite passed 553 tests with one skipped. After adding the larger input option, both sizes passed all 21 reader tests including interruption and retry.

**Round 5 · 1.8.1 build 13** · [Review](CRUCIBLE_2026-12-16_R5.md). Repeated reader tests covered paging, search, save and undo on 10,000 generated articles.

The menu bar now announces WireShadows instead of Radio. Local ad hoc builds enable hardened runtime. See [round 4](CRUCIBLE_2026-12-16_R4.md) for the staging checks and open risks.

**WireShadows 1.8.1 build 13 · source candidate · December 16, 2026.** [Round 4 evidence](CRUCIBLE_2026-12-16_R4.md). Public distribution remains blocked. No change to existing release downloads.

Run `swift scripts/promote.swift --test` to repeat publication checks. The 1,000-swap trial and rejection cases passed.

December 16, 2026 · crucible/2026-12-16-r2 · baseline `da97fe6`: 550 passed, 0 failed, 0 skipped, 156.14 s (load 42.09 → 19.01), build 0 warnings. Final RC `4c59e33` (installed scratch arm64 Apple Development build with hardened runtime, 0 warnings): 552 passed, 0 failed, 0 skipped, 128.43 s (load 16.21 → 7.22) against RC `Contents/Resources`. Added 2 new pytest regression tests (`test_read_only_queries_survive_damaged_write_stop`, `test_stale_next_unread_does_not_clobber_navigation`) and expanded `tests/FeedTransferTests.c` (429 oversized error body preserving `Retry-After`), all verified failing-first before their fixes. Also ran: 11 corruption cases (0 crashes/lost files), 25 SIGKILL crash rounds (0 failures), 70 hostile feeds, 2,000 + 1,000 ASan transport fuzz iterations, 2-min bounded endurance (131 cycles, `integrity: ok`), TSan (0 reports), ASan+UBSan (0 reports), and clean-home cold/warm launch smoke. Full details in [CRUCIBLE_2026-12-16_R2](CRUCIBLE_2026-12-16_R2.md).

December 16, 2026 · release/1.8.0 · 37973b4 (version bump to 1.8.0 build 10 and release docs on top of 592e234). CI-equivalent run under the heavy lock with the PROJECT_PROFILE command (legacy and load on, isolated homes, scratch ad hoc build, Python 3.15.1 venv with the hashed lock): 550 passed, 0 failed, 0 skipped, 128.22 s (load 8.9). Build: 0 warnings, `lipo` arm64, strict `codesign` before and after, all five bundled helpers answer `--help`. A separate `-warnings-as-errors` compile with the release flags passed with 0 warnings.

December 16, 2026 · crucible/2026-12-16 · baseline ca3b243: 541 passed, 0 skipped, 135.77 s (load 7.8). Final 621db5b (app sources and tests identical to the release candidate ed58725) with the PROJECT_PROFILE command (legacy and load on, isolated homes, scratch build): 550 passed, 0 failed, 0 skipped, 172.17 s (load 39.7). Certification rerun at 69da75d against the installed RC's resources: 550 passed, 131.27 s (load 5.4). Build: 0 warnings. Nine new tests: `test_shared_date_stamp_matches_fresh_formatter`, `test_built_in_feed_dtd_hidden_by_encoding_is_rejected` (2), `test_built_in_feed_keeps_ascii_compatible_encodings` (3), `test_damaged_journal_is_named_and_stops_writes` (3). The hidden-DTD tests failed with the old `RSSClient.swift`; the stories-root case failed with the write stop disabled. Manual Crucible runs (crash, corruption, hostile feeds, transport fuzz, concurrency, sanitizers, endurance) are in [CRUCIBLE_2026-12-16](CRUCIBLE_2026-12-16.md#stress-and-endurance). 43 offscreen renders. Not run: live keyboard, menus, VoiceOver, real network, macOS 14.

December 15, 2026 · improve/first-batch · baseline f25f5d0: 537 passed, 0 build warnings. Tested ce8ed25 with the PROJECT_PROFILE command (legacy and load on, isolated homes, scratch build): 541 passed twice (131.16 s, 126.96 s), zero skips. Build: 0 warnings. A separate `-warnings-as-errors` release compile passed. Four new tests: three journal tests in `test_reader.py` and the triage workflow in `test_reader_load.py`. `test_integrity.py` adds the key and default checks. Offscreen renders (38 views) show the new header button at 305 pt. Not run: live keyboard, menus, VoiceOver, real network.

December 15, 2026 · 1e4a854 · 537 passed, zero skipped, 141.24 s including legacy and load. Eight additional package and installer checks passed. Rendered 38 views. See [scope](../docs/ENGINEERING_1_7_1.md).

December 15, 2026 · 1.7.0 candidate e5b65e9 · 536 passed, zero skips, 125.08 s. Baseline 531 passed, one skip. Seven standalone checks passed on the extracted app. See [scope and release limits](../docs/ENGINEERING_1_7.md#acceptance-record-and-open-gates).

| Date | Commit | Command | Result |
| --- | --- | --- | --- |
| 2026-12-15 | 76c4067 (baseline) | full suite, legacy and load enabled, isolated homes, scratch build | 524 passed, 0 failed, 0 skipped. Build: 0 warnings |
| 2026-12-15 | this session | same command | 528 passed (4 new: split membership in python and swift, private export failure, redirect address policy), 0 failed. Build and harness typecheck: 0 warnings |

The new regression tests failed before their fixes:

- **Split membership:** both runtimes left `members` rows on the parent story.
- **Private export:** the failed write left a file behind and the retry failed.
- **Redirect policy:** the old `isPublicHost` returned `true` for all 12 new private cases, checked with a standalone copy.

Not run in this session:

- `tests/manual/render.sh`, which needs a logged-in desktop session for screenshots.
- `tools/package_release.py`, which needs a clean committed tree and produces release artifacts.
- Live provider or network checks; the suite uses fixtures and loopback servers.
- Any runtime test on macOS 14.

## 2026-12-15, cycle 2 (1.6.0)

| Commit | Command | Result |
| --- | --- | --- |
| df1eb9a (baseline) | full suite, legacy and load enabled, isolated homes, scratch build | 528 passed, 0 failed, 0 warnings, 145 s (load average ~11). Release build: 0 warnings |
| after UI commit | same | 531 passed, 1 failed: `test_macos_v140_workflow_and_tabbed_settings` asserted the old in-list search field; updated to assert the toolbar `.searchable` |
| final tree (1.6.0) | same, plus `-W error::DeprecationWarning` | 532 passed, 0 failed, 0 warnings, 117 s. Release build (install script, Apple Development signed): 0 warnings. `swiftc -typecheck`: 0 warnings |

New tests in `tests/test_integrity.py` (4):

- `test_bridge_rejects_foreign_host_headers` and `test_bridge_story_id_with_embedded_nul_does_not_match` **failed against the 1.5.0 `AgentBridge.swift`/`StoryStore.swift`** (200 instead of 403, 200 instead of 404) and pass now.
- `test_seen_batch_rolls_back_failed_rows_and_failed_commit` uses the new `markBatch` return value and `isInTransaction`, so it cannot compile against 1.5.0. Its failure mode (deferred foreign key violation makes COMMIT fail and leaves the transaction open; a RAISE(ABORT) row was previously skipped and the rest committed) follows SQLite's documented behaviour; it was not run against the old code.
- `test_reader_keyboard_restoration_and_inspector_logic` covers new code only.

Also run: `tests/manual/render.sh` (offscreen renders, 26 PNGs), `scripts/install.sh` with `INSTALL_DIR` in scratch (swap over an older copy, refusal while running). Not run: live network refresh, macOS 14 runtime, `tools/package_release.py`.
