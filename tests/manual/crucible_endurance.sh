#!/bin/bash
# Run the Crucible endurance loop (ingest, pages, search, Mark All, undo) for a set time.
# Usage: bash tests/manual/crucible_endurance.sh <folder with CrucibleStress> <new scratch home> <minutes>
#   Build the folder first with tests/manual/crucible.sh. 480 minutes is the 8 h run.
#   Runs at nice 10. Writes <home>/endurance.jsonl: one in-process sample a minute
#   (footprint, resident, CPU time, p50 latencies, file sizes) plus external ps/footprint
#   samples, then prints a summary. Uses only <home>; never point it at a real library.
set -euo pipefail
bin="$(cd "${1:?CrucibleStress folder}" && pwd)"
home="${2:?new scratch home}"
minutes="${3:?minutes}"
[[ -e "$home" ]] && { echo "Choose a new home folder" >&2; exit 2; }
mkdir -p "$home"
home="$(cd "$home" && pwd)"
log="$home/endurance.jsonl"
echo "{\"uptime_start\": \"$(uptime)\"}" > "$log"
(cd "$bin" && WIRESHADOWS_HOME="$home" exec nice -n 10 ./CrucibleStress endurance "$home/stories.sqlite" "$minutes") >> "$log" 2>&1 &
pid=$!
while kill -0 "$pid" 2>/dev/null; do
  rss=$(ps -o rss= -p "$pid" 2>/dev/null | tr -d ' ' || true)
  fp=$(footprint -p "$pid" 2>/dev/null | awk '/phys_footprint:/ {print $2, $3; exit}' || true)
  cpu=$(ps -o %cpu= -p "$pid" 2>/dev/null | tr -d ' ' || true)
  echo "{\"external\": true, \"t\": $(date +%s), \"rss_kib\": \"${rss}\", \"footprint\": \"${fp}\", \"cpu_pct\": \"${cpu}\", \"load\": \"$(uptime | sed 's/.*load averages: //')\"}" >> "$log"
  sleep 60
done
status=0; wait "$pid" || status=$?
echo "{\"uptime_end\": \"$(uptime)\", \"exit\": $status}" >> "$log"
python3 "$(dirname "$0")/crucible_endurance_summary.py" "$log"
exit "$status"
