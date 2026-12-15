#!/bin/bash
# Build WireShadows locally. Installation is explicit: ./build.sh --install.
set -euo pipefail

INSTALL=0
ARCH="$(uname -m)"
SIGN_IDENTITY="-"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --install) INSTALL=1; shift ;;
    --arch)
      ARCH="${2:-}"
      shift 2 ;;
    --sign)
      SIGN_IDENTITY="${2:-}"
      shift 2 ;;
    --help|-h)
      echo "Usage: ./build.sh [--install] [--arch arm64] [--sign <identity>]"
      echo "Builds under build/. --install copies to /Applications only if absent."
      echo "Existing applications and WireShadows data are never removed."
      exit 0 ;;
    *) echo "Unknown argument: $1" >&2; exit 2 ;;
  esac
done

case "$ARCH" in
  arm64) ;;
  *) echo "Unsupported --arch: $ARCH (expected arm64 only)" >&2; exit 2 ;;
esac

if [[ "$(uname -s)" != Darwin || "$(uname -m)" != arm64 ]]; then
  echo "WireShadows requires Apple Silicon running macOS 14 or newer." >&2
  exit 2
fi

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
SRC="$PROJECT_DIR/Sources"
RES="$PROJECT_DIR/Resources"
OUTPUT="${WIRE_BUILD_ROOT:-$PROJECT_DIR/build}"
mkdir -p "$OUTPUT"
BUILD="$(mktemp -d "$OUTPUT/.staging.XXXXXXXX")"
APP_NAME="WireShadows"
BIN_NAME="WireShadows"
APP_DIR="$BUILD/$APP_NAME.app"
INSTALL_PATH="/Applications/$APP_NAME.app"
BUNDLE_ID="ai.shadowfetch.wireshadows"

if [[ "$INSTALL" == 1 && -e "$INSTALL_PATH" ]]; then
  echo "Refusing to overwrite $INSTALL_PATH. Build without --install, then replace it manually after review." >&2
  exit 1
fi

cd "$PROJECT_DIR"
mkdir -p "$BUILD" "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

echo "==> Icon"
cp "$RES/AppIcon-1024.png" "$BUILD/icon-1024.png"
ICONSET="$BUILD/AppIcon.iconset"
mkdir -p "$ICONSET"
PNG="$BUILD/icon-1024.png"
sips -z 16 16 "$PNG" --out "$ICONSET/icon_16x16.png" >/dev/null
sips -z 32 32 "$PNG" --out "$ICONSET/icon_16x16@2x.png" >/dev/null
sips -z 32 32 "$PNG" --out "$ICONSET/icon_32x32.png" >/dev/null
sips -z 64 64 "$PNG" --out "$ICONSET/icon_32x32@2x.png" >/dev/null
sips -z 128 128 "$PNG" --out "$ICONSET/icon_128x128.png" >/dev/null
sips -z 256 256 "$PNG" --out "$ICONSET/icon_128x128@2x.png" >/dev/null
sips -z 256 256 "$PNG" --out "$ICONSET/icon_256x256.png" >/dev/null
sips -z 512 512 "$PNG" --out "$ICONSET/icon_256x256@2x.png" >/dev/null
sips -z 512 512 "$PNG" --out "$ICONSET/icon_512x512.png" >/dev/null
cp "$PNG" "$ICONSET/icon_512x512@2x.png"
iconutil -c icns "$ICONSET" -o "$APP_DIR/Contents/Resources/AppIcon.icns"

cp "$PROJECT_DIR/Resources/vendor/twitter-text.js" "$APP_DIR/Contents/Resources/"
cp "$PROJECT_DIR/Resources/vendor/"*-LICENSE.txt "$APP_DIR/Contents/Resources/"
cp "$PROJECT_DIR/skills/wireshadows/SKILL.md" "$APP_DIR/Contents/Resources/SKILL.md"
for helper in recovery maintenance retention application_recovery migrate; do
    cp "$PROJECT_DIR/tools/recovery/$helper.py" "$APP_DIR/Contents/Resources/"
done
for guide in RESEARCH_RECOVERY HISTORY_RETENTION SAVED_SEARCH_ALERTS APPLICATION_RECOVERY OPERATIONS \
    API_CONTRACT CONSUMER_RECOVERY DATA_RIGHTS SOURCE_HEALTH RESEARCH_LIBRARY AGENT_HANDOFF; do
    cp "$PROJECT_DIR/docs/$guide.md" "$APP_DIR/Contents/Resources/"
done
cp "$PROJECT_DIR/PRIVACY.md" "$APP_DIR/Contents/Resources/"

cp "$PROJECT_DIR/LICENSE" "$APP_DIR/Contents/Resources/LICENSE.txt"
(cd "$RES/vendor" && shasum -a 256 -c SHA256SUMS)
echo "==> Compiling ($ARCH)"
clang -std=c11 -Wall -Wextra -Werror -target arm64-apple-macos14.0 -O2 \
  -c "$SRC/Native/FeedTransfer.c" -o "$BUILD/FeedTransfer.o"
swiftc \
  -O -whole-module-optimization \
  -target arm64-apple-macos14.0 \
  -I "$SRC/Native" "$BUILD/FeedTransfer.o" -lcurl \
  -parse-as-library \
  -framework SwiftUI -framework AppKit -framework Foundation -framework Combine \
  -framework CryptoKit -framework Security -framework Network -framework JavaScriptCore -framework UserNotifications \
  -lsqlite3 -o "$APP_DIR/Contents/MacOS/$BIN_NAME" "$SRC"/*.swift
[[ "$(lipo -archs "$APP_DIR/Contents/MacOS/$BIN_NAME")" == arm64 ]]
chmod +x "$APP_DIR/Contents/MacOS/$BIN_NAME"

echo "==> Info.plist"
cat > "$APP_DIR/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>WireShadows</string>
    <key>CFBundleDisplayName</key><string>WireShadows</string>
    <key>CFBundleExecutable</key><string>$BIN_NAME</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.5.0</string>
    <key>CFBundleVersion</key><string>5</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>NSHumanReadableCopyright</key><string>Copyright © 2026 Shadowfetch. MIT License.</string>
    <key>LSRequiresNativeExecution</key><true/>
    <key>LSApplicationCategoryType</key><string>public.app-category.news</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSSupportsAutomaticTermination</key><false/>
    <key>LSUIElement</key><false/>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsLocalNetworking</key><true/>
    </dict>
</dict>
</plist>
EOF

python3 - "$PROJECT_DIR" "$APP_DIR/Contents/Resources/BuildInfo.json" "$ARCH" "$SIGN_IDENTITY" <<'PYINFO'
import datetime, json, pathlib, subprocess, sys
root, output, architecture, sign_identity = sys.argv[1:]
if (pathlib.Path(root)/'.git').exists():
    commit = subprocess.check_output(['git','-C',root,'rev-parse','HEAD'],text=True).strip()
    dirty = bool(subprocess.check_output(['git','-C',root,'status','--porcelain'],text=True).strip())
else:
    manifest = pathlib.Path(root)/'RELEASE-INFO.json'
    commit = json.loads(manifest.read_text()).get('source_commit') if manifest.exists() else None
    dirty = None  # Source archives have no Git working-tree integrity check.
signing = 'ad-hoc' if sign_identity == '-' else 'identity'
pathlib.Path(output).write_text(json.dumps(dict(source_commit=commit,source_dirty=dirty,architecture=architecture,
    built_at=datetime.datetime.now(datetime.timezone.utc).isoformat(),signing=signing,notarized=False),indent=2)+'\n')
PYINFO

if [[ "$SIGN_IDENTITY" == "-" ]]; then
  echo "==> Ad-hoc sign"
  codesign --force --deep --sign - "$APP_DIR"
else
  echo "==> Code sign ($SIGN_IDENTITY)"
  codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP_DIR"
fi
codesign --verify --deep --strict "$APP_DIR"
# Publish only a verified build. Never recursively remove a user-supplied directory.
if [[ -e "$OUTPUT/$APP_NAME.app" || -L "$OUTPUT/$APP_NAME.app" ]]; then
  mv "$OUTPUT/$APP_NAME.app" "$BUILD/previous.app"
fi
mv "$APP_DIR" "$OUTPUT/$APP_NAME.app"
APP_DIR="$OUTPUT/$APP_NAME.app"

if [[ "$INSTALL" == 1 ]]; then
  if [[ -e "$INSTALL_PATH" ]]; then
    echo "Refusing to overwrite $INSTALL_PATH." >&2
    exit 1
  fi
  mkdir "$INSTALL_PATH"
  ditto "$APP_DIR" "$INSTALL_PATH"
  codesign --verify --deep --strict "$INSTALL_PATH"
  echo "Installed: $INSTALL_PATH"
else
  echo "Built: $APP_DIR"
  echo "To install a new copy: ./build.sh --install"
fi
echo "Existing WireShadows applications and saved data were preserved."
