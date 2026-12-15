# What stays on your Mac

WireShadows has no account system, subscription, advertising, telemetry endpoint or analytics SDK. It does not sync a library to a WireShadows server. Reading stored excerpts, searching, editing and marking a story do not require a network connection. Your Mac’s own backup, sync and sharing settings still apply.

## Network choices

| Action | Information exchanged |
| --- | --- |
| Refresh news | Enabled publishers and providers receive ordinary requests, the client network address and request metadata. Feed requests can use cached ETags and modification dates. Weather uses the configured city and forecast coordinates. Markets uses the configured symbols. |
| Preview or check a source | The selected source is contacted, even if it is paused. Public custom feeds must use HTTPS. Their client refuses redirects, environment proxies and non-public socket destinations. |
| Open Original | Your default browser opens the selected URL under its own privacy settings. WireShadows does not mirror full publisher pages or load remote article images into its reader. |
| Copy, share or export | An explicit action writes to the system clipboard, a sharing destination you select, or local files. Destination applications and system clipboard sharing can move the data elsewhere. |
| Optional World Monitor | The configured server receives the edition, language and any key you supplied. Testing contacts the server without ingesting stories. |
| Optional agent discovery | Hermes may receive a model-list request with its configured credential. OpenClaw checks the gateway port. Reply tests send a fixed test prompt and can consume paid resources. |
| Review and send to an agent | You see the exact source-based prompt before sending it to the selected CLI or API. CLI arguments may be visible to other local processes. Agents and their providers can log prompts, use remote services or have tool access. |
| Optional local HTTP bridge | The app accepts IPv4 loopback connections on the chosen port. Health reports liveness without credentials. The token grants broad read/write access, including private editorial data and fetch requests. |

On a fresh setup, automatic refresh is visible and on by default every 15 minutes while running. You can turn it off before starting. Closing the window can leave the app running. Quit to stop the in-app schedule. The bridge, World Monitor and agent discovery start off. They remain off after backup import. No agent receives an automatic story handoff.

## Local records

- `stories.sqlite` stores source evidence, links and excerpts, revisions, search indexes, editorial state, bookmarks, read and follow state, group repairs, saved queries and alerts, storage settings and consumer positions. Reading a story does not approve a draft, acknowledge an event or mark an alert seen.
- `seen.sqlite` stores recent identities, short feed documents, URLs, validators and quote caches. The 30-day cleanup of the seen ledger does not expire the durable story journal. `source-health.sqlite` stores bounded check results and retry state.
- `Exports` contains `latest.json` and up to 50 recognized timestamped WireShadows snapshot exports after successful cleanup. Other historical files and manual research packages can remain. Imported export roots can appear under `Imported Exports`.
- Mac preferences include enabled desks, refresh options, custom public feed addresses and optional service configuration. Use only public, credential-free feed URLs. Never put tokens in paths, queries, labels, notes or source names.
- A new library gets a random local identifier to match its preferences and Keychain accounts. It is never sent to news sources or included in agent prompts. A backup import receives a new identifier.
- Local notifications are off by default. If enabled in Settings → Alerts, Notification Center can show counts of new matches and followed story updates, including on the lock screen. WireShadows never registers for remote push notifications. It stores a local journal position so routine refreshes do not keep announcing the same matches.
- Headlines in the menu bar are optional. When enabled, the menu can display up to five titles from Today even with the window closed. It does not display your search terms, saved list, notes or drafts.
- OPML exports contain your custom source names, addresses and desk assignments. A reading digest can reveal your interests through selected headlines, links and optional excerpts. Review these files before sharing.
- Optional provider secrets use the macOS Keychain. The separate `bridge.token` is a private file in the app profile. Treat the token as a password. Rotation requires clients to reload it. Agent descriptors are installed only when requested.
- Importing an OPML list is local. New subscriptions start paused. OPML export includes all custom names and URLs, even those you paused. Keep the exported file private.
- The reader keeps ordinary search input in memory. Saving a search persists its filters. Marking on selection is optional. Clear read marks in **Settings → Privacy & Storage**. This preserves bookmarks, follows, evidence, alerts and agent checkpoints.

The profile is in `~/Library/Application Support/WireShadows`. These SQLite files and exported archives are not application-encrypted. Backups can contain private notes, feed URLs, configuration, lease records and exported files. Keep them in protected storage. Rejected or interrupted restores may leave private staging folders. Inspect the [recovery guide](docs/APPLICATION_RECOVERY.md) before changing any library. The [retention process](docs/HISTORY_RETENTION.md) is manual, previewed and backup-gated.
