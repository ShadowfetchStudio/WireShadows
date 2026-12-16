"""Damage copies of a synthetic journal and open each through the app's store.

Usage: python3 tests/manual/crucible_corrupt.py <CrucibleStress binary> <source journal> <new scratch folder>

Each case copies the journal into its own home, damages it, then runs
`CrucibleStress corrupt-open`, which calls reader, search, storage, ingest and
Mark All paths. The process must not crash, and the damaged file must not be
replaced or deleted.
"""
import hashlib
import json
import os
import pathlib
import shutil
import sqlite3
import subprocess
import sys

binary, source, root = sys.argv[1], pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3])
root.mkdir(parents=True)
size = source.stat().st_size


def page_of(table):
    with sqlite3.connect(source) as db:
        return db.execute("SELECT rootpage FROM sqlite_master WHERE name=?", (table,)).fetchone()[0]


def overwrite(offset, data):
    def damage(path):
        with open(path, "r+b") as f:
            f.seek(offset)
            f.write(data)
    return damage


def truncate(length):
    def damage(path):
        os.truncate(path, length)
    return damage


def wal_garbage(path):
    with open(str(path) + "-wal", "wb") as f:
        f.write(b"\x37\x7f\x06\x82" + os.urandom(64 * 1024))


page = 4096
CASES = {
    "intact": lambda p: None,
    "header-zeroed": overwrite(0, b"\0" * 100),
    "not-sqlite": overwrite(0, b"This is not a database file at all." * 4),
    "schema-page-garbage": overwrite(100, os.urandom(page - 100)),
    "catalog-root-garbage": overwrite((page_of("reader_catalog") - 1) * page, os.urandom(page)),
    "stories-root-garbage": overwrite((page_of("stories") - 1) * page, os.urandom(page)),
    "middle-garbage": overwrite(size // 2, os.urandom(64 * 1024)),
    "tail-garbage": overwrite(size - 8 * page, os.urandom(8 * page)),
    "truncated-half": truncate(size // 2),
    "truncated-odd": truncate(size - 1234),
    "wal-garbage": wal_garbage,
}

failures = 0
for name, damage in CASES.items():
    home = root / name
    home.mkdir()
    db = home / "stories.sqlite"
    shutil.copyfile(source, db)
    os.chmod(db, 0o600)
    damage(db)
    before = hashlib.sha256(db.read_bytes()).hexdigest()
    proc = subprocess.run([binary, "corrupt-open", str(db)], capture_output=True, text=True, timeout=600,
                          env=dict(os.environ, WIRESHADOWS_HOME=str(home)))
    crashed = proc.returncode != 0
    try:
        outcome = json.loads(proc.stdout.strip().splitlines()[-1])
    except (IndexError, json.JSONDecodeError):
        outcome = {}
    exists = db.exists()
    changed = exists and hashlib.sha256(db.read_bytes()).hexdigest() != before
    failures += crashed or not exists
    print(json.dumps({"case": name, "crashed": crashed, "returncode": proc.returncode, "file_kept": exists,
                      "file_changed": changed, **{k: str(v)[:90] for k, v in outcome.items() if k not in ("t", "phase")},
                      **({"stderr": proc.stderr[-400:]} if crashed else {})}))
print(json.dumps({"cases": len(CASES), "crashes_or_lost_files": failures}))
sys.exit(1 if failures else 0)
