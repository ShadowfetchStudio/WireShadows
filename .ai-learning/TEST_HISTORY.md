# Test history

| Date | Commit | Command | Result |
| --- | --- | --- | --- |
| 2026-12-15 | 76c4067 (baseline) | full suite, legacy and load enabled, isolated homes, scratch build | 524 passed, 0 failed, 0 skipped. Build: 0 warnings |
| 2026-12-15 | this session | same command | 528 passed (4 new: split membership in python and swift, private export failure, redirect address policy), 0 failed. Build and harness typecheck: 0 warnings |

The new regression tests failed before their fixes:

- **Split membership:** both runtimes left `members` rows on the parent story.
- **Private export:** the failed write left a file behind and the retry failed.
- **Redirect policy:** the old `isPublicHost` returned `true` for all 12 new private cases, checked with a standalone copy.

Not run in this session:

- `tests/manual/render.sh`, which needs a logged-in desktop session for screenshots.
- `tools/package_release.py`, which needs a clean committed tree and produces release artifacts.
- Live provider or network checks; the suite uses fixtures and loopback servers.
- Any runtime test on macOS 14.
