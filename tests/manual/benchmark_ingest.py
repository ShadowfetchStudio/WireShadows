"""Exercise the compiled Swift harness in a new folder with distinct and grouped reports."""
import hashlib
import json
from pathlib import Path
import sqlite3
import subprocess
import sys
import time


def benchmark(binary, folder):
    folder.mkdir(mode=0o700)
    db = folder / "stories.sqlite"

    def ingest(start, count, duplicate=False):
        batch = []
        for i in range(start, start + count):
            url = f"https://example.org/{'second' if duplicate else 'first'}/{i:04}"
            batch.append(dict(id=hashlib.sha256(url.encode()).hexdigest()[:16], desk="science",
                              title=f"Observatory publishes survey field number {i}", url=url, source="Example",
                              summary="A synthetic survey report.", hashtags=["#Research"], extra={}))
        data = folder / "articles.json"
        data.write_text(json.dumps(batch))
        t = time.perf_counter()
        result = json.loads(subprocess.check_output([binary, "ingest", db, data]))
        print(f"{count} reports, {len(result['articles'])} changes in {time.perf_counter()-t:.3f}s", flush=True)
        return result["articles"]

    assert len(ingest(0, 200)) == 200
    assert len(ingest(200, 200)) == 200
    assert not ingest(200, 200)
    assert all(len(row["sources"]) == 2 for row in ingest(350, 50, duplicate=True))
    with sqlite3.connect(db) as conn:
        assert conn.execute("SELECT count(*) FROM stories").fetchone()[0] == 400
        assert conn.execute("SELECT count(*) FROM events").fetchone()[0] == 450
        assert conn.execute("SELECT count(*) FROM members").fetchone()[0] == 450


if __name__ == "__main__":
    benchmark(Path(sys.argv[1]).resolve(), Path(sys.argv[2]))
