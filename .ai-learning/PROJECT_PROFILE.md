# Project profile

**Round 12 · 1.8.1 build 19** · [Review](CRUCIBLE_2026-12-17_R12.md). Search entries changed by another writer are now rebuilt in short committed slices. A search interrupted by the next keystroke keeps the finished work, and another process can save between slices instead of waiting for the whole rebuild.

**Round 11 · 1.8.1 build 18** · [Review](CRUCIBLE_2026-12-17_R11.md). An open library now refreshes affected search entries when another writer changes a story. The reader no longer needs to quit and reopen to see the correction.

**Round 10 · 1.8.1 build 17** · [Review](CRUCIBLE_2026-12-17_R10.md). Upgrading a library from build 15 or earlier now rebuilds every search entry once, so stories changed before the update can be found by their current text.

**Round 9 · 1.8.1 build 16** · [Review](CRUCIBLE_2026-12-17_R9.md). On reopening a reader library, search now reindexes stories changed by another local writer, even when the timestamp stayed the same.

**Round 8 · 1.8.1 build 15** · [Review](CRUCIBLE_2026-12-17_R8.md). The first reader index now rejects a story whose stored key differs from its payload ID, including stories outside the selected filter.

**Round 7 · 1.8.1 build 14** · [Review](CRUCIBLE_2026-12-17_R7.md). Build 14 restores missing search entries from local evidence when a library reopens.

**Round 6 · 1.8.1 build 13** · [Review](CRUCIBLE_2026-12-17_R6.md). Forced writer exits on either side of a commit preserved the expected note, bookmark and version. Reader tests now scale to 30,000 stories.

**Round 5 · 1.8.1 build 13** · [Review](CRUCIBLE_2026-12-16_R5.md). Repeated reader tests covered paging, search, save and undo on 10,000 generated articles.

The menu bar now announces WireShadows instead of Radio. Local ad hoc builds enable hardened runtime. See [round 4](CRUCIBLE_2026-12-16_R4.md) for the staging checks and open risks.

**WireShadows 1.8.1 build 13 · source candidate · December 16, 2026.** [Round 4 evidence](CRUCIBLE_2026-12-16_R4.md). Public distribution remains blocked. No change to existing release downloads.

- **Product:** WireShadows 1.8.1 (build 13), a native Mac news reader and research workstation. It continues Agent News Bot 1.4.0; the owner now starts with a fresh library, so nothing may depend on an Agent News Bot install. See [README](../README.md).
- **Platform:** Apple Silicon only (`arm64-apple-macos14.0`), macOS 14 minimum. `build.sh` rejects every other architecture.
- **Stack:** about 11.6k lines of SwiftUI/AppKit in `Sources/` plus a libcurl feed transport in `Sources/Native/FeedTransfer.c`. Local SQLite through the C API. There is no Xcode project or SwiftPM package; `build.sh` calls `swiftc` directly.
- **Python:** 3.10+ recovery helpers in `tools/recovery/`, bundled into the app. The test-only historical reference implementation lives in `tests/reference/agent_newsbot`.
- **License:** MIT. Third-party notices are in `Resources/vendor/`.
- **Remote:** ShadowfetchStudio/WireShadows, branch `main`. Pushing, tagging and releasing need the owner's go-ahead.

## Build and test

Build into a scratch folder so the owner's `build/` is left alone:

```sh
WIRE_BUILD_ROOT=/path/to/scratch ./build.sh --arch arm64
```

Run the full suite with isolated homes. This matches the CI invocation in `.github/workflows/ci.yml`:

```sh
python3 -m venv /scratch/venv
/scratch/venv/bin/python -m pip install --require-hashes -r tests/reference/requirements.lock pytest
mkdir -p /scratch/tmp   # TMPDIR must exist, or swiftc/clang fail and ~200 tests error
WIRESHADOWS_HOME=/scratch/home/native AGENT_NEWSBOT_HOME=/scratch/home/reference \
WIRE_TEST_RESOURCES=/scratch/WireShadows.app/Contents/Resources \
WIRE_LEGACY_TEST=1 WIRE_LOAD_TEST=1 TMPDIR=/scratch/tmp \
/scratch/venv/bin/python -m pytest -q tests/ -p no:cacheprovider --basetemp=/scratch/pytest
```

- **Swift harness:** pytest compiles all of `Sources/` except `App.swift`, together with `tests/IntegrationHarness.swift` and `tests/*Workflow.swift`, once per session. See `compile_native` in `tests/test_worldmonitor.py`.
- **C tests:** `tests/FeedTransferTests.c` is compiled and run by `tests/test_custom_feeds.py`.
- **Dependencies:** none beyond the hashed lock file and pytest.

More detail: [CONTRIBUTING](../CONTRIBUTING.md), [VALIDATION](../docs/VALIDATION.md).

## Install

`INSTALL_DIR=/some/scratch/folder scripts/install.sh` builds into a temp `BUILD_ROOT`, signs with the Apple Development identity whose certificate OU is `MJ53Q33F9P` (else ad hoc), verifies, and swaps the app in atomically. Only the owner or lead installs into `/Applications`.

## Screens

`PYTHON=<venv python> bash tests/manual/render.sh <new folder>` renders the welcome screen (fresh and legacy), reader panes, inspector and settings in light and dark, plus sheets. It runs offscreen without screen-recording permission.
