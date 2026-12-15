"""Build the actual previous Mac storage code and recover its output.
Opt-in because this requires the original commit in local Git history.
"""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import shutil
import sqlite3
import subprocess
import sys

import pytest

from test_worldmonitor import ROOT, swift, swift_harness

LEGACY = "5cbbec4ffcbff85a2805cdcbe69d0b46d3ed3048"


def fingerprint(folder):
    return {path.relative_to(folder): hashlib.sha256(path.read_bytes()).hexdigest()
            for path in folder.rglob("*") if path.is_file() and not path.name.endswith(("-shm", "-wal"))}


@pytest.mark.skipif(os.environ.get("WIRE_LEGACY_TEST") != "1", reason="requires full Git history")
def test_native_140_backup_import_reconcile(swift_harness, tmp_path):
    legacy = tmp_path / "original"
    legacy.mkdir()
    tar = tmp_path / "original.tar"
    subprocess.run(["git", "archive", "--format=tar", "-o", tar, LEGACY, "Sources",
                    "linux/agent_newsbot/vendor/twitter-text.js"], cwd=ROOT, check=True)
    subprocess.run(["tar", "-xf", tar, "-C", legacy], check=True)
    shutil.copyfile(legacy / "linux/agent_newsbot/vendor/twitter-text.js", legacy / "twitter-text.js")
    sources = sorted(p for p in (legacy / "Sources").glob("*.swift") if p.name != "App.swift")
    binary = legacy / "seed"
    subprocess.run(["swiftc", "-whole-module-optimization", "-target", "arm64-apple-macos14.0",
                    "-parse-as-library", "-o", binary, *sources, ROOT / "tests/manual/SeedLegacy.swift"], check=True)
    old = legacy / "AgentNewsBot"
    config = tmp_path / "test.plist"
    config.write_bytes(plistlib.dumps(dict(appearance="dark", enabledDesks=["science"], autoRefresh=False)))
    subprocess.run([binary], env=dict(os.environ, AGENT_NEWSBOT_HOME=str(old), CFFIXED_USER_HOME=str(legacy),
                                      HOME=str(legacy)), check=True, timeout=30)
    assert (old / "Exports/latest.json").stat().st_nlink == 2
    before = fingerprint(old)
    new = tmp_path / "WireShadows"
    archive = tmp_path / "new-archive"
    helpers = Path(os.environ.get("WIRE_TEST_RESOURCES", ROOT / "tools/recovery"))
    command = ["migration", new, helpers / "migrate.py", sys.executable, archive]
    info = swift(swift_harness, *command, "backup-application", old, config)
    assert info.get("kind") == "application" and info["theme"] == "dark", info
    assert info["roots"] == ["snapshots"]
    review = swift(swift_harness, *command, "review", "snapshots")
    assert not new.exists() and review["counts"] == info["counts"]
    assert swift(swift_harness, *command, "activate", "snapshots") == review
    assert fingerprint(old) == before
    assert (new / "bridge.token").read_bytes() != (old / "bridge.token").read_bytes()
    assert (new / "Exports/latest.json").stat().st_nlink == 1
    assert (new / "Exports/latest.json").read_bytes() == (old / "Exports/latest.json").read_bytes()
    assert (new / "seen.sqlite").exists() and (new / "source-health.sqlite").exists()

    def read(profile, database="stories.sqlite"):
        return sqlite3.connect((profile / database).as_uri() + "?mode=ro", uri=True)

    with read(old, "seen.sqlite") as prior, read(new, "seen.sqlite") as current:
        for table in ("seen", "feed_documents", "feed_cache", "quotes"):
            sql = f"SELECT * FROM {table} ORDER BY rowid"
            assert prior.execute(sql).fetchall() == current.execute(sql).fetchall(), table
        assert current.execute("SELECT count(*) FROM seen").fetchone() == (1,)

    with read(old, "source-health.sqlite") as prior, read(new, "source-health.sqlite") as current:
        def records(db):
            return {key: json.loads(value) for key, value in db.execute("SELECT id, payload FROM source_health")}
        checks = records(prior)
        assert len(checks) == 2 and any(row.get("lease") for row in checks.values())
        assert records(current) == {key: dict(row, lease="", lease_until=0) for key, row in checks.items()}

    with read(old) as prior, read(new) as current:
        for table in ("stories", "events", "members", "editorial", "identity_aliases", "watch_matches",
                      "watch_alerts", "library_preferences", "group_repairs"):
            sql = f"SELECT * FROM {table} ORDER BY rowid"
            assert prior.execute(sql).fetchall() == current.execute(sql).fetchall(), table
        assert current.execute("SELECT count(*) FROM events").fetchone() == (2,)
        assert current.execute("SELECT count(*) FROM members").fetchone() == (2,)
        assert current.execute("SELECT count(*) FROM watch_matches").fetchone() == (1,)
        assert current.execute("SELECT cursor,offered FROM consumers").fetchone() == (1, 1)
        previous, lease_length = prior.execute("SELECT generation,length(lease_token) FROM consumer_meta").fetchone()
        assert lease_length > 0
        assert current.execute("SELECT generation,lease_token FROM consumer_meta").fetchone() == (previous + 1, "")
        assert current.execute("SELECT last_ack FROM consumer_meta").fetchall() == prior.execute(
            "SELECT last_ack FROM consumer_meta").fetchall()
        editorial = json.loads(current.execute("SELECT payload FROM editorial").fetchone()[0])
        assert editorial["bookmarked"] and editorial["platforms"]["x"]["status"] == "approved"
        assert current.execute("PRAGMA integrity_check").fetchone() == ("ok",)
    query = tmp_path / "query.json"
    query.write_text(json.dumps(dict(q="Lunar", saved=True)))
    result = swift(swift_harness, "reader", new / "stories.sqlite", query)
    assert result["saved"] == result["alerts"] == len(result["items"]) == 1
    assert result["items"][0]["reports"] == 2 and result["items"][0]["revision"] == 2
    assert fingerprint(old) == before
