#!/bin/bash
# Supply an empty destination and optionally a different source checkout.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
mkdir -m 700 "${1:?Supply a new folder}"
out="$(cd "$1" && pwd)"
cd "${2:-$root}"
mkdir "$out/home" "$out/tmp"
export HOME="$out/home" CFFIXED_USER_HOME="$out/home" TMPDIR="$out/tmp/"
export CLANG_MODULE_CACHE_PATH="$out/modules" PYTHONDONTWRITEBYTECODE=1
cp Resources/vendor/twitter-text.js "$out/"
clang -std=c11 -Wall -Wextra -Werror -target arm64-apple-macos14.0 -O2 \
    -c Sources/Native/FeedTransfer.c -o "$out/FeedTransfer.o"
files=()
for file in Sources/*.swift; do
    [[ "$file" == Sources/App.swift ]] || files+=("$file")
done
swiftc -Onone -whole-module-optimization -target arm64-apple-macos14.0 -parse-as-library \
    -I Sources/Native -lcurl -lsqlite3 "$out/FeedTransfer.o" -o "$out/jobs" \
    "${files[@]}" "$root/tests/manual/JobTiming.swift"
for i in {1..5}; do
    mkdir "$out/$i"
    export WIRESHADOWS_HOME="$out/$i/job-fixture"
    "${PYTHON:-python3}" "$root/tests/manual/seed_reader.py" "$WIRESHADOWS_HOME" >/dev/null
    "$out/jobs"
    "$out/jobs"
done
