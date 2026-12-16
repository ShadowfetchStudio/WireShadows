"""Kill a journal writer mid-transaction, repeatedly, and check what survives.

Usage: python3 tests/manual/crucible_crash.py <CrucibleStress binary> <new scratch home> [rounds]

Each round starts `CrucibleStress writer` (ingest, Mark All, undo and follows in a
loop), sends SIGKILL after a random delay, then runs `CrucibleStress verify`.
Every round must leave an intact database with consistent reader state.
"""
import json
import os
import pathlib
import random
import signal
import subprocess
import sys
import time

binary, home = sys.argv[1], pathlib.Path(sys.argv[2])
rounds = int(sys.argv[3]) if len(sys.argv) > 3 else 100
home.mkdir(parents=True)
db = home / "stories.sqlite"
env = dict(os.environ, WIRESHADOWS_HOME=str(home))
rng = random.Random(1234)
bad = 0
counts = []
for n in range(rounds):
    proc = subprocess.Popen([binary, "writer", str(db), str(n)], stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                            env=env, text=True)
    ready = proc.stdout.readline()
    time.sleep(rng.uniform(0.05, 2.5))
    proc.send_signal(signal.SIGKILL)
    proc.wait()
    wal = (home / "stories.sqlite-wal").stat().st_size if (home / "stories.sqlite-wal").exists() else 0
    check = subprocess.run([binary, "verify", str(db)], capture_output=True, text=True, env=env, timeout=300)
    try:
        result = json.loads(check.stdout.strip().splitlines()[-1])
    except (IndexError, json.JSONDecodeError):
        result = {"error": check.stderr[-500:]}
    ok = (result.get("integrity") == "ok" and all(result.get(k) == 0 for k in
          ("catalog_missing", "catalog_orphans", "catalog_revision_mismatch", "event_missing", "member_orphans",
           "read_ahead", "empty_state_rows")))
    bad += not ok
    counts.append(result.get("stories", -1))
    if not ok or n % 10 == 0:
        print(json.dumps({"round": n, "ok": ok, "wal_bytes_after_kill": wal, "ready": ready.strip(), **result}))
        sys.stdout.flush()
print(json.dumps({"rounds": rounds, "failed_rounds": bad, "stories_first": counts[0], "stories_last": counts[-1],
                  "monotonic": all(b >= a for a, b in zip(counts, counts[1:]))}))
sys.exit(1 if bad else 0)
