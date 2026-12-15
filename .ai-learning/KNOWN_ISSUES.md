# Known issues (verified in code, not yet fixed)

The ranked list with fix ideas is in [IMPROVEMENT_BACKLOG](IMPROVEMENT_BACKLOG.md). Open release checks are listed in [VALIDATION → Remaining checks](../docs/VALIDATION.md#remaining-checks).

- **`FreshnessStore.markBatch` (`Sources/Freshness.swift` ~88-112):**
  - It ignores per-row `sqlite3_step` failures and the result of `COMMIT`.
  - If `COMMIT` fails, the long-lived connection stays inside a transaction, and later `seen`/cache writes are silently lost.
- **`HTTPTransport.isPublicHost` is a check-then-connect test.** URLSession resolves the name again, so DNS rebinding between the two lookups is possible. Custom feeds avoid this because `FeedTransfer.c` checks the address at the socket.
- **`StoryStore.run` binds Swift `String`s as C strings,** so an embedded NUL truncates the value. For example, `?id=<story>%00x` resolves to `<story>`. Read-only impact.
- **Keychain reads and the `seen.sqlite` open run on the main actor.** Locations: `HermesClient.swift` ~125-128, `Engine.swift` ~363 and ~530-533, `Freshness.swift` init.
- **The bridge does not validate the `Host` header.** A DNS-rebinding page can read only `/health` (app name, pid, endpoint); every other route still needs the token.
