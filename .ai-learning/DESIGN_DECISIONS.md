# Design decisions (as found and kept)

- **Bridge token in a 0600 file, not Keychain:** external local agents must read it. `BridgeCredential` creates the file exclusively, refuses links and non-owned files, and replaces it atomically. Agent and provider credentials stay in Keychain. See [LINKS_GROUPING_AND_CREDENTIALS](../docs/LINKS_GROUPING_AND_CREDENTIALS.md).
- **Custom feeds use libcurl, built-in feeds use URLSession:**
  - Custom feeds need the address check at the socket and no redirects.
  - Built-in feeds follow up to five redirects, guarded by `RedirectPolicy`.
  - Since 2026-12-15, `RedirectPolicy` uses the same address policy as the C transport (`ws_feed_public_address`). IPv4-mapped and `64:ff9b::/96` NAT64 addresses are judged by their embedded IPv4 address.
- **Exports never replace an existing file:** they use `O_EXCL|O_NOFOLLOW`. Since 2026-12-15 a failed write also removes the inode the call created, after checking that device and inode still match.
- **Group repairs are append-only receipts with idempotent operation IDs.** A split moves every `members` row whose canonical form matches a selected source.

## 1.6.0 flagship UI audit (2026-12-15, cycle 2)

Checklist: gap → fix → how verified. "Render" means `tests/manual/render.sh` PNGs (light and dark) were inspected; "harness" means `tests/test_integrity.py::test_reader_keyboard_restoration_and_inspector_logic`; "by hand" items were not possible in this session.

Already met before this cycle (verified in code): three-column `NavigationSplitView` with `List(selection:)`, `.listStyle(.sidebar)`, section headers, SF Symbols and count badges; unified toolbar; `MenuBarExtra`; `Settings` scene with a `TabView` of grouped `Form`s; `ContentUnavailableView` empty states; `confirmationDialog` for Mark Page Read; context menus on rows; semantic colours; no forced dark theme; no `withAnimation` calls (so nothing to gate on Reduce Motion).

- [x] Search was a custom field inside the list column → `.searchable(placement: .toolbar)` bound to `ReaderModel.search`, ⌘F sets `searchPresented`. Typing from any section opens Search and keeps the text. Verified: typecheck, `test_macos_v140` updated; presenting the field with ⌘F needs a person (by hand).
- [x] No inspector → `.inspector(isPresented:)` with `StoryInspector` (publisher, source health, dates, revision, research state), toolbar button with `.help`, `InspectorCommands` for ⌃⌘I. Verified: render (`inspector-light/dark.png`), health mapping in harness.
- [x] No J/K/Space → `ReaderKeyMonitor` (local key monitor scoped to the reader window). Skips while a text field/field editor is first responder, while a sheet or panel is up, and Space when a button has focus (Full Keyboard Access). Space pages the story column and moves to the next story at the end. Verified: decision table and paging maths in harness; real key presses need a person (by hand).
- [x] Save was ⌘B → ⌘S (File's Back Up Research has no shortcut, so no clash). Verified: typecheck; menu by hand.
- [x] No text-size commands → View → Bigger/Smaller/Actual Size (⌘+, ⌘−, ⌘0), plus ⌘= via the key monitor. Clamped 13–24 and persisted at once. Verified: harness.
- [x] ⌘1–⌘3 only → ⌘4 Search, ⌘5–⌘9 first five enabled desks. Verified: typecheck.
- [x] Window title was always "WireShadows" → title is the section, subtitle the selected publisher (or count / Refreshing…). Verified: typecheck; by hand.
- [x] No restoration → `@SceneStorage` for section and inspector visibility (Search is not restored, so the app never opens on an empty query). Verified: storage key round trip in harness.
- [x] Attribution disappeared on Reports/Timeline → pinned source bar with publisher, host and Open Original on those tabs. Verified: render (`compare-*.png`).
- [x] Share only in toolbar → Share in the action bar and the context menu. Verified: typecheck.
- [x] Fixed font sizes (list header 23 pt, row title 15 pt, report title 19 pt, welcome 37 pt, filter icons) → text styles (`.title2`, `.body`, `.title3` + `.fontDesign(.serif)`, `.largeTitle`). The reader headline/excerpt keep the user's chosen point size on purpose. Verified: render.
- [x] Fixed 680-pt reading measure → `readerSize × 40` (about 70 characters). Verified: render.
- [x] First launch ended on an empty list until the 2 s auto-refresh grace, with an indeterminate spinner → Start Reading with "Get stories now" refreshes immediately; determinate `ProgressView` "n of N desks". New libraries start with 11 general desks (`Desk.starter`), Markets/Polymarket/Weather opt-in. Verified: starter set in harness; time to a populated feed on a real network was not measured.
- [ ] Settings window is a fixed 704×590 frame → kept (macOS settings windows are conventionally fixed); revisit if panes grow.
- [ ] Accessibility automation: an offscreen accessibility-tree audit returned zero elements (SwiftUI builds the tree lazily for real AX clients), so it was removed rather than reported as a pass. VoiceOver order, hit targets and Increase Contrast need a person.

## First batch: triage (2026-12-15)

- **Undo instead of confirmation for bulk read marks.** The receipt records each story's previous `read_at`/`read_revision`. Undo restores only rows that still carry the bulk mark, so a later manual mark wins. Redo re-marks only rows still in their restored state at the same revision.
- **Event boundary.** Bulk marks skip stories whose `event_seq` exceeds the `events` AUTOINCREMENT high-water mark read with the list, so a revision that lands between loading and pressing ⌘K stays unread.
- **Unread filter and delayed marking.** The old code skipped marking under Unread to stop the row vanishing. Now it marks and passes the ID as `ReaderQuery.keep`, so the row stays until the selection moves and leaves on the next reload. A manual M or Mark Read still removes the row at once, as before.
- **Single keys follow the J/K gate.** M, S, O and N fire whenever J and K do: reader window key, no sheet or panel, no text field or field editor first responder, no modifiers. They also work with focus in the reader pane, so behaviour matches J and K. M and S are ignored while a write is saving, so a double press never acts on stale state.
- **Mark-on-select default.** Only `beginProfile` for a fresh, non-recovered start without an imported value turns it on. `init` keeps reading the saved value, and an existing library without the key stays off.
- **`StoryStore.markPageRead` stays** for its revision-pinned semantics and test, but no UI calls it.
