# Operations and ingestion storage

Open **Operations** in the sidebar. The view brings together journal storage,
consumer backlog and persistent source checks. **Reload operations** takes new
observations; it asks before discarding edited limits. Source history has its own
reload button. Observations are separate local snapshots, not a cross-database
transaction or a real-time uptime claim. A failed section remains visibly failed
while other sections are available.

When enabled, the local bridge exposes authenticated `GET /v1/operations` and
`GET/POST /v1/library/storage`; neither endpoint accepts query parameters.
The feature is advertised as `operator_storage: 1` in capabilities.

## Limits and what they protect

The default journal ingestion ceiling is **2048 MiB** and the minimum volume free
space is **256 MiB**. Valid ceilings are 1–8192 MiB; free-space reserves are
64–8192 MiB. Both limits and an `expected_version` must be supplied when saving.
The first explicit policy has version 1. A stale version returns 409; reload and
review before retrying. The saved policy is part of research/application backups.
Old journals and archives without a policy use the defaults.

Before a fetch contacts providers, storage is checked. The ingestion transaction
rechecks the limits and sets SQLite's page ceiling for that connection. If the
batch cannot fit, its story, event and alert changes roll back together. Existing
research and delivery positions are preserved. No automatic pruning, consumer
reset, acknowledgement or approval happens.

The status distinguishes logical allocated database bytes, the physical main file,
reusable pages, WAL bytes and volume free space. It includes story/event counts,
unread alerts and bookmarks. An allocated journal already above the ceiling, free
space below the reserve, or a WAL already above the ceiling blocks new ingestion.
Used pages at 90% of the ceiling produce a warning. A batch can still fail below
90% if it would exceed the remaining capacity. The free-space reserve is a
preflight condition, not a reservation against concurrent disk users.

**This is an ingestion budget, not a filesystem quota.** Manual editorial work,
consumer acknowledgements, policy changes and recovery remain available; their
writes can grow the journal past the ceiling. A long-lived SQLite reader can grow
the WAL during a batch. Backups, export folders, caches and other applications are
outside this ceiling. Do not use these settings as an OS disk quota or as a promise
that a batch cannot consume any of the reserved free space.

## Recover from a paused fetch

1. Inspect Operations and free volume space if it is below the reserve.
2. Make a verified research or application backup before pruning.
3. Review consumer lag and retention holds. Unacknowledged events, bookmarks,
   draft/approval references, unread alerts and repair evidence can prevent
   pruning. Do not reset a consumer merely to make its backlog disappear.
4. Use the explicit, backup-gated [retention workflow](HISTORY_RETENTION.md), or
   raise the ingestion ceiling if the retained research is needed and disk space
   permits. Pruning makes pages reusable; it does not compact the main file.
   If the allocated file is above the ceiling, raise the ceiling to its size;
   pruning alone will not remove the above-ceiling block.
5. Reload observations and retry the fetch. A failed batch was not acknowledged.

## Recover a damaged library

If SQLite finds corrupt pages, or the journal is no longer a database, WireShadows
says **The library file is damaged** instead of pointing at storage limits.
Operations shows the same in its storage section, and bridge journal endpoints keep
answering 503 `story storage unavailable`. From
then on the app stops saving to that file: read marks, edits, refreshes and policy
changes are refused so they can't spread the damage. Stories that can still be read
stay readable.

1. Quit WireShadows and any agent that uses the bridge.
2. Copy the whole library folder, by default `~/Library/Application Support/WireShadows`,
   to a private place. Keep this copy as evidence. **Back Up Research** refuses a
   journal that fails its integrity check, so use a plain copy here.
3. Move the original folder aside. Relaunching with the standard folder absent
   presents the first-launch choices. Choose **Import Backup** and select your
   newest verified backup. See [application recovery](APPLICATION_RECOVERY.md).
4. Without a backup, start a new library and keep the damaged copy. The SQLite
   command-line tool's `.recover` command can extract readable rows from a *copy*
   for inspection. WireShadows does not open recovered files, so treat that output
   as evidence rather than a library.

Damage that SQLite hasn't read yet is not detected; a backup runs a full integrity
check. Replacing the file clears the stop without a relaunch.

A storage-policy request uses byte counts.

```json
{"expected_version":0,"max_journal_bytes":2147483648,"min_free_bytes":268435456}
```

POST the object to `/v1/library/storage` using the current bridge token.
Do not put the token in a shared change file. Policy writes are serialized with
journal transactions. A fetch that already passed preflight is rechecked at its
ingestion transaction; a policy cannot retroactively undo a committed batch.
