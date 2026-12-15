#!/bin/bash
# Build WireShadows and install it at a stable path so the Dock icon keeps working.
#
#   scripts/install.sh [--force]
#
# INSTALL_DIR (default /Applications) chooses the destination folder.
# BUILD_ROOT  (default a new temporary folder) holds the build; the repo's build/ is untouched.
# Signs with an "Apple Development" identity for team MJ53Q33F9P when one is in the
# keychain, otherwise ad hoc. Never touches the library in ~/Library/Application Support.
set -euo pipefail

APP_NAME="WireShadows"
TEAM_ID="MJ53Q33F9P"
FORCE=0
for arg in "$@"; do
  case "$arg" in
    --force) FORCE=1 ;;
    -h|--help) sed -n 2,9p "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown argument: $arg" >&2; exit 2 ;;
  esac
done

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
INSTALL_DIR="${INSTALL_DIR:-/Applications}"
TARGET="$INSTALL_DIR/$APP_NAME.app"
LOCK="$INSTALL_DIR/.$APP_NAME.app.installing"
PREVIOUS="$INSTALL_DIR/$APP_NAME.app.previous"

[[ -d "$INSTALL_DIR" ]] || { echo "Install folder does not exist: $INSTALL_DIR" >&2; exit 1; }

check_target() {
  if [[ -L "$TARGET" || -e "$PREVIOUS" || -L "$PREVIOUS" ]]; then
    echo "Check the destination and any previous installation before continuing." >&2
    exit 1
  fi
  if [[ -e "$TARGET" ]]; then
    local identifier
    identifier="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$TARGET/Contents/Info.plist" 2>/dev/null || true)"
    if [[ "$identifier" != "ai.shadowfetch.wireshadows" || ! -x "$TARGET/Contents/MacOS/$APP_NAME" ]]; then
      echo "Refusing to replace an unrecognized app at $TARGET." >&2
      exit 1
    fi
  fi
  check_running
}

# Refuse to replace a copy that is running from the destination.
check_running() {
if [[ -d "$TARGET" ]] && pgrep -f "$TARGET/Contents/MacOS/$APP_NAME" >/dev/null 2>&1; then
  if [[ "$FORCE" != 1 ]]; then
    echo "$APP_NAME is running from $TARGET. Quit it first, or run again with --force." >&2
    exit 1
  fi
  echo "Warning: replacing a running copy (--force). Relaunch $APP_NAME afterwards." >&2
fi
}
check_target

# Pick a signing identity: a valid Apple Development certificate whose
# organizational unit is our team, else ad hoc.
find_identity() {
  local valid hash pem
  valid="$(security find-identity -v -p codesigning 2>/dev/null | awk '/Apple Development/ {print $2}')"
  [[ -n "$valid" ]] || return 0
  while read -r hash; do
    pem="$(security find-certificate -a -Z -p -c "Apple Development" 2>/dev/null |
      awk -v h="$hash" '/^SHA-1 hash:/ {on = ($3 == h)} on && /BEGIN CERTIFICATE/ {p=1} p {print} /END CERTIFICATE/ {p=0}')"
    if [[ -n "$pem" ]] && openssl x509 -noout -subject <<<"$pem" 2>/dev/null | grep -q "OU *= *$TEAM_ID"; then
      echo "$hash"; return 0
    fi
  done <<<"$valid"
}
IDENTITY="$(find_identity)"
IDENTITY="${IDENTITY:--}"

BUILD_ROOT="${BUILD_ROOT:-$(mktemp -d "${TMPDIR:-/tmp}/wireshadows-install.XXXXXX")}"
echo "==> Building Release into $BUILD_ROOT"
if [[ "$IDENTITY" == "-" ]]; then
  echo "==> No Apple Development identity for team $TEAM_ID; signing ad hoc"
  WIRE_BUILD_ROOT="$BUILD_ROOT" "$ROOT/build.sh" --arch arm64
else
  echo "==> Signing with Apple Development ($IDENTITY)"
  WIRE_BUILD_ROOT="$BUILD_ROOT" "$ROOT/build.sh" --arch arm64 --sign "$IDENTITY"
fi
BUILT="$BUILD_ROOT/$APP_NAME.app"
codesign --verify --deep --strict "$BUILT"
echo "==> Signature verified"

# Only clean up a directory created by this invocation. An interrupted
# installation can contain a user's previous copy, so never reuse its paths.
mkdir -m 700 "$LOCK" || { echo "Inspect the existing install location at $LOCK." >&2; exit 1; }
STAGING="$LOCK/$APP_NAME.app"
cleanup() {
  if [[ -e "$PREVIOUS" || -L "$PREVIOUS" ]]; then
    echo "Installation interrupted. Inspect $PREVIOUS and $LOCK." >&2
    return
  fi
  rm -rf "$STAGING"
  rmdir "$LOCK"
}
trap cleanup EXIT
ditto "$BUILT" "$STAGING"
codesign --verify --deep --strict "$STAGING"
check_target
updating=0
if [[ -e "$TARGET" ]]; then
  mv "$TARGET" "$PREVIOUS"
  updating=1
fi
if ! mv "$STAGING" "$TARGET" || ! codesign --verify --deep --strict "$TARGET"; then
  if [[ ! -e "$STAGING" && -e "$TARGET" ]]; then mv "$TARGET" "$STAGING"; fi
  if [[ "$updating" == 1 && ! -e "$TARGET" ]]; then mv "$PREVIOUS" "$TARGET"; fi
  echo "Could not install the verified app." >&2
  exit 1
fi
if [[ "$updating" == 1 ]]; then rm -rf "$PREVIOUS"; fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$TARGET/Contents/Info.plist")"
echo "Installed $APP_NAME $VERSION at $TARGET"
echo "Your WireShadows library and settings were not touched."
