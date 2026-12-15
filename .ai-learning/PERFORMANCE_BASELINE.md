# Performance baseline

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
