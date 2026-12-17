# Performance baseline

**[Round 13 · Search and recovery](CRUCIBLE_2026-12-17_R13.md)** · On 30,000 synthetic stories (942 MiB), first setup took 4.748 s. Across 25 queries per case, rare search measured 32.1 ms median and 36.4 ms p95. No-match p95 was 28.7 ms. Latest, saved, publisher and desk queries were at or below 7.6 ms p95. In a separate 6,000-entry interruption test, a merge waited 207 ms. Cancellation at 269.4 ms retained 1,822 entries. Retry took 664.2 ms.

**Round 12 · 1.8.1 build 19** · [Review](CRUCIBLE_2026-12-17_R12.md). On the 942 MiB, 30,000-story fixture, the first search after another writer changed every story took a median of 2,965.8 ms before and 3,062.7 ms after, with CPU 2,751.1 and 2,624.1 ms. Another process waiting to write waited 2,636.6 ms before and 90.3 ms after. Five alternating runs overlapped other work.

**Round 11 · 1.8.1 build 18** · [Review](CRUCIBLE_2026-12-17_R11.md). The 10,000-story fixture occupied 307.2 MiB. Initial setup took 1,735 ms. The latest list, rare search and absent search had p95 times of 10.0, 15.1 and 15.4 ms.

**Round 10 · 1.8.1 build 17** · [Review](CRUCIBLE_2026-12-17_R10.md). On the 942 MiB, 30,000-story fixture, reopening with the triggers in place took a median of 46.9 ms before and 44.4 ms after. The one-time upgrade from build 15 took 402.7 ms with build 16, which left stale entries, and 4,624.6 ms with build 17, which rebuilt them. The runs overlapped other work.

**Round 9 · 1.8.1 build 16** · [Review](CRUCIBLE_2026-12-17_R9.md). The 942 MiB fixture took 11.33 s to set up. Latest p95 was 21.6 ms and rare search p95 was 46.7 ms. An absent term reached 167.6 ms. The runs overlapped other work.

**Round 8 · 1.8.1 build 15** · [Review](CRUCIBLE_2026-12-17_R8.md). A 30,000-story run slowed from 2,729.5 to 3,693.5 ms for initial setup under changing load. A second comparison built both harnesses and cloned one fixture in A-B-B-A-B-A order. Median setup across three fresh databases per version was 7,961 ms before and 7,033 ms after. Median rare-query p95 over 25 repetitions per database was 31.15 and 26.82 ms. Ranges overlap. No speed credit is assigned.

**Round 7 · 1.8.1 build 14** · [Review](CRUCIBLE_2026-12-17_R7.md). On a 942 MiB database with 30,000 synthetic stories, rare search p50/p95 was 27.5/32.2 ms and latest-list p95 was 7.2 ms. Initial setup took 4534.4 ms compared with 3511.4 ms previously under different concurrent loads. Rare-query setup on reopening took 8.5 ms, up from 1.7 ms. The integrity scan adds work at open.

**Round 6 · 1.8.1 build 13** · [Review](CRUCIBLE_2026-12-17_R6.md). With WIRE_LOAD_TEST=1, set WIRE_LOAD_COUNT to 10000 or 30000 in tests/test_reader_load.py. Over 25 lookups, rare search p50/p95 rose from 9.2/10.5 ms to 28.2/34.8 ms. Absent search p95 rose from 9.1 to 28.2 ms. The first latest-list setup took 1076.7 and 3511.4 ms respectively. Keep setup separate from warm queries.

**Round 5 · 1.8.1 build 13** · [Review](CRUCIBLE_2026-12-16_R5.md). See the minute samples, app process scans and action timings under Acceleration and Refinement.

## Crucible, December 16, 2026

[Report with loads and methods](CRUCIBLE_2026-12-16.md#performance-and-memory). Tool: `tests/manual/CrucibleStress.swift` (build with `tests/manual/crucible.sh`), synthetic stories, 500-article batches.

| Measurement (p50) | ca3b243 | ed58725 |
| --- | ---: | ---: |
| Ingest batch thread CPU, 10k, two pairs | 490 · 379 ms | 396 · 320 ms |
| Ingest batch thread CPU, 30k, two pairs | 520 · 380 ms | 347 · 304 ms |
| Ingest batch wall, 200k | 850 ms | 833 ms (CPU 383 ms) |
| Latest · unread · common search, 200k | 2.6 · 2.3 · 3.1 ms | 1.9 · 1.9 · 2.4 ms |
| Desk · absent search · rare search, 200k | 164 · 289 · 326 ms | 151 · 259 · 273 ms |
| Mark All · Undo · Redo, 200k | 744 · 1009 · 1758 ms | 760 · 956 · 1679 ms |

The 200k columns are single unpaired runs (baseline load 6, final load 9 → 5 with an endurance run alongside); they show no regression, not a gain. The ingest CPU gain is an estimate of 15–25 % from four pairs under shared load. Half of a batch's time is the durable commit's fsync, which stays (see FAILED_APPROACHES). Queries were not changed.

Launch (scratch `firstwindow` probe, perf lock, load 3.6–8.3): first window median 261 ms for both ad hoc builds on a fresh home (n 9 each), 269 → 272 ms on the seeded library, 309 ms for the hardened, Apple Development–signed RC on a fresh home (cause not isolated). Footprint 31 MiB fresh and 55 MiB seeded at 15 s, CPU under 0.03 % from 5 to 15 s, unchanged.

## 1.7.1 transport and launch

[Methods, samples and limits](../docs/ENGINEERING_1_7_1.md). Median elapsed time for a loopback 2 MiB request fell from 54.83 to 15.19 ms. Gzip fell from 54.73 to 15.29 ms. Separate new installation paths from subsequent launches. The small startup differences do not establish a gain.

## 1.7.0 candidate

[Paired measurements and reproduction](../docs/ENGINEERING_1_7.md#performance) · 160 reads per version per query. Latest median 14.45 → 5.50 ms. Reusing the URL validation set helped full pages. Rare and absent searches need separate profiling. Avoid assuming more indexes would help or treating peak RSS as a leak measurement.

Measured on 2026-12-15 on the development Mac (Apple Silicon, macOS 27.2, Swift 6.4, Python 3.15.1), with synthetic data only.

| Measurement | Result |
| --- | --- |
| `./build.sh --arch arm64` (whole-module, `-O`) | about 34 s wall |
| Full pytest suite (`WIRE_LEGACY_TEST=1 WIRE_LOAD_TEST=1`) | about 100 s wall |

## Reader load test

Command: `WIRE_LOAD_TEST=1 pytest -s tests/test_reader_load.py`. Fixture: 10,000 stories, 307.3 MiB.

| Query | p50 | p95 |
| --- | ---: | ---: |
| latest (setup 837 ms) | 10.5 ms | 10.6 ms |
| rare search | 7.9 ms | 8.0 ms |
| absent | 6.8 ms | 7.1 ms |
| saved | 10.9 ms | 13.6 ms |
| publisher | 10.7 ms | 10.9 ms |
| desk | 10.7 ms | 10.9 ms |

These numbers are much lower than the development-run table in [VALIDATION](../docs/VALIDATION.md#local-performance-runs) (73.9 ms p95 for latest). That table came from a different run, and its harness or settings may differ. Compare like with like before calling anything a regression.

## Launch, idle CPU and memory (2026-12-15, cycle 2)

Tool: `launchprobe` (scratch, not in the repo). It starts the bundle executable with `WIRESHADOWS_HOME=<temp>`, polls `CGWindowListCopyWindowInfo` until the process owns an on-screen window wider than 400 pt, waits 5 s, samples CPU time over 10 s with `ps -o time`, then reads `ps -o rss`. Seeded library: `tests/manual/seed_reader.py` (12 synthetic stories; automatic refresh off, so no network). The Mac was shared with other agents (load average 7–19), so expect noise.

| Measurement | 1.5.0 (df1eb9a) | 1.6.0 |
| --- | ---: | ---: |
| First window, seeded library (median) | 262 ms (n=10, 214–641) | 228 ms (n=7, 194–341) |
| First window, fresh welcome screen (median) | 285 ms (n=3) | 288 ms (n=3) |
| Idle CPU 5–15 s after launch | 0.0–0.1 % | 0.0–0.1 % |
| Resident memory, seeded library (median) | 124 MiB (n=10, 82–153) | 141 MiB (n=7, 101–173) |
| Release build (`build.sh`) | 95 s wall under load, 0 warnings | 40 s wall (install script, signed), 0 warnings |

Launch time and idle CPU did not regress. Memory ranges overlap heavily; the median rose about 17 MiB and is listed in KNOWN_ISSUES until attributed.
