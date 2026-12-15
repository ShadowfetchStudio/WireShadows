# Research backup and recovery

Choose **File → Back Up Research** and select a private parent folder outside the library. WireShadows writes a new dated folder and verifies it. Python 3.10 or newer with SQLite is required for recovery. The app searches for `python3` in `/opt/homebrew/bin`, `/usr/local/bin` and `/usr/bin`. The helpers can also run directly with another compatible interpreter.

The journal contains stories, original provider observations, revisions, aliases, correction and repair history, bookmarks, approvals, drafts, notes, saved searches, alert subscriptions and matches, source mutes, reader state, retention boundaries and consumer checkpoints. Optional `seen.sqlite` and `source-health.sqlite` are included when present. SQLite’s online backup API includes committed WAL transactions and excludes uncommitted edits. Each database has its own snapshot boundary.

For a quiet recovery point, finish refreshes and edits, stop the app and pause external writers. The archive excludes Mac preferences, the configured custom-feed list, exported snapshots and packages, Keychain credentials, the bridge token and external agent data. Use the [application workflow](APPLICATION_RECOVERY.md) when those preferences and exports matter.

Treat all copies as private. Journals can include worker lease tokens, notes and sensitive URLs. Files are created with mode `0600` and directories with `0700`. Archives are unencrypted. SHA-256 checks contents against a trusted manifest. The checksum alone cannot establish who created it.

## Standalone helper

For a source checkout use `tools/recovery/recovery.py`. The example below uses the installed app. Its target parent must already exist. Each backup or restore creates a new folder and refuses existing destinations.

```sh
(
  set -eu
  umask 077
  helper="/Applications/WireShadows.app/Contents/Resources/recovery.py"
  profile="$HOME/Library/Application Support/WireShadows"
  work="$(mktemp -d "$HOME/WireShadows-Research.XXXXXXXX")"
  python3 -I -B -S "$helper" backup --home "$profile" --destination "$work/archive"
  python3 -I -B -S "$helper" verify-backup --backup "$work/archive"
  printf 'Verified folder to import  %s\n' "$work/archive"
)
```

Optional inspection restore, using absolute paths you have set in your shell

```sh
python3 -I -B -S "$helper" restore-research \
  --backup "$archive" --destination "$new_inspection_folder"
```

Success returns a JSON report and exit status 0. Validation and operational failures return 1. Invalid command syntax returns 2. Defaults are 512 MiB and 60 seconds. The flags `--max-bytes` and `--timeout` accept 1 MiB through 8 GiB and 1 through 600 seconds. A 64 MiB free-space reserve applies.

## Recovery checks

Verification covers file names, byte counts, hashes, supported schemas, SQLite integrity, JSON records, references and consumer checkpoints. Unknown schemas, unexpected files, linked files, orphaned records, invalid checkpoints and incomplete backups fail closed. Keep extra files outside the archive.

At first launch choose **Import Backup** and select the verified archive. WireShadows opens only a new profile after staging and validation. The reader index is added to older journals. Saved, Following, Search and Research Library can be used immediately. The current feed needs a refresh when no snapshot was imported.

Check the consumer generations, reconcile outstanding downstream effects and update the bridge token path before reconnecting clients. Restoring clears leases and resets offers to committed cursors. See [consumer recovery](CONSUMER_RECOVERY.md). Recovery does not prune history. [Retention](HISTORY_RETENTION.md) is a separate explicit operation.

Keep incomplete folders marked `INCOMPLETE.json` or `RECOVERY_INCOMPLETE.json` inactive. Retry into a new folder. For a full migration, rollback and settings review, see [application recovery](APPLICATION_RECOVERY.md).
