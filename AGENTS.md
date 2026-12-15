# Agent notes for WireShadows

- Start with [.ai-learning/SESSION_HANDOFF.md](.ai-learning/SESSION_HANDOFF.md), then [PROJECT_PROFILE](.ai-learning/PROJECT_PROFILE.md) for the exact build and test commands, and the [improvement backlog](.ai-learning/IMPROVEMENT_BACKLOG.md).
- For the agent integration safety rules, read [docs/AGENT_HANDOFF.md](docs/AGENT_HANDOFF.md). For test scope and open release checks, read [docs/VALIDATION.md](docs/VALIDATION.md).
- Build with `WIRE_BUILD_ROOT=<scratch> ./build.sh --arch arm64`. Do not overwrite the owner's `build/` or `dist/`.
- Test with the isolated-home pytest command in [CONTRIBUTING](CONTRIBUTING.md). Create `TMPDIR` first. Never point a test at a real library or at `~/Library/Application Support`.
- Keep Apple Silicon only and macOS 14 minimum. Add no new dependencies. Fix journal behavior in both Swift and `tests/reference` to keep parity.
- Run `git status` before editing. Do not push, tag or release without the owner.

## ShadowCode Product Excellence Score

For product reviews and substantial workflow changes, use the [100-point scorecard](.ai-learning/PRODUCT_EXCELLENCE.md). Preserve prior reviews. Record a baseline and repeat the five jobs for first-time and returning users. Cite evidence for each judgment. Keep untested areas pending and never rescale a partial score. Feature count earns zero. Serious security or data-loss issues block release at any score.
