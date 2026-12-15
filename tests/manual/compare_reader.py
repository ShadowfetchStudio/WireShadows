"""Compare two trusted native test harnesses on a temporary synthetic journal."""
import argparse
import json
import os
from pathlib import Path
import re
from statistics import median
import subprocess
import sys
from tempfile import TemporaryDirectory

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from test_reader_load import seed


def measure(binary, database, request):
    process = subprocess.run(["/usr/bin/time", "-l", binary, "reader", database, request],
                             capture_output=True, text=True, check=True, timeout=90)
    result = json.loads(process.stdout)
    rss = int(re.search(r"(\d+)\s+maximum resident", process.stderr)[1]) / 2**20
    user = float(re.search(r"([\d.]+) user", process.stderr)[1])
    return [item["id"] for item in result["items"]], result["times"], rss, user


def compare(root, binaries):
    database, request = root / "stories.sqlite", root / "query.json"
    seed(database)
    print("query variant samples median_ms p95_ms peak_MiB user_seconds")
    for name, query, count in [
        ("latest", {}, 50), ("saved", {"saved": True}, 50),
        ("publisher", {"source": "Publication 8", "sort": "Source"}, 50),
        ("desk", {"desk": "tech", "sort": "Desk"}, 50),
        ("rare", {"q": "orbit 9999"}, 1), ("absent", {"q": "nonmatching term"}, 0),
    ]:
        request.write_text(json.dumps(dict(query, repeat=40)))
        expected = None
        results = {"before": [], "after": []}
        for order in [(0, 1), (1, 0)] * 2:
            for index in order:
                ids, times, rss, user = measure(binaries[index], database, request)
                if expected is None:
                    expected = ids
                if len(ids) != count or ids != expected or len(times) != 40:
                    raise ValueError(f"Inconsistent results for {name}")
                results[("before", "after")[index]].append((times, rss, user))
        for variant, runs in results.items():
            samples = sorted(t for times, _, _ in runs for t in times)
            print(name, variant, len(samples), f"{median(samples):.2f}", f"{samples[151]:.2f}",
                  f"{median(run[1] for run in runs):.2f}", f"{median(run[2] for run in runs):.2f}",
                  flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("candidate", type=Path)
    args = parser.parse_args()
    with TemporaryDirectory() as folder:
        os.environ.update(HOME=folder, CFFIXED_USER_HOME=folder, WIRESHADOWS_HOME=folder + "/native",
                          AGENT_NEWSBOT_HOME=folder + "/reference")
        compare(Path(folder), (args.baseline.resolve(), args.candidate.resolve()))
