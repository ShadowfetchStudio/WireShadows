# Session handoff

## 2026-12-15: Claude (one controlled improvement cycle)

- **Starting point:** Codex's commit 76c4067, clean tree. The baseline is in [TEST_HISTORY](TEST_HISTORY.md).
- **Fixed, each with a regression test written first:**
  1. A group split did not move `members` rows for imported journals with non-canonical source URLs (`GroupRepairStore.swift`, plus the Python reference). Later reports re-attached to the parent story.
  2. `PrivateExport.write` left a truncated file when a write failed, and retrying the same name then failed.
  3. The built-in feed redirect guard allowed special-purpose, NAT64, 6to4 and documentation ranges that the custom feed transport refuses. It now uses `ws_feed_public_address`.
- **Not done:** see [IMPROVEMENT_BACKLOG](IMPROVEMENT_BACKLOG.md). Nothing was pushed, tagged or released. `build/` and `dist/` were not touched.
- **Next agent:** read [AGENT_HANDOFF](../docs/AGENT_HANDOFF.md) for the agent-integration safety rules and [VALIDATION](../docs/VALIDATION.md) for the open release checks.
