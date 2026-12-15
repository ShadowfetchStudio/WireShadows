# Learnings

- **`TMPDIR` must exist** before running pytest. If it does not, `swiftc` and `clang` fail inside the session fixture and about 200 tests error with `FileExistsError` on `swift-native`. That error is a symptom, not a product bug.
- **Python version:** this Mac has no `python3.12`. Homebrew Python 3.15.1 installs the locked requirements and passes the suite. CI uses 3.12.
- **`build/WireShadows.app` may already exist** from the owner or another agent. `test_bundled_macos_helpers_run_standalone_if_built` reads it (it only runs `--help`). Build your own copy into `WIRE_BUILD_ROOT` and point `WIRE_TEST_RESOURCES` at it.
- **`build.sh` leaves a `.staging.*` folder** under the output root after every build. That folder holds the previous app, because the script never deletes recursively. Expect them to accumulate.
- **Parity tests:** most journal tests run against both the Swift harness and the Python reference through `journal_runtime`. A behavior fix in Swift usually needs the same fix in `tests/reference/agent_newsbot`, or the `[python]` case fails.
- **Seeding pre-v2 journals in tests:** delete the `canonical-v2` migration row. Otherwise the Python runtime, whose store was created before seeding, skips the member migration. See `test_identity_upgrade_keeps_history_and_old_story_id`.
- **Disk-full writes:** `setrlimit(RLIMIT_FSIZE)` together with `signal(SIGXFSZ, SIG_IGN)` reproduces a failed write deterministically inside the harness process.
