# WireShadows · ShadowCode Product Excellence Score

**Hypothesis** — Can readers identify what changed without reading duplicate coverage?

December 15, 2026 · f25f5d0 → improve/first-batch · Apple M6, macOS 27.2.1. Implementer pass by Claude on synthetic fixtures (105-story paging library, 8-story journals). No human sessions. The [1.7.1 review](PRODUCT_EXCELLENCE_1_7_1.md) stays the reference for the before column.

## Five workflows

None of the five jobs was rerun for this change, so every cell stays pending. The change targets a triage job outside the five, recorded below as simulated action counts from the code paths and `tests/test_reader_load.py::test_triage_queue_bulk_marks_undo_next_unread_and_kept_row`.

| Task | New before | New after | Returning before | Returning after |
| --- | --- | --- | --- | --- |
| Choose desks and find a relevant story | pending | pending | pending | pending |
| Scan headlines and save a story | pending | pending | pending | pending |
| Compare two reports and identify their sources | pending | pending | pending | pending |
| Follow a revision and locate the change | pending | pending | pending | pending |
| Find a saved story offline and recover its notes | pending | pending | pending | pending |

Supplementary triage job, simulated: catch up on a 105-story view, then reach the one unread story on page 3. Before: sort menu → Mark Page Read… → confirm, three times with two page changes (11 actions), and finding the unread story needs paging and scanning. After: ⌘K (1 action, undoable with ⌘Z or the banner), and N jumps to the next unread story across pages (1 action). Delayed marking on selection is now on for new libraries and also works under the Unread filter. Human timing and error rates are unmeasured.

## Evidence and points

Feature count earns 0 points. Give each score a reason and a reproducible reference.

| Category | Cap | Before | Before evidence | After | After evidence |
| --- | ---: | ---: | --- | ---: | --- |
| Workflow efficiency | 25 | 21 | 1.7.1 review after column | pending | Fewer simulated triage actions only. The five jobs were not rerun |
| Usability | 20 | 17 | 1.7.1 review after column | pending | Undo replaces a confirmation. N, M, S, O are in the Reader menu, tooltips and Help. Discovery untested with people |
| Reliability | 15 | 13 | 1.7.1 review after column | 13 | Queued writes no longer drop a delayed read mark. Undo restores the exact marks. 541 automated tests. Live use pending |
| Performance | 15 | 13 | 1.7.1 review after column | pending | Bulk marks use one set-based statement. Not measured on a large library |
| Visual craftsmanship | 10 | 9 | 1.7.1 review after column | pending | New header button and banner not rendered or reviewed |
| Distinctive value | 10 | pending | No comparative user study | pending | Mark All, Mark Older and next unread match common reader conventions. No comparison run |
| Accessibility | 5 | 3 | 1.7.1 review after column | pending | Banner posts a VoiceOver announcement. Keyboard path added. VoiceOver and focus unverified |

## Review record

- Engineering, failure tests and performance — two full suite runs and a warnings-as-errors build. See [TEST_HISTORY](TEST_HISTORY.md). Large-library timing of Mark All is pending.
- Product design, native fit and accessibility — pending. ⌘K follows NetNewsWire. Single letters skip text fields, sheets and modifier chords.
- First use with clean settings and a returning user — pending. Unit checks cover the new-library default and unchanged saved preferences.
- Alternative, comparable task, source and date — pending.
- Security or data-loss blockers and distribution checks — none found. Bulk marks change read state only, and undo leaves newer user marks alone.
- Biggest remaining friction, discarded approach and next experiment — Mark All has no confirmation, so test whether readers notice the banner. Keeping the Unread filter from marking was discarded in favor of keeping the row until the selection moves. Next, time catch-up with a person on a large library.
