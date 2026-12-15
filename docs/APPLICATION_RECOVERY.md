# Move a Mac library to WireShadows

WireShadows keeps Agent News Bot intact. It uses a new application identity, a separate SQLite library and independent credentials. A verified backup is the transfer point. **Import is available before a WireShadows library exists.** It never merges into an active database.

| | Agent News Bot | WireShadows |
| --- | --- | --- |
| Application | `Agent News Bot.app` | `WireShadows.app` |
| Preferences and Keychain service | `ai.shadowfetch.agentnewsbot` | `ai.shadowfetch.wireshadows` |
| Folder inside `~/Library/Application Support/` | `AgentNewsBot` | `WireShadows` |
| Bridge token | `AgentNewsBot/bridge.token` | `WireShadows/bridge.token` |

## Move from Agent News Bot

1. Finish edits and refreshes. Quit Agent News Bot completely, including its menu bar process. Pause other writers, agents and event consumers. Preserve each consumer’s private inbox, outbox and downstream checkpoints separately.
2. Open WireShadows. With a legacy journal in the standard Mac folder, choose **Back Up Agent News Bot**. Confirm writers have stopped. Choose a trusted, private parent folder outside both application directories. The assistant makes a new dated folder, verifies the archive and offers **Review for Import**. It checks for a running legacy bundle. It cannot detect every external writer.
3. If you already have an archive, choose **Import Backup** and select the folder containing `manifest.json`. Use a trusted Mac application archive or research backup. Select the snapshot root if available. The default label `snapshots` restores the current feed to `Exports`. Other selected backup roots become `Imported Exports/<label>`.
4. Check counts and settings. Ordinary preferences are optional. They include desks, disabled built-ins, refresh choices, appearance, reading preferences, market symbols, weather city and the preferred bridge port. Restoring automatic refresh can contact publishers on launch. Custom feeds have their own checkbox. They are revalidated, deduplicated and imported **paused**. Review addresses before enabling each one in Sources.
5. Choose **Import and Open**. The app checks the archive again, restores to a private sibling directory, validates journal rows and consumer checkpoints, builds the reader index and runs SQLite integrity checks. A single exclusive rename activates the result only if the destination still does not exist.
6. Before reconnecting anything, inspect Saved, Following, Research Library, alert matches, notes, drafts, approvals, repair history and revision counts. A research-only import has no latest feed until the next refresh. Look in Search or the library for retained stories.

Use **Start Fresh** only if you want a separate empty library. It leaves the old data where it is. If you already created a WireShadows library, back it up and verify it before moving it aside while the app is quit. Keep both copies. Relaunching with the standard folder absent presents the first-launch choices again.

Each newly created or imported library has its own private `WireShadows-Library.id`. Keep this file with the folder. Preferences and optional Keychain accounts use this identifier to avoid reusing another library’s connections. Moving the folder aside and starting a new one replaces the active preferences, so include the settings export in your backup. If activation was interrupted before the settings were saved, the recovered library opens offline with default preferences. Review your sources and connection settings before enabling refresh.

## What the archive contains

The native legacy backup includes the journal, optional cache and source-health databases, a Mac defaults export and the standard `Exports` tree when present. Use the command-line workflow below to include additional exported research folders. Empty export directories are preserved. A recognized pair of older linked latest/timestamped snapshots is copied as independent files. Other links, special files and unsafe paths are rejected.

Bridge credentials, Keychain items, agent state outside the selected folders, installed software and system settings are excluded. The defaults export and arbitrary files in selected export folders may themselves contain sensitive data. The importer never installs the raw defaults file. Provider endpoints, secrets and agent-enabling flags are excluded from the import settings.

**Backups are unencrypted.** Use private storage, preferably on an encrypted volume. Keep the entire folder and manifest together. Avoid opening the archive in programs that write extra files into it. Verification compares contents to the manifest and checks supported schemas. Trust the source of the archive separately.

## Make a full backup from Terminal

Use Python 3.10 or newer with SQLite and JSON support. The helpers use only the standard library. In a source checkout they live in `tools/recovery`. For a local build use `"$PWD/build/WireShadows.app/Contents/Resources"` as the resource directory.

Quit the app and stop all writers first. The example below saves a **WireShadows** library. To back up Agent News Bot instead, set `library=AgentNewsBot` and `domain=ai.shadowfetch.agentnewsbot` together. Choose a private destination outside the library.

```sh
(
  set -eu
  umask 077
  resources="/Applications/WireShadows.app/Contents/Resources"
  library=WireShadows
  domain=ai.shadowfetch.wireshadows
  profile="$HOME/Library/Application Support/$library"
  work="$(mktemp -d "$HOME/$library-Backup.XXXXXXXX")"
  defaults export "$domain" "$work/preferences.plist"
  if [ -d "$profile/Exports" ]; then
    set -- --exports "snapshots=$profile/Exports"
  else
    set -- --no-exports
  fi
  python3 -I -B -S "$resources/application_recovery.py" backup-application \
    --platform macos --writers-stopped --home "$profile" \
    --config "$work/preferences.plist" "$@" --destination "$work/archive"
  python3 -I -B -S "$resources/application_recovery.py" verify-application \
    --backup "$work/archive"
  printf 'Verified folder to import  %s\n' "$work/archive"
)
```

The parent also holds a private copy of the exported preferences. Select the **archive** subfolder in WireShadows. For additional research trees, supply one `--exports "label=/absolute/folder"` per root instead of `--no-exports`. Use up to 32 simple labels, such as `snapshots` and `research`. Each must start with a letter or number and contain at most 64 letters, numbers, underscores or hyphens. Keep export trees separate from application data and backups.

Command-line defaults are 512 MiB and 60 seconds per operation. If necessary, put `--max-bytes 8589934592 --timeout 240` on each operation. The maximum is 8 GiB and 600 seconds. The assistant uses up to 8 GiB and a 240-second helper budget per verification or copy. Leave extra free space for the restored data, temporary files, search index and 64 MiB reserve. The Mac preferences export is limited to 512 KiB. SQLite copies are individually consistent. Exports are inventory-checked before and after copying. A single simultaneous filesystem snapshot is outside this format.

## Inspect a restore separately

The optional command below creates a new private directory. Use a new name for each attempt. It does not activate the copy.

```sh
python3 -I -B -S "$resources/application_recovery.py" restore-application \
  --backup "$archive" --destination "$new_inspection_folder"
```

Set `resources`, `archive` and `new_inspection_folder` in your current shell first. Inspect `APPLICATION_RECOVERY.json`, `home/`, `configuration/` and `exports/` privately. For first launch, select the original verified **backup**, rather than an inspection restore.

## Consumers, failures and rollback

- The activated library contains `WireShadows-Import.json`. Compare its source counts and the archive manifest. The importer checks stable story, member, alias, event, alert and editorial records before native indexing. Older journals may acquire additional compatibility aliases.
- Restored consumer cursors are preserved. Offered positions reset to the committed cursor, old leases clear and each generation advances. Reconcile downstream effects before reenabling delivery. A backup may predate later work. Use idempotent event processing and the [consumer recovery guide](CONSUMER_RECOVERY.md).
- A new private `bridge.token` is provisioned on import. The bridge, agent discovery and World Monitor start disabled. Re-enter any optional credentials under Settings → Advanced. Check ports before enabling the bridge. On a conflict, select another port or quit the known old listener. Never terminate an unknown process.
- Failed attempts can leave private `.WireShadows-Import-…` folders or incomplete backup markers. Keep these separate for inspection. Do not remove a marker to bypass validation. Use a fresh destination after resolving disk, permission, schema or checksum problems.
- To return to the old app, pause consumers, preserve any new WireShadows work with a verified backup, quit WireShadows and reopen the original application against its original profile. The two journals diverge after cutover. No automatic reverse synchronization takes place. Keep both sets of credentials separate.

For an online journal copy without settings and export trees, use **File → Back Up Research**. See [research recovery](RESEARCH_RECOVERY.md).
