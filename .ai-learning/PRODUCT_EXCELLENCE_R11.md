# WireShadows · ShadowCode Product Excellence Score

**Hypothesis** — Can readers identify what changed without reading duplicate coverage?

Baseline `76cc720` to 1.8.1 build 18. [Measurements and limitations](CRUCIBLE_2026-12-17_R11.md).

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
| Workflow efficiency | 25 | pending | | pending | |
| Usability | 20 | pending | | pending | |
| Reliability | 15 | 13 | Round 10 baseline | 14 | An open library now refreshes affected search entries when another writer changes a story. The reader no longer needs to quit and reopen to see the correction. |
| Performance | 15 | 4 | Prior launch samples | 4 | No matched improvement established |
| Visual craftsmanship | 10 | pending | | pending | |
| Distinctive value | 10 | pending | | pending | |
| Accessibility | 5 | 1 | Named controls | 1 | Repeated AX checks, full keyboard and speech pending |

## Review record

[Feedly Power Search](https://docs.feedly.com/article/78-how-can-i-search-within-my-feedly) lets readers find articles they have already collected. WireShadows now rebuilds stale local search entries automatically on upgrade without another download or manual rebuild. A timed comparison remains pending.

- Engineering evidence comes from [Round 11](CRUCIBLE_2026-12-17_R11.md). Large external edits can make the first refresh slow. Older backup readers may refuse this schema. Concurrent merge and bulk operations need a longer trial.
- Design sample covers one repeated interaction. Command-F reached Search stories.
- Clean-account and returning-user timing for all five jobs, appearance review and comparative evidence remain pending. The product score stays partial.
