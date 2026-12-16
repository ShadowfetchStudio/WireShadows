# Failed approaches

- **2026-12-16 (Crucible):** Swapping `ISO8601DateFormatter()` for `Date.ISO8601FormatStyle` to speed up `Article.wire` changed journal text. The formatter rounds to the millisecond before dropping fractions, the format style truncates, and 161 of 400,010 random dates came out a second apart. A shared, lock-guarded formatter keeps the bytes.
- **2026-12-16 (Crucible):** Batching WAL checkpoints (no checkpoint on close, a larger auto-checkpoint) would remove about half of ingest's lock time, but Apple's SQLite runs WAL at `synchronous=NORMAL`, so the per-transaction checkpoint `F_FULLFSYNC` is what makes an event durable before a consumer can read it. Rejected.
- **2026-12-16 (Crucible):** The first stress harness ingested from Swift's async `main`, which runs on the main thread without draining autorelease pools. Footprint reached 433 MiB at 5,000 stories and looked like a leak. Ingesting in `Task.detached`, as the app does, held it at 23–32 MiB.

- **2026-12-15 (first batch):** The first undo registration passed the `ReadMark` only as the undo target. Nothing else retained it after the banner cleared, so redo crashed the harness with SIGSEGV. The handler now captures the mark.

- **2026-12-15:** Running pytest with a `TMPDIR` that did not exist made the session-scoped Swift compile fail, which looked like 26 failures and 200 errors. Create `TMPDIR` first.
- **2026-12-15:** The first version of the imported-journal split test left the `canonical-v2` migration row in place. The Python runtime then failed with "source membership changed" for a different reason. Delete that row when seeding pre-v2 data.
- **2026-12-15 (cycle 2):** An accessibility audit that walks `NSHostingView.accessibilityChildren()` in the offscreen render tool found 0 buttons in every view. SwiftUI only materialises the AX tree for a live accessibility client, so the check proved nothing; it was removed. A real audit needs XCUITest or an AX client with permission.
- **2026-12-15 (cycle 2):** `scripts/install.sh` first matched the team ID against `security find-identity` output. That output shows the certificate's own ID (`3RCC44MNJ5`), not the team, so it always fell back to ad hoc. The team is the certificate subject's `OU`; the script now reads it with `openssl x509 -subject`.
- **2026-12-15 (cycle 2):** Capturing `NSEvent` inside `MainActor.assumeIsolated` in the key monitor produced a Swift 6 Sendable warning. Copy the characters, flags and window number into a small Sendable struct first.
