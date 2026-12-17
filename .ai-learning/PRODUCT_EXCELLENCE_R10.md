# WireShadows · ShadowCode Product Excellence Score

**Hypothesis** — Can readers identify what changed without reading duplicate coverage?

Baseline `6e38391` to 1.8.1 build 17. [Measurements and limitations](CRUCIBLE_2026-12-17_R10.md).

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
| Reliability | 15 | 12 | Round 9 baseline | 13 | Upgrading a library from build 15 or earlier now rebuilds every search entry once, so stories changed before the update can be found by their current text. |
| Performance | 15 | 4 | Prior launch samples | 4 | No matched improvement established |
| Visual craftsmanship | 10 | pending | | pending | |
| Distinctive value | 10 | pending | | pending | |
| Accessibility | 5 | 1 | Named controls | 1 | Repeated AX checks, full keyboard and speech pending |

## Review record

[Feedly Power Search](https://docs.feedly.com/article/78-how-can-i-search-within-my-feedly) lets readers find articles they have already collected. WireShadows now rebuilds stale local search entries automatically on upgrade without another download or manual rebuild. A timed comparison remains pending.

- Engineering evidence comes from [round 10](CRUCIBLE_2026-12-17_R10.md). The backup tool in build 15 and earlier rejects a library opened by build 16 or later, so a downgrade needs a backup made by the newer app. The one-time rebuild adds about four seconds at 30,000 stories without a progress message. Live refresh before reopening remains open.
- Design sample covers one repeated interaction. Command-F reached Search stories.
- Clean-account and returning-user timing for all five jobs, appearance review and comparative evidence remain pending. The product score stays partial.
