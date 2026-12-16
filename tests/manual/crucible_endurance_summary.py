"""Summarize crucible_endurance.sh logs: memory and CPU slopes, latency drift, final check.

Usage: python3 tests/manual/crucible_endurance_summary.py <endurance.jsonl>...
Slopes are least-squares fits in MiB per hour. The second-half slope skips warm-up.
"""
import json
import sys


def slope(xs, ys):
    n = len(xs)
    if n < 2:
        return 0.0
    mx, my = sum(xs) / n, sum(ys) / n
    d = sum((x - mx) ** 2 for x in xs)
    return sum((x - mx) * (y - my) for x, y in zip(xs, ys)) / d if d else 0.0


for path in sys.argv[1:]:
    rows, ext, other = [], [], []
    for line in open(path):
        try:
            r = json.loads(line)
        except json.JSONDecodeError:
            continue
        if r.get("phase") == "endurance":
            rows.append(r)
        elif r.get("external"):
            ext.append(r)
        else:
            other.append(r)
    if not rows:
        print(path, "no samples")
        continue
    t0 = rows[0]["t"]
    hours = [(r["t"] - t0) / 3600 for r in rows]
    half = len(rows) // 2
    fp = [r["footprint_mib"] for r in rows]
    rs = [r["resident_mib"] for r in rows]
    span = rows[-1]["t"] - t0
    print(path, "samples", len(rows), "minutes %.1f" % (span / 60), "cycles", rows[-1]["cycle"])
    print("  footprint MiB first/min/max/last %.1f/%.1f/%.1f/%.1f slope %.2f MiB/h (second half %.2f)"
          % (fp[0], min(fp), max(fp), fp[-1], slope(hours, fp), slope(hours[half:], fp[half:])))
    print("  resident MiB first/max/last %.1f/%.1f/%.1f slope %.2f MiB/h (second half %.2f)"
          % (rs[0], max(rs), rs[-1], slope(hours, rs), slope(hours[half:], rs[half:])))
    if span:
        print("  CPU %.1f%% of a core; db MiB %.1f -> %.1f; seen MiB %.1f -> %.1f; WAL max %.2f MiB"
              % (100 * (rows[-1]["cpu_s"] - rows[0]["cpu_s"]) / span, rows[0]["db_mib"], rows[-1]["db_mib"],
                 rows[0]["seen_mib"], rows[-1]["seen_mib"], max(r["wal_mib"] for r in rows)))
    for key in ("ingest_p50", "page_p50", "search_p50", "mark_all_p50"):
        print("  %s first %.1f last %.1f ms" % (key, rows[0][key], rows[-1][key]))
    scale = {"B": 1 / 1024 ** 2, "KB": 1 / 1024, "MB": 1.0, "GB": 1024.0}
    sizes = [float(e["footprint"].split()[0]) * scale.get(e["footprint"].split()[-1], 1.0)
             for e in ext if e.get("footprint")]
    if sizes:
        print("  external footprint MB first/max/last %.1f/%.1f/%.1f" % (sizes[0], max(sizes), sizes[-1]))
        print("  load first", ext[0]["load"], "last", ext[-1]["load"])
    for r in other:
        print("  ", json.dumps(r)[:240])
