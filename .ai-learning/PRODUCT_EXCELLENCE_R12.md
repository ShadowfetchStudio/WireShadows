# WireShadows · ShadowCode Product Excellence Score

**Hypothesis** — Can readers identify what changed without reading duplicate coverage?

Baseline `6082ef6` to 1.8.1 build 19. [Measurements and limitations](CRUCIBLE_2026-12-17_R12.md).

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
| Reliability | 15 | 14 | Round 11 baseline | 14 | An interrupted rebuild keeps finished work and lets other writers save between slices. No user trial yet. |
| Performance | 15 | 4 | Prior launch samples | 4 | The first search after a large external edit still takes about three seconds |
| Visual craftsmanship | 10 | pending | | pending | |
| Distinctive value | 10 | pending | | pending | |
| Accessibility | 5 | 1 | Named controls | 1 | Repeated AX checks, full keyboard and speech pending |

## Review record

[Feedly Power Search](https://docs.feedly.com/article/78-how-can-i-search-within-my-feedly) lets readers find articles they have already collected. WireShadows keeps its local search current after another writer changes stories. Typing a new search no longer discards the rebuild already done. A timed comparison remains pending.

- Engineering evidence comes from [Round 12](CRUCIBLE_2026-12-17_R12.md). The first search after a large external edit still takes about three seconds without progress. Writers that poll are not guaranteed a turn between slices. Older backup readers may refuse this schema.
- No new design sample this round.
- Clean-account and returning-user timing for all five jobs, appearance review and comparative evidence remain pending. The product score stays partial.
