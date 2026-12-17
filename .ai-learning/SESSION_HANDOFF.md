# Session handoff

**[Round 13 · Search and recovery](CRUCIBLE_2026-12-17_R13.md)** · The opt-in load suite passed all 11 cases. A separate selection passed 90 tests covering the reader, application recovery, documented backups, integrity and recovery. These selections overlap the earlier checks. First setup still takes seconds. These are database observations during concurrent tests. UI responsiveness and time to correct a saved search remain open.

**[Round 13 opening pass](CRUCIBLE_2026-12-17_R13.md)** · The first collection failed because the selected Python environment lacked feedparser. Using the existing WireShadows environment, 27 reader tests passed and one large opt-in test was skipped. Cases include a same-timestamp edit and a cancelled rebuild with an intervening merge.

**Round 12 · 1.8.1 build 19** · [Review](CRUCIBLE_2026-12-17_R12.md). Search entries changed by another writer are now rebuilt in short committed slices. A search interrupted by the next keystroke keeps the finished work, and another process can save between slices instead of waiting for the whole rebuild. The first search after a large external edit still takes about three seconds without progress. Writers that poll are not guaranteed a turn between slices. Older backup readers may refuse this schema. Concurrent merge and bulk operations need a longer trial.

**Round 11 · 1.8.1 build 18** · [Review](CRUCIBLE_2026-12-17_R11.md). An open library now refreshes affected search entries when another writer changes a story. The reader no longer needs to quit and reopen to see the correction. Large external edits can make the first refresh slow. Older backup readers may refuse this schema. Concurrent merge and bulk operations need a longer trial.

**Round 10 · 1.8.1 build 17** · [Review](CRUCIBLE_2026-12-17_R10.md). Upgrading a library from build 15 or earlier now rebuilds every search entry once, so stories changed before the update can be found by their current text. The backup tool in build 15 and earlier rejects a library opened by build 16 or later, so a downgrade needs a backup made by the newer app. The one-time rebuild adds about four seconds at 30,000 stories without a progress message. Live refresh before reopening remains open.

**Round 9 · 1.8.1 build 16** · [Review](CRUCIBLE_2026-12-17_R9.md). On reopening a reader library, search now reindexes stories changed by another local writer, even when the timestamp stayed the same. Existing stale entries predating trigger installation need a rebuild. Older backup validators reject this schema. Live refresh before reopening and cold setup latency remain open.

**Round 8 · 1.8.1 build 15** · [Review](CRUCIBLE_2026-12-17_R8.md). The first reader index now rejects a story whose stored key differs from its payload ID, including stories outside the selected filter. A mismatch requires restoration of the original story. There is no guided repair yet. Stale catalog fields on otherwise valid rows and large-library startup still need tests.

**Round 7 · 1.8.1 build 14** · [Review](CRUCIBLE_2026-12-17_R7.md). Build 14 restores missing search entries from local evidence when a library reopens. Startup cost needs matched measurements. Existing but stale search text, corrupt source records and interrupted migrations need separate recovery trials.

**Round 6 · 1.8.1 build 13** · [Review](CRUCIBLE_2026-12-17_R6.md). Forced writer exits on either side of a commit preserved the expected note, bookmark and version. Reader tests now scale to 30,000 stories. Cold setup took more than three seconds on the larger fixture. An upgrade of a saved offline library still needs a migration trial.

**Round 5 · 1.8.1 build 13** · [Review](CRUCIBLE_2026-12-16_R5.md). Repeated reader tests covered paging, search, save and undo on 10,000 generated articles.

[Continuous review](LEARNING_LOOP.md) · Run `python3 -B .ai-learning/loop.py` for the current priorities, evidence and next experiments.

The menu bar now announces WireShadows instead of Radio. Local ad hoc builds enable hardened runtime. See [round 4](CRUCIBLE_2026-12-16_R4.md) for the staging checks and open risks.

**WireShadows 1.8.1 build 13 · source candidate · December 16, 2026.** [Round 4 evidence](CRUCIBLE_2026-12-16_R4.md). Public distribution remains blocked. No change to existing release downloads.

Build scripts now stage the complete Mac app before replacing the previous output in one filesystem operation. A mismatched bundle identifier stops replacement.

## December 16, 2026 · Crucible Round 2 (branch crucible/2026-12-16-r2, unreleased)

Full report: [CRUCIBLE_2026-12-16_R2](CRUCIBLE_2026-12-16_R2.md) (Round 1 report `CRUCIBLE_2026-12-16.md` preserved untouched). Readiness remains **conditional** (71/80 scored, Workflow 20 pts pending; up from 68/80 in R1). Audited `/Applications/WireShadows.app` (1.8.0 build 10, `da97fe6`) and ran all 5 passes on branch `crucible/2026-12-16-r2`. Fixed: read-only DB methods taking write locks / failing under damaged write-stop (R2-D1: `alerts`, `repairReceipt`, `reconcileGroups`, `researchContext`, `SourceHealth.list`), stale `selectNextUnread()` race clobbering navigation (R2-D2), generic snapshot-restore error hiding damaged-library advice on launch (R2-D3), oversized non-2xx HTTP error responses losing status & `Retry-After` in `FeedTransfer.c` (R2-D4 / R1 D8), N+1 SQLite query loop in `redoRead` (2.27× faster at 50k stories) + pre-lock `ingest` payload prep (R2-D5), OPML `OutlineReader` DTD refusal callbacks (R2-D6), and VoiceOver symbol hiding / sort & status accessibility hints (R2-D7). Verified: 552/552 pytest passing, C transport tests passing (`-Werror`), TSan & ASan+UBSan 0 reports, 11 corruption cases, 25 SIGKILL rounds, 2-min bounded endurance, and clean signed arm64 RC build (0 warnings). Nothing pushed, tagged, released, or installed into `/Applications`.

## December 16, 2026 · 1.8.0 build 10 release prep (branch release/1.8.0, unpublished)

Version set to 1.8.0 (build 10) in `build.sh`, `APIContract.swift`, the agent descriptor and the two version tests. The changelog's Unreleased notes became the 1.8.0 section; the 1.6.0, 1.6.1, 1.7.0 and 1.7.1 local candidates were never published and are marked as included, because v1.5.0 is the last GitHub release. README and `docs/MAC_INSTALL.md` (shipped in the ZIP as `READ-ME-FIRST.md`) now describe the Apple Development signature, the missing notarization and how to open the app past Gatekeeper. The release ZIP is named `-identity` instead of 1.5.0's `-ad-hoc` because `package_release.py` names it by signing mode. App code is the Crucible RC (ed58725) plus the version change. Nothing pushed, tagged, released or installed into /Applications.

## December 16, 2026 · Crucible (branch crucible/2026-12-16, unreleased)

Full report: [CRUCIBLE_2026-12-16](CRUCIBLE_2026-12-16.md). Readiness is conditional: no product blocker, but Developer ID, notarization and the person-only checks remain. Fixed: built-in feeds that hide a DTD with UTF-7 or EBCDIC (D1), a damaged library reported as a storage problem while writes continued (D2), a date formatter and regex built per ingested story (D11), and a Mark All button that looked disabled (D10). The release candidate from ed58725 is signed with Apple Development and packaged in `scratch/crucible/artifacts/wireshadows/`. The stress tools live in `tests/manual/crucible*` and run against isolated homes only. Next: notarize, have a person check VoiceOver, menus and key-window appearance, and time the five core jobs. Side effect: app launches with temporary homes use test-namespaced preference domains (`ai.shadowfetch.wireshadows.test.<hash>`, see `Paths.swift`), as in earlier cycles; the real domain and library were not touched. Nothing pushed, tagged, installed into /Applications or released.

## December 15, 2026 · first batch: triage (branch improve/first-batch, unreleased)

Mark All as Read (⌘K) and Mark Older Than This as Read (⌥⌘K) replace Mark Page Read. They cover every page of the view, stop at the event high-water mark of the loaded list, and register undo (⌘Z plus an 8 s banner). N, M, S and O join J and K in the key monitor. New libraries turn on delayed marking. Under Unread the marked story stays listed until the selection moves. Reader writes are queued, not dropped. Scorecard: [PRODUCT_EXCELLENCE_TRIAGE](PRODUCT_EXCELLENCE_TRIAGE.md). Needs a person: ⌘K/⌘Z in the real menus, the banner in light and dark, VoiceOver announcement, single keys with real focus. No version bump, push or install.

## December 15, 2026 · 1.7.1 local build 9

See [engineering review](../docs/ENGINEERING_1_7_1.md) and [workspace scorecard](PRODUCT_EXCELLENCE_1_7_1.md). Tested code 1e4a854. Keep redirected public requests separate from custom feeds and credentialed traffic. Review in Timeline keeps acknowledgment explicit. Validate real redirect compatibility, multiple pending revisions, live keyboard navigation and VoiceOver next. No release or live installation.

## 2026-12-15 · WireShadows 1.7.0 local candidate, build 8

[Engineering review](../docs/ENGINEERING_1_7.md) covers baseline 0220b5a and tested source e5b65e9. Keep the page cursor, selected ID and displayed rows consistent on error. A filtered-out ID needs an ordinal fallback. Keyboard transitions use delayed read semantics while passive pagination does not. Keep SQLite cancellation restricted to reads after migration. The red-ring ICNS is the shipping icon. Preserve the original PNG for future artwork. No live install or publication.

Next, verify real focus and assistive technology, investigate the existing built-in redirect issue, then measure sustained use and cold refresh. Keep test and build roots on external storage. Do not retain large synthetic fixtures.

## 2026-12-15 · WireShadows 1.6.1 (build 7)

The [reader design review](../docs/READER_DESIGN.md) records four perspectives, screenshots, performance samples and outstanding accessibility checks. Run the isolated manual renderer for preference restoration, 2,200 adjacent selections and 33 native captures. The toolbar now groups type and density under Reading Options. Watchlist creation is under Save Filters and Watch for Changes. No schema change or new dependency.


## 2026-12-15: Claude, flagship cycle 2 (1.6.0, build 6)

- **Start:** df1eb9a (1.5.0), clean tree. Baseline and results in [TEST_HISTORY](TEST_HISTORY.md) and [PERFORMANCE_BASELINE](PERFORMANCE_BASELINE.md). UI audit checklist in [DESIGN_DECISIONS](DESIGN_DECISIONS.md).
- **Reliability:** seen-cache `markBatch` is all-or-nothing and never leaves a transaction open; `seen.sqlite` opens lazily; bridge rejects non-loopback `Host`; SQLite text binds use the byte length; `library()`/`editorial()` are read-only transactions.
- **UI:** toolbar search (⌘F), inspector (⌃⌘I), J/K/Space, ⌘S save, ⌘+/⌘−/⌘0, ⌘4–⌘9, window title/subtitle, scene restoration, pinned attribution on Reports/Timeline, Share, text styles, scaled reading measure, immediate first refresh with determinate progress, 11 starter desks.
- **Install:** `scripts/install.sh` (tested only into scratch). The lead installs into /Applications.
- **Not done / needs a person:** live keyboard and VoiceOver checks, time to first populated feed on a real network, memory attribution. See [IMPROVEMENT_BACKLOG](IMPROVEMENT_BACKLOG.md).
- **Side effects outside the repo:** test-namespaced preference domains `ai.shadowfetch.wireshadows.test.<hash>` were created in `~/Library/Preferences` by launching the app with temp `WIRESHADOWS_HOME` folders. The real `ai.shadowfetch.wireshadows` domain and library were not touched. Nothing pushed, tagged or released; `build/` and `dist/` untouched.
