# WireShadows 1.7.0 engineering review

December 15, 2026 · Apple M6 · macOS 27.2.1 · Swift 6.4 · Python 3.12 · baseline `0220b5a` (1.6.1) → local build 8 `e5b65e9`

**Decision** — Ready for controlled local evaluation. Hold public distribution pending the checks below. This review covers WireShadows. ShadowCode supplies the review standard.

## What changed for readers

| Starting point | Before | After and verification |
| --- | --- | --- |
| Read more than 50 stories | J at index 49 stayed on 49. K could not return across pages. | J selects 50, K returns to 49. The 105-story fixture stops at 104. A second pass caught the missing 750 ms read delay at a page boundary. It applies to keyboard selection when enabled. The page button leaves the story unread. |
| Mark index 17 read in Unread | Selection jumped to 0. | Index 18 takes its place. Removing the last result can step back a page. |
| Open a damaged second page | A failed load could change the page number before rows arrived. | The cursor stack, selection and rows change together after validation. Repairing the fixture and using Retry opens page two. Failed replacement queries clear stale results. |
| Revisit one publisher | Open Search, reveal filters and type the name. | One story-menu command fills the retained source search. This is partial-name matching across reports. The filter strip reveals the restriction. Clear preserves text and quick filters. Keep Only Text resets the scope and filters. |
| Check why a story changed | After opening Timeline, expand the newest row and interpret the fields. | The newest entry is open, with named fields, earlier and updated excerpts and a gap warning when appropriate. This removes one disclosure action in the synthetic two-revision example. |
| Edit a draft | Input could change while a save was pending. Draft generation could replace unsaved work. | Edits pause during save, generation waits for a clean draft and ⌘S targets the editor. The saved version remains the export source. These UI guards have source and render coverage. Live typing during a slow save still needs a manual pass. |

<img src="images/revisions.png" width="432" alt="A revised observatory report with earlier and updated excerpts"> <img src="images/filtered-search.png" width="244" alt="Narrow filtered search with the publisher name and recovery buttons">

## Engineering decisions

1. **Discovery and correctness.** Reproduced the first two failures against the starting implementation. Preserving an ID alone cannot preserve position when filtering removes that ID. Retain an ordinal for writes and bound it to the new page. Keep proposed cursors separate until reads succeed.
2. **Reader and research workflow.** Keep the existing search index, grouping, history and permissions. Use a structured filter request to avoid collisions in concatenated strings. Pass small typed rows across the task boundary. Compare draft fields with their saved values instead of encoding JSON on every keystroke. Ignore outdated length measurements.
3. **Load and persistence.** Reuse a fixed allowed-character set during URL validation. Interrupt obsolete SQLite reads after migration, leaving writes alone. Check binding status and byte lengths on both sides of SQLite. Reject a mismatched payload ID before offering actions. The integrity tests interrupt a long read, check a subsequent write and round-trip embedded NULs. No schema or API contract change.
4. **Polish.** A 305-point empty-state capture exposed vertically drifting controls. Giving the results area available height kept the header and footer stationary. Preserve the established typography, system colors and quiet toolbar. Reuse the approved ten-size icon directly. The package PNG is extracted from that icon.
5. **Final review.** Revisited onboarding, returning profiles, keyboard boundaries, empty searches and failure recovery. Added the delayed-read case and reran acceptance. This was a fresh pass by the implementing reviewer. Independent human review remains open.

## Scope of investigation

The inventory scanned all 68 application Swift files, the C adapter, header and module map, scripts and test sources. Python sources were syntax parsed. Both releases compiled for ARM64. Static checks included forced conversions, synchronous waits and file reads. Focused review covered changed paths and the boundaries below. This is a mixture of source review, automated checks and screen captures. It does not certify every branch, setting or dependency by inspection.

| Boundary | Evidence | Remaining risk |
| --- | --- | --- |
| App, launch, restoration, settings, menu bar, appearance and commands | Fresh and legacy welcome, import review, theme, compact list, size restoration, guide and notification captures | Keyboard focus, menu-bar use, real permissions prompts, long sessions |
| Engine, built-in clients, RSS, custom feeds, transport and coverage | Fixture ingestion, freshness, retries, source management, feed editor and OPML review | Live provider changes, real refresh latency, built-in redirect address validation |
| SQLite journal, grouping, alerts, editorial, revision history, snapshots | Compatibility and recovery suites, cancellation, corrupt row, draft, paging and version guards | Review forced dictionary casts in group repair and editor boundaries. Check source-health recovery before changing journal mode. |
| Reader, inspector, digest, compare, library and editor | 33 baseline and 35 candidate native captures including light, dark, narrow, large type, publisher and empty filters. Both render runs exercised 2,200 adjacent selections on 12 stories. | Offscreen captures omit some native chrome. Research Library still requires a 1,000-point window. The full editor tab order needs live confirmation. |
| Agent bridge, consumers, credentials and integrations | Local contract tests, historical client checks, review-only handoff preview | Main-thread Keychain calls and blocking bridge coordination need profiling. No real account or remote handoff used. |
| Recovery, installation and distribution | Isolated legacy profile and standalone helper checks, verified ZIP and source archive, staged update | Sonoma runtime, interrupted physical-volume writes, trusted distribution and hosted CI |

[Dependency review](DEPENDENCIES.md) covers Apple frameworks, system SQLite and libcurl, the pinned local parser and its Apache/MIT notices. The parser checksum and bundled notices were verified. Optional recovery uses Python. No new SDK, service, entitlement or shared framework was added. Archive validation checks tracked contents, private filename patterns, links, metadata, static resources and the extracted signature. These checks cannot detect every possible embedded secret.

## Performance

The last paired run began after pytest finished. Each version ran four fresh harness processes per query in alternating order, with 40 reads each. The same temporary journal held 10,000 stories, 100,000 source memberships and 50,000 events, about 307 MiB. All returned IDs and their order matched. Times below are native reader operations, excluding setup, rendering, network and debounce. The Swift harness uses whole-module compilation without release optimization. These results describe the tested code path only.

| Query | Median ms before → after | p95 ms before → after | Median process peak MiB before → after |
| --- | --- | --- | --- |
| Latest | 14.45 → 5.50 | 16.91 → 6.55 | 24.09 → 24.20 |
| Saved | 15.58 → 7.05 | 19.54 → 8.65 | 24.04 → 24.19 |
| Publisher | 14.45 → 5.76 | 16.87 → 7.06 | 24.08 → 24.27 |
| Desk | 14.88 → 5.82 | 16.99 → 6.73 | 24.08 → 24.30 |
| One match | 10.31 → 10.35 | 12.51 → 11.52 | 19.99 → 19.84 |
| No match | 9.51 → 9.35 | 11.00 → 11.23 | 18.91 → 18.95 |

Median latest-page time fell 62%. Median process user CPU for 40 latest reads fell from 0.54 to 0.21 seconds. Two prior paired runs gave 15.28 → 6.15 ms and 13.23 → 5.08 ms. The gain concentrates in pages that decode many stories. No consistent search benefit appeared for zero or one match. No-match p95 rose 0.23 ms in the final run and moved in both directions in prior runs. Peak memory was slightly higher for full pages by up to 0.22 MiB in this run. Recheck these differences before optimizing. There is no evidence of lower overall app memory, improved energy use or faster cold launch.

To repeat, follow [Contributing](../CONTRIBUTING.md) in isolated checkouts with separate pytest `--basetemp` paths. Keep the two trusted `swift-native/integration-harness` binaries. Run `python tests/manual/compare_reader.py <baseline-binary> <candidate-binary>` in the test environment with TMPDIR on a volume with space for the fixture. The script seeds and removes its own journal.

## Engineering assessment

Judgment using this initiative's weights, separate from the [permanent product scorecard](../.ai-learning/PRODUCT_EXCELLENCE.md). Scores are review estimates. No user satisfaction survey was conducted.

| Dimension | Cap | Before | After | Evidence and limit |
| --- | ---: | ---: | ---: | --- |
| Workflow and usability | 20 | 14 | 17 | Reproduced paging and position failures fixed. Publisher search and timeline shorten two paths. Live keyboard testing remains. |
| Reliability and correctness | 20 | 14 | 17 | Corrupt ID rejection, failed read retry, cancellation followed by write, failed installation rollback. No power interruption trial. |
| Performance and efficiency | 15 | 11 | 13 | Four populated queries improved across repeated comparisons. Search and memory caveats above. |
| Engineering and maintainability | 15 | 11 | 12 | Explicit page state and typed projections remove ambiguity. Large stores and loosely typed boundaries remain. |
| Visual design and craftsmanship | 15 | 12 | 13 | Visible filters, steady empty-state layout, revision hierarchy and consistent artwork. Dense library controls remain. |
| Usefulness and innovation | 10 | 7 | 8 | Follow a specific publisher through retained coverage and see the latest change with less navigation. No comparative market claim. |
| Accessibility | 5 | 3 | 3 | More keyboard reach and named controls. No increase without assistive technology verification. |
| **Total** | **100** | **72** | **83** | **Provisional engineering judgment** |

## Acceptance record and open gates

- Baseline passed 531 tests with one skipped because the standalone helper test looked only under build/. It now honors the isolated resource path. The final run passed 536 with no skips in 125.08 seconds, with legacy and load tests enabled. It used the same-version bundled helpers from the first candidate. Seven targeted checks subsequently passed against the final extracted bundle. The final code change concerned keyboard selection only.
- A clean local clone built the optimized app with no reported warnings. Packaging verified the ARM64 slice, minimum OS 14.0, clean commit, ad-hoc signature, byte comparisons, archive allowlists and four SHA-256 entries. The installed icon matched the approved family ICNS. A scratch update replaced a 1.6.1 binary. A separate ZIP extraction supplied the fresh install.
- The two executables stayed alive for four seconds each before intentional termination. The empty profile created no journal before consent. The synthetic returning profile retained 12 stories and SQLite integrity returned ok. The installer refused a running target. Tests with inert bundles and a simulated signature failure covered occupied staging, an unrelated directory, a symlink and rollback. These process checks do not prove live interaction or Gatekeeper acceptance.
- Before distribution, review the outstanding transport issue, exercise macOS 14 on hardware, test the full window with VoiceOver, Full Keyboard Access and Increase Contrast, and run a long reading and refresh session with Instruments. Measure time to first useful headline on a real connection. Verify Developer ID signing, notarization and hosted CI before public release. No push, tag, deployment or change to the installed app was made in this cycle.
