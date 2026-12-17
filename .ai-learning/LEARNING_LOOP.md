# WireShadows continuous review

**[Round 13 · Search and recovery](CRUCIBLE_2026-12-17_R13.md)** · Reopen a saved query during a large external edit. Time the first visible result, change the filter mid-rebuild and check selection and stale rows. Compare cold setup with warm search separately.

**[Round 13 opening pass](CRUCIBLE_2026-12-17_R13.md)** · Reopen a saved query while new reports arrive. Time a search correction and verify the selected story remains visible without stale results.

**Round 12 · 1.8.1 build 19** · [Review](CRUCIBLE_2026-12-17_R12.md). Show progress or results during a long rebuild and time the five core jobs for new and returning users. Repeat the rebuild while a feed refresh writes continuously and record the longest writer wait.

**Round 11 · 1.8.1 build 18** · [Review](CRUCIBLE_2026-12-17_R11.md). Interrupt a large live reindex and retry while another process merges stories. Verify rollback, saved state and a matching first page after retry.

**Round 10 · 1.8.1 build 17** · [Review](CRUCIBLE_2026-12-17_R10.md). Refresh live while an upgraded library is open, then reopen it. Measure the one-time rebuild at 30,000 stories and decide whether it needs progress feedback.

**Round 9 · 1.8.1 build 16** · [Review](CRUCIBLE_2026-12-17_R9.md). Exercise upgrade, live updates and restore across two application versions. Compare search results against the authoritative rows and check saved and unread state.

**Round 8 · 1.8.1 build 15** · [Review](CRUCIBLE_2026-12-17_R8.md). Compare a library with stale titles and merged reports against authoritative payloads. Verify order, saved state, open target and latency on reopen.

**Round 7 · 1.8.1 build 14** · [Review](CRUCIBLE_2026-12-17_R7.md). Measure cold and warm reopen with missing, stale and merged catalog entries separately. Preserve saved and read states and verify ordered results against authoritative stories.

**Round 6 · 1.8.1 build 13** · [Review](CRUCIBLE_2026-12-17_R6.md). Time database open, index preparation and first page separately at 30,000 stories. Compare p95 across fresh libraries and verify saved IDs and result order before accepting a speedup.

Run `python3 -B .ai-learning/loop.py` from the project root to see the next experiments. Start with the first unresolved user risk. Read the cited evidence and [existing lessons](LEARNINGS.md) before changing code. Priority reflects the latest evidence for each case. This plan is separate from the two human scorecards.

## Run a review

1. Repeat the failure or measure a baseline with generated data and isolated storage. Record hardware, load, build and the success condition. Keep credentials, local paths and personal media out of notes.
2. Add a failing regression, make one change and repeat it. Check a neighboring workflow for unintended effects. Preserve failed approaches and the reason a change helped or was rejected.
3. Record the results in a new Markdown file here. Separate direct observations from explanations that still need testing. Include the command, fixture size, distribution, limitations, rollback condition and next comparison.
4. Run `python3 -B .ai-learning/loop.py --draft` and save stdout as a new JSONL draft in workspace scratch. It clears values, results and evidence, carries forward planned experiments and sets the checked-out revision. Use the revision actually tested and describe any uncommitted change in the note.
5. Complete each row. Cite a local Markdown filename in `evidence`. Record a nonnegative measurement or `null` when unmeasured. Set status to `blocked`, `regressed`, `open`, `pending` or `passed`. Give a specific lesson, next intervention and check that could rule it out. Add a new case on its own row when a different risk emerges.
6. Run `python3 -B .ai-learning/loop.py --append "$DRAFT"` with DRAFT pointing to the reviewed file. Inspect the Git diff and rerun the plan. Keep the notes and measurements in the same commit. CI validates structure and runs the regression tests. It does not certify that an observation is true.

## How results change the next run

Each blocked fixture stays visible until a measured pass matches its metric, unit, direction and fixture. A pass on a second fixture cannot clear the first. Use the listed round and note to recover the original conditions. A numerical change in the wrong direction prompts a repeat under matched conditions. It does not prove a regression by itself. A changed metric, unit, direction or fixture suppresses the delta. Use a new fixture label for a different workload, test duration, sample size, host class or profile. Do not remove or rename a case to clear its history. Keep skipped cases pending. Only humans assign product and release scores.

## Five experiments from round 4

| Pass | Improvement to investigate | Check before adopting it |
| --- | --- | --- |
| Destruction | Interrupt a synthetic notes edit before and after commit, then reopen offline. | Compare the recovered text and saved flag with the last acknowledged edit. |
| Reconstruction | Rebuild a copy of the index while retaining the original store. | Assert identical story IDs, revision links and saved notes before switching copies. |
| Acceleration | Benchmark rare and absent queries at 10k and 30k stories before adding indexes. | Reject a faster query if it changes result ordering or paging. |
| Refinement | Return focus to the same headline after dismissing Filters or undoing a bulk action. | Check the spoken headline and row index with VoiceOver in compact view. |
| Certification | Start from the last public library schema with a saved search and no network. | Open a revision and export notes after upgrading in a separate account. |

[Round 4 evidence](CRUCIBLE_2026-12-16_R4.md) · [Append-only observations](experiments.jsonl) · [Open work](IMPROVEMENT_BACKLOG.md)

## Five experiments from round 5

[Evidence and remaining risks](CRUCIBLE_2026-12-16_R5.md). Run the ranked plan first to see any earlier blockers.

| Pass | Next experiment | Decision check |
| --- | --- | --- |
| Destruction | Interrupt a database write with a generated draft twice, once before commit and once after. | Check that reopening restores either complete revision and preserves the saved story ID. |
| Reconstruction | Restore one damaged index from a copied database and repeat the lost-save case. | Compare saved flags, notes and article counts before discarding the damaged copy. |
| Acceleration | Split rare search by cold index creation, warm lookup and story text retrieval at 10k and 30k items. | Accept a change only if rare and absent query p95 improve without slowing the default desk. |
| Refinement | Press Command-F while a filter is open, clear the search, then undo a save. | Confirm focus and scroll position return to the same headline by stable ID. |
| Certification | Upgrade a library containing saved filters offline and restart twice. | Verify the migration is idempotent and leaves the old library recoverable. |
