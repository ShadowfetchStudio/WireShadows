#!/bin/bash
# Usage: bash tests/manual/render.sh /path/to/a/new/folder
set -euo pipefail
cd "$(dirname "$0")/../.."
: "${1:?Supply a new output folder}"
mkdir -m 700 "$1"
out="$(cd "$1" && pwd)"
mkdir -m 700 "$out/home" "$out/tmp" "$out/AgentNewsBot"
export HOME="$out/home" CFFIXED_USER_HOME="$out/home" TMPDIR="$out/tmp/"
export CLANG_MODULE_CACHE_PATH="$out/modules" SWIFT_MODULECACHE_PATH="$out/swift"
export PYTHONDONTWRITEBYTECODE=1
cp Resources/vendor/twitter-text.js "$out/"
clang -std=c11 -Wall -Wextra -Werror -target arm64-apple-macos14.0 -O2 \
  -c Sources/Native/FeedTransfer.c -o "$out/FeedTransfer.o"
sources=()
for file in Sources/*.swift; do
  [[ "$file" == Sources/App.swift ]] || sources+=("$file")
done
swiftc -Onone -whole-module-optimization -target arm64-apple-macos14.0 -parse-as-library \
  -I Sources/Native -lcurl -lsqlite3 "$out/FeedTransfer.o" -o "$out/RenderReader" \
  "${sources[@]}" tests/manual/RenderReader.swift
# A brand-new Mac with no older library.
WIRESHADOWS_HOME="$out/fresh-profile" "$out/RenderReader"
# A synthetic marker exercises the legacy welcome branch without a real library.
touch "$out/AgentNewsBot/stories.sqlite"
WIRESHADOWS_HOME="$out/new-profile" "$out/RenderReader"
export WIRESHADOWS_HOME="$out/synthetic"
"${PYTHON:-python3}" tests/manual/seed_reader.py "$WIRESHADOWS_HOME"
"$out/RenderReader"
