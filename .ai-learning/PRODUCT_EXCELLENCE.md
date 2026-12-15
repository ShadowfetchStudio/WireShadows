# WireShadows · ShadowCode Product Excellence Score

**Hypothesis** — Can readers identify what changed without reading duplicate coverage?

Reference revision `3e857d8` · [Reader review](../docs/READER_DESIGN.md). Confirm the baseline at the start of each review.

Use a synthetic feed with repeated coverage and a known revision. Check that the reader identifies the change and can cite the right publisher. Count redundant opens, missed changes and time to the correct answer. The earlier four visual ratings use a different scale.

December 15, 2026 · 0220b5a → e5b65e9 · Apple M6, macOS 27.2.1. [Review and repetitions](../docs/ENGINEERING_1_7.md). The checks below use synthetic model tests and native captures. Human completion, timing and errors remain pending for both cohorts.

## Five workflows

Use the same starting state and success condition across revisions. Record completion, actions, context switches, elapsed time, mistakes and recovery in each cell or linked run log.

| Task | New before | New after | Returning before | Returning after |
| --- | --- | --- | --- | --- |
| Choose desks and find a relevant story | pending | pending | pending | pending |
| Scan headlines and save a story | pending | pending | pending | pending |
| Compare two reports and identify their sources | pending | pending | pending | pending |
| Follow a revision and locate the change | pending | pending | pending | pending |
| Find a saved story offline and recover its notes | pending | pending | pending | pending |

## Evidence and points

Feature count earns 0 points. Give each score a reason and a reproducible reference.

| Category | Cap | Before | Before evidence | After | After evidence |
| --- | ---: | ---: | --- | ---: | --- |
| Workflow efficiency | 25 | 17 | Paging stopped at row 49 in ReaderWorkflow | 20 | Keyboard crosses pages and Timeline saves one disclosure |
| Usability | 20 | 14 | Filter context hidden and failed page could displace selection | 16 | Filter strip, retry and 305-point recovery capture |
| Reliability | 15 | 11 | Baseline passed 531 but failed the added navigation fixture | 13 | 536 pass including invalid ID and rollback |
| Performance | 15 | 11 | Median latest page 14.45 ms | 13 | 5.50 ms in paired harness, search and memory nearly unchanged |
| Visual craftsmanship | 10 | 8 | Baseline Timeline hides the change | 9 | Expanded before and after excerpts and stable empty-state header |
| Distinctive value | 10 | pending | | pending | |
| Accessibility | 5 | 3 | Large type and narrow render checks | 3 | New keyboard route tested at model level, VoiceOver pending |

## Review record

- [Engineering, design, failure and distribution checks](../docs/ENGINEERING_1_7.md) include the fresh welcome view and returning offline library. Security review of redirect handling remains open.
- The duplicate coverage fixture shows an expanded excerpt and two named publishers. Time to correctly identify the change and cite it still needs a participant study and an external comparison.
- The biggest measured interruption was losing position. Remembering only the story ID failed when the row disappeared. Next, test repeated read and save actions with real keyboard focus and VoiceOver.
