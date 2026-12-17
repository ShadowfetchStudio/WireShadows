# WireShadows · ShadowCode Product Excellence Score

**Hypothesis** — Can readers identify what changed without reading duplicate coverage?

Baseline `fac9440` to 1.8.1 build 15. [Measurements and limitations](CRUCIBLE_2026-12-17_R8.md).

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
| Reliability | 15 | 10 | Round 7 baseline | 11 | The first reader index now rejects a story whose stored key differs from its payload ID, including stories outside the selected filter. |
| Performance | 15 | 4 | Prior launch samples | 4 | No matched improvement established |
| Visual craftsmanship | 10 | pending | | pending | |
| Distinctive value | 10 | pending | | pending | |
| Accessibility | 5 | 1 | Named controls | 1 | Repeated AX checks, full keyboard and speech pending |

## Review record

[Feedly Power Search](https://docs.feedly.com/article/78-how-can-i-search-within-my-feedly) lets readers find articles they have already collected. WireShadows now restores missing local search entries automatically without another download or manual rebuild. A timed comparison remains pending.

- Engineering evidence comes from [round 8](CRUCIBLE_2026-12-17_R8.md). A mismatch requires restoration of the original story. There is no guided repair yet. Stale catalog fields on otherwise valid rows and large-library startup still need tests.
- Design sample covers one repeated interaction. Command-F reached Search stories.
- Clean-account and returning-user timing for all five jobs, appearance review and comparative evidence remain pending. The product score stays partial.
