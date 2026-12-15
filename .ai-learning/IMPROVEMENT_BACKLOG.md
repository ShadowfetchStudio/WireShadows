# Improvement backlog (ranked)

1. **`FreshnessStore.markBatch` transaction handling** (`Sources/Freshness.swift` ~88-112).
   - Fix: on a step failure, roll back; check the `COMMIT` result and roll back if it fails, as `saveFeedCache` already does.
   - Test: after a forced failure, assert `sqlite3_get_autocommit == 1`, using a test hook or a tiny RAM disk.
2. **Move Keychain reads and the `seen.sqlite` open off the main actor** (`HermesClient.swift`, `Engine.swift`, `Freshness.swift` init).
3. **Close the redirect DNS-rebinding window in `HTTPTransport`.** For example, route redirects for built-in RSS through the libcurl transport, or pin the resolved address.
4. **Reject NUL in bound text** in `StoryStore.run`, or bind with an explicit byte length.
5. **Bridge `Host` header allowlist** (`127.0.0.1:<port>`, `localhost:<port>`), so DNS rebinding cannot reach `/health` either.
6. **Use `readOnly: true` for read paths** `library()` and `editorial()` (`LibraryStore.swift`), so they stop taking the write lock.
7. **Clean up `build.sh` staging folders** after a successful build. Do this only with owner sign-off, because the script deliberately avoids recursive deletes.
8. **Release work** (owner decision): Developer ID signing, notarization, a macOS 14 runtime pass, hosted CI confirmation, and a version and tag.

Reported by the audit subagent but not yet verified by hand:

- `source-health.sqlite` never switches to WAL.
- A speculative hidden DOCTYPE trick in non-ASCII-compatible encodings (`RSSClient.swift` ~275).
