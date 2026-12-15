# Architecture map

This file is an index; the full descriptions live in the linked docs.

| Area | Files | Docs |
| --- | --- | --- |
| App and engine (main actor) | `App.swift`, `Engine.swift`, `ReaderModel.swift` | [SNAPSHOT_AND_REFRESH](../docs/SNAPSHOT_AND_REFRESH.md) |
| Durable journal | `StoryStore.swift` (`withDB`, ingest, consumers), `LibraryStore.swift`, `AlertStore.swift`, `GroupRepairStore.swift`, `RetentionStore.swift`, `StorageStore.swift`, `ConsumerStore.swift`, `ReaderStore.swift` | [STORY_MODEL](../docs/STORY_MODEL.md), [GROUP_REPAIRS](../docs/GROUP_REPAIRS.md), [OPERATIONS](../docs/OPERATIONS.md) |
| Seen and feed cache | `Freshness.swift` (one long-lived connection guarded by a lock) | |
| Source health | `SourceHealth.swift` | [SOURCE_HEALTH](../docs/SOURCE_HEALTH.md) |
| Feed transport | `FeedTransfer.c`, `CustomFeed.swift` for custom feeds (address check at the socket, port 443 only, no redirects); `HTTPTransport.swift` for built-in feeds and providers (URLSession, redirect delegate) | [LINKS_GROUPING_AND_CREDENTIALS](../docs/LINKS_GROUPING_AND_CREDENTIALS.md) |
| Local HTTP bridge | `AgentBridge.swift`, `APIContract.swift`, `BridgeCredential.swift` | [API_CONTRACT](../docs/API_CONTRACT.md), [CONSUMER_RECOVERY](../docs/CONSUMER_RECOVERY.md) |
| Agent handoff | `AgentProcess.swift`, `HermesClient.swift`, `OpenClawClient.swift`, `HandoffView.swift` | [AGENT_HANDOFF](../docs/AGENT_HANDOFF.md) |
| Backup, migration, export | `MigrationCoordinator.swift`, `PrivateExport.swift`, `ResearchPackage.swift`, `SnapshotWriter.swift`, `tools/recovery/*.py` | [APPLICATION_RECOVERY](../docs/APPLICATION_RECOVERY.md), [RESEARCH_RECOVERY](../docs/RESEARCH_RECOVERY.md) |

## Key invariants

- **Transactions:** every journal operation opens a fresh connection inside `StoryStore.withDB`, serialized by an `NSLock`. Writes run in `BEGIN IMMEDIATE` with rollback on any thrown error. Read-only calls use `BEGIN DEFERRED`.
- **`members(url)` holds canonical URLs** (`CanonicalURL.fingerprint`). Journals created before `canonical-v2`, including imported Agent News Bot libraries, can also hold raw rows. Code that matches members must compare fingerprints on both sides.
- **The bridge** binds only to `127.0.0.1`. Every route except `/health` requires the token, which is compared in constant time.
  - The token lives in a 0600 file, not in Keychain (see DESIGN_DECISIONS).
  - Bodies are limited to 64 KiB, responses to 16 MiB, and connections to 16 concurrent.
