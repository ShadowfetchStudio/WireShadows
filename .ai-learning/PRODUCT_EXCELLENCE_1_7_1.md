# WireShadows · ShadowCode Product Excellence Score

**Hypothesis** — Can readers identify what changed without reading duplicate coverage?

December 15, 2026 · dec4934 → 1e4a854 · M6, macOS 27.2.1. [Engineering evidence and limits](../docs/ENGINEERING_1_7_1.md). The model benchmark was built just before final copy, checkmark and shortcut polish. The prior scorecard remains separate.

## Five workflows

Each cell gives median milliseconds for the corresponding model operations across ten 12-story fixtures. First open and repeat open were separate processes. All checks completed, with no external app switches or retries. This excludes thinking, manual input, tab drawing and onboarding. These are simulated jobs. Human error rates and completion times remain unmeasured.

| Task | New before | New after | Returning before | Returning after |
| --- | --- | --- | --- | --- |
| Choose desks and find a relevant story | 2.07 | 2.10 | 2.09 | 2.11 |
| Scan headlines and save a story | 20.49 | 21.15 | 20.76 | 21.61 |
| Compare two reports and identify their sources | 0.11 | 0.14 | 0.12 | 0.14 |
| Follow a revision and locate the change | 3.06 | 3.33 | 3.04 | 3.11 |
| Find a saved story offline and recover its notes | 2.61 | 2.87 | 2.80 | 2.81 |

The repeatable actions are selecting Science, selecting and saving its lead story, inspecting both reports, viewing the change in a followed report and retrieving another bookmark’s note. The first, second, third and fifth paths keep the same controls. Starting in Today, the old review path used Following → Updates → Timeline. The new path uses ⇧⌘2. Explicit acknowledgment remains separate. The model test sets up a previous follow event and queries the diff on both builds. It cannot measure the two omitted UI actions.

## Evidence and points

Feature count earns 0 points. These are reviewer judgments.

| Category | Cap | Before | Before evidence | After | After evidence |
| --- | ---: | ---: | --- | ---: | --- |
| Workflow efficiency | 25 | 20 | Three actions from Today to the newest followed change | 21 | One command, next pending story stays in Timeline. No timing credit for other jobs |
| Usability | 20 | 16 | A stale publisher filter can hide pending revisions | 17 | Direct review resets filters. Empty state offers a route back. Live discovery pending |
| Reliability | 15 | 13 | Prior 536 tests. Separate redirect lookup and connection | 13 | 537 tests, socket checks, byte cap and cancellation. Live redirect compatibility pending |
| Performance | 15 | 13 | 54.83 ms for local 2 MiB response including process startup | 13 | 15.19 ms, but no consistent startup or local workflow gain and energy unmeasured |
| Visual craftsmanship | 10 | 9 | Previous Timeline hierarchy, theme and narrow checks | 9 | 380-point change card and text labels. Crowded library still open |
| Distinctive value | 10 | pending | No comparative user study | pending | No validated comparison with other readers |
| Accessibility | 5 | 3 | Existing keyboard and large type support | 3 | Checkmarks and new shortcuts. VoiceOver and focus order unverified |

## Review record

- Engineering and failure tests are linked above. The transport gain applies to synthetic full responses.
- Native appearance was reviewed separately on 38 synthetic screens. Filtered Timeline has text indicators for unseen updates.
- Clean startup and seeded reopening were tested separately. Human onboarding, retrieval accuracy and redundant article opens remain open.
- The direct comparison on December 15 used the preceding WireShadows release candidate. External alternatives remain unscored.
- Hold public distribution pending real HTTPS redirect validation, compatibility and signing checks. Serious security or data loss findings block release.
- The main remaining workflow risk is acknowledging more revisions than intended. Test the scope wording with a reader who has several unseen changes. Avoid automatic acknowledgment.
