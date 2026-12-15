# WireShadows for Mac

Requires an Apple Silicon Mac running macOS 14 or later. The executable is ARM64 only. There is no Intel, universal or Linux product build.

## Open the app

1. Keep the ZIP, its checksum and `RELEASE-INFO.json` together. If you have `SHA256SUMS` and all listed files, run `shasum -a 256 -c SHA256SUMS` in that folder. Use a known, trusted copy of the checksum list.
2. Expand the ZIP and inspect the release metadata. A build marked `ad-hoc` has a local signature. It has no verified developer identity and has not been notarized. macOS may restrict a downloaded copy. The verification commands below check integrity and architecture. Use a trusted source build if your Mac declines to open the archive.
3. Run `WireShadows.app` directly or copy it to Applications. For an upgrade, first quit the running app, verify a backup and preserve the previous app separately. A copy of Agent News Bot may remain installed.
4. At first launch choose desks and refresh frequency. No sign-in or key is required. Turn off automatic refresh to begin offline. The app stays available in the menu bar until you quit.

**Moving research from Agent News Bot?** Quit the old app and pause its consumers. Choose **Back Up Agent News Bot** in WireShadows or **Import Backup** if you already have a verified Mac backup. Choose Start Fresh only for an empty library. Imports need a new folder and never merge two libraries. In the app bundle, `Contents/Resources/APPLICATION_RECOVERY.md` explains backup, settings, verification and rollback.

## Verify a local copy

In the folder containing the app, run

```sh
app="WireShadows.app"
plutil -lint "$app/Contents/Info.plist"
lipo -archs "$app/Contents/MacOS/WireShadows"
otool -l "$app/Contents/MacOS/WireShadows" | grep minos
codesign --verify --deep --strict --verbose=2 "$app"
codesign -dv --verbose=4 "$app"
cat "$app/Contents/Resources/BuildInfo.json"
```

Expect `arm64`, minimum OS `14.0` and identifier `ai.shadowfetch.wireshadows`. For releases from this project, match the commit and signing mode to the accompanying manifest.

## Build from source

Use a native Apple Silicon shell with a Swift toolchain supporting the macOS 14 SDK or newer, Clang, Apple command-line utilities, Git and Python 3. The build uses system frameworks, SQLite and libcurl, plus the checked-in text parser. It makes no dependency downloads.

```sh
./build.sh --arch arm64
open build/WireShadows.app
```

`./build.sh --install` copies a new build into `/Applications` only if the destination is absent. A build without that flag never installs. Prior local build products are kept under hidden staging folders in `build/`. `--sign` accepts a signing identity when available. Signing by itself does not notarize a build.

For an in-place update, quit WireShadows and run `scripts/install.sh`. Set `INSTALL_DIR` to an existing folder for a separate installation. Use a fresh `BUILD_ROOT` on an external volume for limited disk space. The script verifies a staged app, temporarily moves the recognized old app aside and removes it only after verification succeeds. It leaves research data alone. If interrupted, inspect `.WireShadows.app.installing` and `WireShadows.app.previous` at the destination. Preserve those paths until you have verified which copy works. The script refuses to reuse them.

Regular reading, searching, drafting, following and the local bridge run without a Python interpreter. Backup, import and retention need Python 3.10+ with SQLite JSON support. The native assistant checks Homebrew, `/usr/local/bin` and the system interpreter.

## Your files

The journal lives under `~/Library/Application Support/WireShadows`. Preferences and optional Keychain credentials use `ai.shadowfetch.wireshadows`. Settings → Privacy & Storage reveals the library. Use **File → Back Up Research** to save SQLite data. For preferences and exports as well, follow the full application guide while the app is stopped.

Removing the application leaves your library, backups, preferences, credentials and any agent descriptors in place. Keep a verified copy before moving or retiring a library. Never publish an application profile, backup, bearer token or draft folder.
