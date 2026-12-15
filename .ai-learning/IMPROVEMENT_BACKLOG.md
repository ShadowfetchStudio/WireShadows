# Improvement backlog (ranked)

Done in 1.6.0: markBatch transaction handling, lazy `seen.sqlite` open, NUL-safe binding, bridge Host allowlist, read-only `library()`/`editorial()`. See [SESSION_HANDOFF](SESSION_HANDOFF.md).

1. **Hands-on UI pass** (needs a person): J/K/Space in the real window, ⌘F presenting the toolbar field, ⌃⌘I, VoiceOver order, Full Keyboard Access, Increase Contrast. Then add XCUITest-style automation if an Xcode project is ever introduced.
2. **Measure first launch to a populated feed** on a real network with a temp `WIRESHADOWS_HOME`, and consider showing stories per desk as they arrive instead of after the whole refresh.
3. **Close the redirect DNS-rebinding window in `HTTPTransport`.** For example, route redirects for built-in RSS through the libcurl transport, or pin the resolved address.
4. **Move Keychain reads off the main actor** (`SettingsStore.readCredential` callers in `HermesClient`, `Engine.agentIdentity`).
5. **`source-health.sqlite` WAL** after checking `tools/recovery` copies `-wal`/`-shm` correctly.
6. **Attribute the RSS difference** (Instruments allocations, seeded library, 1.5.0 vs 1.6.0).
7. **Clean up `build.sh` staging folders** after a successful build. Only with owner sign-off, because the script deliberately avoids recursive deletes.
8. **Release work** (owner decision): Developer ID signing, notarization, a macOS 14 runtime pass, hosted CI confirmation, and a version tag.

Reported by an earlier audit subagent but not yet verified by hand:

- A speculative hidden DOCTYPE trick in non-ASCII-compatible encodings (`RSSClient.swift` ~275).
