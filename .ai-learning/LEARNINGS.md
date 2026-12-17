# Learnings

**Round 12 · 1.8.1 build 19** · [Review](CRUCIBLE_2026-12-17_R12.md). Search entries changed by another writer are now rebuilt in short committed slices. A search interrupted by the next keystroke keeps the finished work, and another process can save between slices instead of waiting for the whole rebuild.

**Round 11 · 1.8.1 build 18** · [Review](CRUCIBLE_2026-12-17_R11.md). An open library now refreshes affected search entries when another writer changes a story. The reader no longer needs to quit and reopen to see the correction.

**Round 10 · 1.8.1 build 17** · [Review](CRUCIBLE_2026-12-17_R10.md). Upgrading a library from build 15 or earlier now rebuilds every search entry once, so stories changed before the update can be found by their current text.

**Round 9 · 1.8.1 build 16** · [Review](CRUCIBLE_2026-12-17_R9.md). On reopening a reader library, search now reindexes stories changed by another local writer, even when the timestamp stayed the same.

**Round 8 · 1.8.1 build 15** · [Review](CRUCIBLE_2026-12-17_R8.md). The first reader index now rejects a story whose stored key differs from its payload ID, including stories outside the selected filter.

**Round 7 · 1.8.1 build 14** · [Review](CRUCIBLE_2026-12-17_R7.md). Build 14 restores missing search entries from local evidence when a library reopens.

**Round 6 · 1.8.1 build 13** · [Review](CRUCIBLE_2026-12-17_R6.md). Forced writer exits on either side of a commit preserved the expected note, bookmark and version. Reader tests now scale to 30,000 stories.

**Round 5 · 1.8.1 build 13** · [Review](CRUCIBLE_2026-12-16_R5.md). Repeated reader tests covered paging, search, save and undo on 10,000 generated articles.

[Continuous review](LEARNING_LOOP.md) · Run `python3 -B .ai-learning/loop.py` for the current priorities, evidence and next experiments.

## Crucible (2026-12-16)

- **A byte check for `<!DOCTYPE` only works for ASCII-compatible encodings.** libxml2 honours a declared UTF-7 or IBM037 encoding (and detects EBCDIC from the first bytes), where markup uses other bytes. Gate the declared encoding and the first byte, and abort from the `XMLParserDelegate` DTD callbacks as a second layer.
- **Classify SQLite damage at the source.** `SQLITE_CORRUPT` and `SQLITE_NOTADB` appear only when a damaged page is read, so Mark All once succeeded on a journal whose `stories` root was garbage. Remember the damaged file by device and inode and refuse writes to it.
- **Apple's SQLite defaults:** WAL with `synchronous=NORMAL` and `checkpoint_fullfsync=1`. Each `withDB` close checkpoints, which is where ingest spends about half its time (`unixSync` in `sqlite3WalDefaultHook`).
- **Swift async `main` doesn't drain autorelease pools between awaits.** Run measured work in `Task.detached`, or wrap it in `autoreleasepool`, before calling anything a leak.
- **`cond ? Color.accentColor : .secondary` is `Color.secondary`,** while `.foregroundStyle(.secondary)` alone is hierarchical and draws much lighter on a borderless button. Two neighbouring toolbar icons looked enabled and disabled for that reason.
- **libcurl accepts a truncated gzip body** when `Content-Length` matches; the XML parser rejects the result. Test that layer, not the transport, for truncation.
- **`hdiutil attach` was denied** in the agent sandbox; `diskutil image attach --mountOptions nobrowse` mounted a scratch disk image for disk-full tests, and `hdiutil detach` released it.
- **Stress tools live in `tests/manual/`:** `crucible.sh` builds `CrucibleStress` (scale, concurrent, writer/verify, corrupt-open, feeds, endurance) and the loopback transport fuzzer. All refuse to run without a test `WIRESHADOWS_HOME`. `crucible_endurance.sh` is the ready 8 h run (480 minutes).
- **Compare launch times with the same signing mode.** Two ad hoc builds matched (261 ms medians); the hardened, Apple Development–signed RC took about 45 ms longer on a fresh home only. Measure code changes ad hoc against ad hoc.
- **Footprint after Mark All is not a stable single-run number.** At 50,000 stories one run started at 16 MiB and another at 71 MiB before marking. Pair runs before attributing memory.

## First batch (triage)

- **`UndoManager` does not retain its target.** A `registerUndo(withTarget:)` target that only the handler's argument refers to is freed, and the later undo or redo crashes with SIGSEGV. Capture the object strongly inside the handler and ignore the argument.
- **Register the inverse synchronously inside undo and redo.** An async write that registers later lands on the undo stack and clears redo. Keep a mutable record whose receipt the queued write updates.
- **Harness undo tests:** set `groupsByEvent = false` and wrap registrations outside undo/redo in `beginUndoGrouping`/`endUndoGrouping`.
- **Bulk SQLite writes:** pass `[[id, revision]]` as one JSON argument and use `INSERT … SELECT … FROM json_each(?) WHERE true ON CONFLICT …` (the `WHERE true` avoids the upsert parse ambiguity). `UPDATE … FROM json_each(?)` needs SQLite 3.33+, which macOS 14 has.
- **Exact REAL round-trip:** `printf('%!.17g', x)` text stored back into a REAL column matched in 200,000 random timestamps on SQLite 3.54. `run` returns NULL as "", so wrap nullable REALs in `CASE WHEN … IS NULL THEN NULL ELSE printf(…) END` and bind `NULLIF(?, '')`.
- **Guide values that are one capital letter** look like document names to `test_help_only_uses_bundled_local_references`. Keep key labels like `"J  K  N"`.

## 1.7.1

- Enforce the limit on decoded chunks. Test exactly the cap and one byte over. Reject stale redirect headers when a new response begins.
- Review all updates must clear hidden restrictions. Keep navigation, reading, acknowledgment and notification state separate.
- Match first-use conditions and alternate versions. Concurrent compiles distorted initial model timings. Repeated process launches do not measure time to the first readable article.

- **`TMPDIR` must exist** before running pytest. If it does not, `swiftc` and `clang` fail inside the session fixture and about 200 tests error with `FileExistsError` on `swift-native`. That error is a symptom, not a product bug.
- **Python version:** this Mac has no `python3.12`. Homebrew Python 3.15.1 installs the locked requirements and passes the suite. CI uses 3.12.
- **`build/WireShadows.app` may already exist** from the owner or another agent. `test_bundled_macos_helpers_run_standalone_if_built` reads it (it only runs `--help`). Build your own copy into `WIRE_BUILD_ROOT` and point `WIRE_TEST_RESOURCES` at it.
- **`build.sh` leaves a `.staging.*` folder** under the output root after every build. That folder holds the previous app, because the script never deletes recursively. Expect them to accumulate.
- **Parity tests:** most journal tests run against both the Swift harness and the Python reference through `journal_runtime`. A behavior fix in Swift usually needs the same fix in `tests/reference/agent_newsbot`, or the `[python]` case fails.
- **Seeding pre-v2 journals in tests:** delete the `canonical-v2` migration row. Otherwise the Python runtime, whose store was created before seeding, skips the member migration. See `test_identity_upgrade_keeps_history_and_old_story_id`.
- **Disk-full writes:** `setrlimit(RLIMIT_FSIZE)` together with `signal(SIGXFSZ, SIG_IGN)` reproduces a failed write deterministically inside the harness process.
- **Offscreen renders show switches and prominent buttons as inactive** because the render window is never key. Judge colours from the reader panes, not from toggles.
- **`launchprobe` pattern:** time to first window can be measured without code changes by polling `CGWindowListCopyWindowInfo` for the child PID (no screen-recording permission needed for PID and bounds).
- **Source-grep tests exist** (`test_macos_v130.py`, `test_macos_v140.py`). A UI refactor can fail them even when behaviour is right; update the asserted snippet to the new API, not the other way round.

## Reusable across ShadowCode apps

- **Single-letter shortcuts without stealing typing:** use an `NSEvent` local key monitor installed by an invisible `NSViewRepresentable`, filtered to its own window, skipping when the first responder is an `NSTextView`/`NSTextField`, when a sheet is attached, and Space when a button has focus. Keep the decision a pure function so it can be unit-tested (`ReaderKeys.action`).
- **Paging a SwiftUI `ScrollView` with Space:** find the backing `NSScrollView` whose centre lies in the column's `.global` frame, then scroll the clip view by its height minus a small overlap, honouring `contentInsets` and `isFlipped`. Return false at the end so the caller can move to the next item.
- **Toolbar search on macOS 14:** `.searchable(text:isPresented:placement: .toolbar)`; drive `isPresented` from a model flag so a ⌘F menu command can present it.
- **Inspector:** `.inspector(isPresented:)` on the detail column plus `InspectorCommands()` gives ⌃⌘I for free; persist visibility with `@SceneStorage`.
- **Long-lived SQLite connections:** open lazily under the lock (no main-actor I/O), check every `sqlite3_step` and the `COMMIT`, and roll back when `sqlite3_get_autocommit` is 0 after a failure. A deferred foreign key plus a trigger reproduces a failing COMMIT deterministically in tests.
- **Bind text with its UTF-8 length**, never `-1`, so an embedded NUL cannot truncate an identifier.
- **Loopback HTTP servers:** reject any `Host` that is not `127.0.0.1`, `localhost` or `[::1]` (optionally with the listening port) before routing, `/health` included.
- **Install script:** the Apple Development team is the certificate subject's `OU`, not the ID shown by `security find-identity`. Stage the copy in the destination folder, rename the old app to `.previous`, rename the new one in, verify, then delete `.previous`; refuse when `pgrep -f <app>/Contents/MacOS/<exe>` matches unless `--force`.
