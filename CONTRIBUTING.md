# Contributing to WireShadows

Use a native Apple Silicon Mac, a Swift toolchain with the macOS 14 SDK or newer, and Python 3.12 for the reference tests. Keep macOS 14 availability, opt-in connections and offline use intact. Preserve the [MIT license](LICENSE) and third-party notices.

## Development setup

Build the app first. The tests use synthetic data, loopback servers and historical compatibility fixtures. Use a fresh test home and never point a test at a real news library.

```sh
./build.sh --arch arm64
python3.12 -m venv .venv
.venv/bin/python -m pip install --require-hashes -r tests/reference/requirements.lock
.venv/bin/python -m pip install pytest
work="$(mktemp -d)"
export WIRESHADOWS_HOME="$work/native"
export AGENT_NEWSBOT_HOME="$work/reference"
.venv/bin/python -m pytest -q tests
```

The second home variable is for the historical test implementation. WireShadows uses only `WIRESHADOWS_HOME` and derives an isolated preferences and Keychain namespace from the path. For a manual offline profile, use `.venv/bin/python tests/manual/seed_reader.py "$work/demo"` and run the bundle executable directly with `WIRESHADOWS_HOME="$work/demo"`. Keep the demo separate from normal use. Use a different port for bridge testing.

- With the original Git history available, run `WIRE_LEGACY_TEST=1 .venv/bin/python -m pytest -q tests/test_legacy_native.py` to compile the 1.4 Mac writers and check backup, import, alerts, approvals and cursor reconciliation.
- Run `WIRE_LOAD_TEST=1 .venv/bin/python -m pytest -s tests/test_reader_load.py` for the larger database benchmark.
- Run `PYTHON="$PWD/.venv/bin/python" bash tests/manual/render.sh "$work/screens"` in a logged-in Mac desktop session to capture synthetic light, dark, narrow and first-launch views.
- Use `python3 tools/package_release.py --output /absolute/path/to/a/new/folder` only after a clean, committed build. The local packager does not upload anything.

## Changes worth testing

- For a data change, verify upgrade, interruption, restore, aliases, group repair, saved work, approvals and consumer checkpoints. Keep migrations additive. Preserve journal identity and immutable revisions.
- For feeds, include a small synthetic RSS or Atom fixture, malformed input, disabled and unavailable states, a retry case and a source inventory update. Do not commit a private URL, raw publisher feed or licensed dataset.
- For UI changes, test keyboard focus, VoiceOver labels, light and dark mode, a narrow reader, an empty library, offline refresh and a large retained library.
- For a bridge change, test discovery, authentication, error contracts, bounded output, generation fencing and idempotent retries against the [v1 contract](docs/API_CONTRACT.md). A read flag must never acknowledge an event.
- Work in small, reviewable commits. Include what changed, how you tested it and any gaps. Share only synthetic, redacted screenshots and logs.

For a public bug report, describe the Mac architecture, macOS version, app version, reproduction steps, expected and observed behavior. For private reports, follow [security guidance](SECURITY.md).
