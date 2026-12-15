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
STAGING="$INSTALL_DIR/.$APP_NAME.app.installing"
PREVIOUS="$INSTALL_DIR/$APP_NAME.app.previous"

[[ -d "$INSTALL_DIR" ]] || { echo "Install folder does not exist: $INSTALL_DIR" >&2; exit 1; }

# Refuse to replace a copy that is running from the destination.
if [[ -d "$TARGET" ]] && pgrep -f "$TARGET/Contents/MacOS/$APP_NAME" >/dev/null 2>&1; then
  if [[ "$FORCE" != 1 ]]; then
    echo "$APP_NAME is running from $TARGET. Quit it first, or run again with --force." >&2
    exit 1
  fi
  echo "Warning: replacing a running copy (--force). Relaunch $APP_NAME afterwards." >&2
fi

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

# Copy next to the destination, then swap with renames in the same folder.
rm -rf "$STAGING"
ditto "$BUILT" "$STAGING"
codesign --verify --deep --strict "$STAGING"

if [[ -e "$PREVIOUS" ]]; then
  echo "A previous copy is still at $PREVIOUS from an interrupted install. Move it away and try again." >&2
  exit 1
fi
if [[ -e "$TARGET" ]]; then mv "$TARGET" "$PREVIOUS"; fi
if ! mv "$STAGING" "$TARGET"; then
  echo "Install failed; restoring the previous copy." >&2
  [[ -e "$PREVIOUS" ]] && mv "$PREVIOUS" "$TARGET"
  exit 1
fi
codesign --verify --deep --strict "$TARGET"
if [[ -e "$PREVIOUS" ]]; then rm -rf "$PREVIOUS"; fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$TARGET/Contents/Info.plist")"
echo "Installed $APP_NAME $VERSION at $TARGET"
echo "Your WireShadows library and settings were not touched."
