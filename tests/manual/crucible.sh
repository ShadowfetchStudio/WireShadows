#!/bin/bash
# Build the Crucible stress tools into a new scratch folder.
# Usage: bash tests/manual/crucible.sh /path/to/new/folder [extra swiftc flags...]
#   CrucibleStress  optimized Swift harness over the app sources (scale, concurrency,
#                   crash, corruption, hostile feed and endurance modes)
#   transport-fuzz  the libcurl transport against loopback servers (see crucible_transport.py)
set -euo pipefail
cd "$(dirname "$0")/../.."
: "${1:?Supply an output folder}"
mkdir -p "$1"
out="$(cd "$1" && pwd)"
shift
sanitize="${CRUCIBLE_SANITIZE:-}"
cflags=(-std=c11 -Wall -Wextra -Werror -target arm64-apple-macos14.0 -O2 -g)
sflags=(-O -whole-module-optimization -target arm64-apple-macos14.0 -parse-as-library -g)
if [[ -n "$sanitize" ]]; then
  cflags+=("-fsanitize=$sanitize")
  sflags=(-Onone -target arm64-apple-macos14.0 -parse-as-library -g "-sanitize=$sanitize")
fi
clang "${cflags[@]}" -c Sources/Native/FeedTransfer.c -o "$out/FeedTransfer.o"
root="$(pwd)"
sources=()
for file in "$root"/Sources/*.swift; do
  [[ "$file" == "$root/Sources/App.swift" ]] || sources+=("$file")
done
# Build from the output folder so swiftc's intermediate module files stay out of the repo.
(cd "$out" && swiftc "${sflags[@]}" "$@" -module-name CrucibleStress -I "$root/Sources/Native" \
  -lcurl -lsqlite3 "$out/FeedTransfer.o" -o "$out/CrucibleStress" "${sources[@]}" \
  "$root/tests/manual/CrucibleStress.swift")
cp Resources/vendor/twitter-text.js "$out/"
if [[ -f tests/manual/crucible_transport.c ]]; then
  tflags=()
  for flag in "${cflags[@]}"; do [[ "$flag" == -Werror ]] || tflags+=("$flag"); done
  clang "${tflags[@]}" tests/manual/crucible_transport.c -lcurl -o "$out/transport-fuzz"
fi
echo "Built $out"
