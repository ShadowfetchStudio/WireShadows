# Changes

## Unreleased

- Splitting a story imported from an older library now moves every membership record for the selected publishers. Later reports from those publishers stay with the separated story.
- A failed digest, OPML or other private export no longer leaves a truncated file at the chosen name, so retrying with the same name works.
- Redirects from built-in feeds now refuse the same special-purpose and private network ranges as custom feeds, including NAT64 and 6to4 forms of private addresses.

## WireShadows 1.5.0

Local Apple Silicon build, based on Agent News Bot 1.4.0. API v1, the archival formats and the existing MIT license continue.

- Added a native reader with Today, Following, Saved, local cross-library search, adjustable typography, keyboard commands and light, dark and system appearance.
- Added independent read and follow state, revision timelines and wide or stacked comparisons of grouped reports.
- Added an offline help window and previewable reading digests with optional excerpts and local text export.
- Added opt-in Notification Center summaries with counts only, quiet hours and separate tracking for unseen changes.
- Added optional menu bar headlines that open the selected story in Today.
- Added per-source controls, health inspection and custom public RSS and Atom feeds with preview. Exchange custom feed lists locally with OPML.
- Kept the original story journal, source observations, saved searches, alerts, editorial approvals, exports, grouping repairs, delivery checkpoints and optional agent clients.
- Added a separate application identity, local profile and credentials. First launch can create, verify and import a legacy Mac backup. File → Back Up Research saves a live SQLite copy.
- Added a review step for single and multiple story handoffs. Disabled automatic agent discovery and the loopback listener by default.
- Reused grouping candidates during ingestion, moved snapshot export off the main thread and made failed saves retryable against the same batch.
- Retired the Linux product, Intel and universal packaging. Kept the independent Python recovery helpers and cross-version fixtures.

See [local validation](docs/VALIDATION.md) for test scope and open checks. The previous project's [1.4.0 notes](docs/history/RELEASE_NOTES_1.4.0.md) are historical.
