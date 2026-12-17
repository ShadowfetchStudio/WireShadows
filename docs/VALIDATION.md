# WireShadows validation

[Round 13 · Search and recovery](../.ai-learning/CRUCIBLE_2026-12-17_R13.md) · The opt-in load suite passed all 11 cases. A separate selection passed 90 tests covering the reader, application recovery, documented backups, integrity and recovery. These selections overlap the earlier checks. First setup still takes seconds. These are database observations during concurrent tests. UI responsiveness and time to correct a saved search remain open.

[Round 12](../.ai-learning/CRUCIBLE_2026-12-17_R12.md) · Search entries changed by another writer are now rebuilt in short committed slices. A search interrupted by the next keystroke keeps the finished work, and another process can save between slices instead of waiting for the whole rebuild. The first search after a large external edit still takes about three seconds without progress. Writers that poll are not guaranteed a turn between slices. Older backup readers may refuse this schema. Concurrent merge and bulk operations need a longer trial.

[Round 11](../.ai-learning/CRUCIBLE_2026-12-17_R11.md) · An open library now refreshes affected search entries when another writer changes a story. The reader no longer needs to quit and reopen to see the correction. Large external edits can make the first refresh slow. Older backup readers may refuse this schema. Concurrent merge and bulk operations need a longer trial.

[Round 10](../.ai-learning/CRUCIBLE_2026-12-17_R10.md) · Upgrading a library from build 15 or earlier now rebuilds every search entry once, so stories changed before the update can be found by their current text. The backup tool in build 15 and earlier rejects a library opened by build 16 or later, so a downgrade needs a backup made by the newer app. The one-time rebuild adds about four seconds at 30,000 stories without a progress message. Live refresh before reopening remains open.

[Round 9](../.ai-learning/CRUCIBLE_2026-12-17_R9.md) · On reopening a reader library, search now reindexes stories changed by another local writer, even when the timestamp stayed the same. Existing stale entries predating trigger installation need a rebuild. Older backup validators reject this schema. Live refresh before reopening and cold setup latency remain open.

[Round 8](../.ai-learning/CRUCIBLE_2026-12-17_R8.md) · The first reader index now rejects a story whose stored key differs from its payload ID, including stories outside the selected filter. A mismatch requires restoration of the original story. There is no guided repair yet. Stale catalog fields on otherwise valid rows and large-library startup still need tests.

[Round 7](../.ai-learning/CRUCIBLE_2026-12-17_R7.md) · Build 14 restores missing search entries from local evidence when a library reopens. Startup cost needs matched measurements. Existing but stale search text, corrupt source records and interrupted migrations need separate recovery trials.

[Round 6](../.ai-learning/CRUCIBLE_2026-12-17_R6.md) · Forced writer exits on either side of a commit preserved the expected note, bookmark and version. Reader tests now scale to 30,000 stories. Cold setup took more than three seconds on the larger fixture. An upgrade of a saved offline library still needs a migration trial.

[Round 5](../.ai-learning/CRUCIBLE_2026-12-16_R5.md) · Repeated reader tests covered paging, search, save and undo on 10,000 generated articles. Interrupting a notes edit and migrating an offline library still need checks.

The [round 4 test record](../.ai-learning/CRUCIBLE_2026-12-16_R4.md) covers the staged executable checks, isolated restarts and open limits. GitHub hosting and macOS Gatekeeper acceptance are separate checks.

**WireShadows 1.8.1 build 13 · source candidate · December 16, 2026.** [Round 4 evidence](../.ai-learning/CRUCIBLE_2026-12-16_R4.md). Public distribution remains blocked. No change to existing release downloads.

Build scripts now stage the complete Mac app before replacing the previous output in one filesystem operation. A mismatched bundle identifier stops replacement.

## 1.8.1 release (build 11)

The [Crucible Round 2 certification report](../.ai-learning/CRUCIBLE_2026-12-16_R2.md) covers the Round 2 fixes and verification in this release: 552/552 passing pytest tests, C transport tests (`-Wall -Wextra -Werror`), TSan and ASan+UBSan clean runs, 11 corruption cases, 25 SIGKILL crash rounds, 70 hostile feed checks, 3,000 transport fuzz iterations, 2-minute bounded endurance, and paired 10k/50k scale benchmarks (`redoRead` 2.27× faster at 50k stories). Readiness remains conditional because the build is signed with Apple Development (not notarized) and interactive human checks (VoiceOver by ear, live menus, macOS 14 runtime, and timed core jobs) are still open.

## 1.8.0 release (build 10)

The [Crucible certification report](../.ai-learning/CRUCIBLE_2026-12-16.md) covers the code in this release: defects found and fixed, stress, crash, corruption and endurance runs, performance at up to 200,000 stories, the signed release candidate and the checks that still need a person. Its readiness is conditional because the build is signed with Apple Development and not notarized, and VoiceOver, live menus and a macOS 14 Mac have not been checked by a person.

## 1.7.1 local candidate

See the [build 9 engineering review](ENGINEERING_1_7_1.md) for measured results, local install checks, network compatibility limits and open distribution gates.

## 1.7.0 local candidate

The [engineering review](ENGINEERING_1_7.md) records tests, paired measurements, clean installation, update checks and open release gates. The local package is ad-hoc signed and unnotarized.

## Earlier validation through 1.6.0

Local validation on December 15, 2026 used an Apple M6 Mac with 24 GiB of memory, macOS 27.2.1, Xcode 27.1, Swift 6.4 and Python 3.12. The native deployment target is macOS 14.0. Runtime behavior on macOS 14 still needs a separate machine check.

## 1.6.0 additions

Checked on December 15, 2026 on the same Mac (macOS 27.2, Swift 6.4, Python 3.15.1) with isolated homes and synthetic data:

- `tests/test_integrity.py` covers the seen-cache rollback (failing row and failing COMMIT), the bridge `Host` allowlist, NUL-safe story IDs and the reader keyboard, paging, restoration, text-size and inspector logic.
- `tests/manual/render.sh` rendered the fresh welcome screen, reader panes, inspector and settings in light and dark.
- `scripts/install.sh` was run only with `INSTALL_DIR` set to a scratch folder: atomic swap over an older copy, Apple Development signature verified, refusal while that copy was running.

Still needs a person at the Mac: J, K and Space in the live window, ⌘F presenting the toolbar search field, ⌃⌘I, VoiceOver order, Full Keyboard Access and Increase Contrast, and the time from Start Reading to a populated feed on a real network.

## Original and current scope

The source history starts from the existing Agent News Bot main branch at `5cbbec4ffcbff85a2805cdcbe69d0b46d3ed3048`. The baseline ARM64 build and all 445 original tests passed in an isolated checkout before changes. The original repository, releases and installed applications were left in place. This is a local build. No new remote, publication or deletion was performed.

The compatibility suite exercises native ingestion, grouping, corrections, source provenance, editorial and per-platform approvals, agent capabilities, leases, bridge lifecycle, storage limits, alert matches, archives, retention and historical clients. New fixtures cover the reader, custom feeds, settings, private migration, previewed handoffs and failed-save retry. See [test commands](../CONTRIBUTING.md).

## Packaged application checks

The complete run with `WIRE_LOAD_TEST=1`, `WIRE_LEGACY_TEST=1` and the bundled helpers passed 528 tests. A second checkout and a source archive without Git metadata both built and passed strict signature verification. The compiled code before its signing data and the 25 static resources matched. Separate builds carry their own build time and signature. The ZIP preserved the signed executable byte for byte. Independent checkouts produced identical source archives.

The ZIP was extracted and launched with a temporary home. The welcome screen allowed setting 13 desks and starting offline. The new journal passed SQLite integrity checks with zero stories, events or consumers. ⌘/ opened the guide and focused search from the welcome screen and reader. Tested digest preview, optional excerpts, closing and reopening Saved and the quiet-hour controls.

The packaged app detected a second, synthetic Agent News Bot 1.4.0 library. The **Back Up Agent News Bot → Review for Import → Import and Open** flow succeeded with the installed Homebrew Python 3.15 interpreter. The imported editor displayed the private fixture note and approved X draft. Saved showed both reports and Timeline showed revisions 1 and 2. All seven original fixture file checksums matched afterward. The automated test also covers an interrupted source probe, comparing health records after clearing leases, seen data and the last consumer acknowledgement.

## Native verification

- Built with a single `arm64-apple-macos14.0` target, verified Mach-O architecture and deployment version and checked ad-hoc signing. Intel and universal selections are rejected.
- Opened a synthetic offline profile in light and dark mode. Checked the sidebar, list selection and arrow keys, search focus and typing, read marks, bookmarks, following, report selection, timeline, editorial tools, settings and source controls. An invalid HTTP custom feed could not be added.
- Captured app views at a 920 × 620 launch size and report panes of 370 and 710 points. The README images use the synthetic library with the sidebar hidden. The narrow report layout stacks sources. A menu-extra state loop discovered during manual testing was fixed and covered by a regression test.
- Tested the application and research import paths with private generated data. Verified row and checkpoint reconciliation, incomplete or corrupt input rejection, new credentials, no-overwrite activation, large custom feed preferences, disabled imported feeds and a live WAL backup. Also tested the documented Terminal recipes with a fixture preferences export.
- Simulated a stop between installing a new library and writing its preferences. The next open used an offline configuration, a different Keychain account namespace and no feeds from the previous library. Tests also rejected malformed, linked and publicly readable library identifiers.
- Compiled the original 1.4.0 Mac writers directly from revision `5cbbec4`. The packaged helpers backed up and imported their synthetic journal, linked snapshot pair, source-health and seen databases. Two revisions and two source memberships, a bookmark, an approved X draft, saved filters and matching alerts survived. The consumer kept cursor 1, advanced one generation and released its old worker lease. The original journal and exports remained byte-identical.
- Tested agent handoff messages against a loopback server. The reviewed eight-story prompt arrived once and excluded private notes. Changing agent configuration prevented the handoff. No installed model or publishing workflow received a test message.
- Tested OPML round trips, duplicate and unsupported feed filtering, malformed input, size limits and paused import. Rendered the preview, help and digest views with synthetic data. The reader test exported the first ten of twelve stories, matched one filtered search result, withheld notes, verified private file permissions and rejected replacement.
- Tested local notifications with a synthetic destination and a real SQLite journal. Covered opt-in, denied and revoked permissions, quiet hours crossing midnight, repeated changes, restart, failed delivery, cancellation, count-only content and opening the inbox without displacing an editor. No operating system prompt or banner was triggered.
- Tested the five optional menu headlines against the Today list. The projection stayed off by default, respected desk and mute changes, stripped control characters, opened the selected story and refused to replace an active sheet.
- Ran one isolated native refresh limited to BBC, NPR and Ars Technica, using a 48-hour lookback and five rows per desk. Breaking and Tech each displayed five stories. An offline reopen carried all ten and retained the bookmark, with ten journal events and no consumers. This smoke check stored its data only in a private test profile.
- Limited live checks during development returned 20 Federal Reserve items through both the built-in and public clients. The built-in NASA feed returned ten. The public client refused its redirect. This is a dated spot check. The 56-entry inventory test checks configured addresses, not live availability.

## Local performance runs

These are observations of synthetic work on one machine. The Swift test executable is compiled without release optimization. It does not measure full window latency or publisher response times.

The large fixture has 10,000 stories, 100,000 source observations and 50,000 revision events, occupying 307.2 MiB. The first reader-index build took 7.47 seconds after date parsing improvements, down from about 24 seconds. Reader page timings below are the 95th percentile of 25 samples per case from the development run.

| Query | p95 |
| --- | ---: |
| Latest | 73.9 ms |
| Rare text | 56.9 ms |
| Absent text | 15.7 ms |
| Saved | 132.2 ms |
| Publisher order | 48.6 ms |
| Desk | 78.5 ms |

The separate ingestion harness processes 200 new reports, 200 more, the same 200 again, and 50 additional reports on existing stories. Reusing the 500 recent grouping candidates within a transaction reduced the first batch from 1.631 s to 0.301 s and the second from 3.488 s to 0.178 s. The repeated batch emitted no changes. The result was 400 stories, 450 events and 450 memberships.

## Remaining checks

- Independent macOS 14 runtime, full VoiceOver walkthrough, live Notification Center delivery, long-running refresh, sleep/wake and field tests on other hardware.
- Live Hermes, OpenClaw and authenticated World Monitor services with owner-provided configurations. The tests use controlled endpoints and synthetic credentials.
- A real, private library migration and reconciliation with any external agent inboxes. Tests never use a personal library.
- Individual publisher permissions and availability for each intended use. See [source inventory](DATA_RIGHTS.md).
- Hosted CI, Developer ID signing, notarization, publication and any repository cutover. These require a separate release decision.
