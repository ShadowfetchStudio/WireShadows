# Agent notes for WireShadows

- Start with [.ai-learning/SESSION_HANDOFF.md](.ai-learning/SESSION_HANDOFF.md), then [PROJECT_PROFILE](.ai-learning/PROJECT_PROFILE.md) for the exact build and test commands, and the [improvement backlog](.ai-learning/IMPROVEMENT_BACKLOG.md).
- For the agent integration safety rules, read [docs/AGENT_HANDOFF.md](docs/AGENT_HANDOFF.md). For test scope and open release checks, read [docs/VALIDATION.md](docs/VALIDATION.md).
- Build with `WIRE_BUILD_ROOT=<scratch> ./build.sh --arch arm64`. Do not overwrite the owner's `build/` or `dist/`.
- Test with the isolated-home pytest command in [CONTRIBUTING](CONTRIBUTING.md). Create `TMPDIR` first. Never point a test at a real library or at `~/Library/Application Support`.
- Keep Apple Silicon only and macOS 14 minimum. Add no new dependencies. Fix journal behavior in both Swift and `tests/reference` to keep parity.
- Run `git status` before editing. Do not push, tag or release without the owner.
