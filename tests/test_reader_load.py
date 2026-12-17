"""Opt in with WIRE_LOAD_TEST=1. Synthetic content only. Reports wall times in ms."""
import json
import os
import sqlite3
import statistics

import pytest

from test_reader import reader, swift_harness
from test_worldmonitor import NOW
from agent_newsbot.stories import StoryStore


def seed(path, count=10_000):
    StoryStore(path)
    with sqlite3.connect(path) as db:
        for i in range(count):
            sid = f"story-{i:05d}"
            title = f"Atlas satellite report for orbit {i}"
            sources = []
            for n in range(10):
                item = dict(source=f"Publication {n}", title=title,
                            summary=f"Source {n} recorded new cloud data from pass {i} over the Pacific.",
                            published=NOW.isoformat())
                sources.append(dict(**item, url=f"https://example.org/{i}/{n}", observations={"direct": item}))
            story = dict(id=sid, desk="science", desks=["science", "tech"], first_seen=NOW.isoformat(),
                         updated_at=NOW.isoformat(), sources=sources, revision=5,
                         title=title, source=sources[0]["source"], published=NOW.isoformat(),
                         url=sources[0]["url"], summary=sources[0]["summary"])
            for rev in range(1, 6):
                evidence = dict(story, revision=rev)
                db.execute("INSERT INTO events(story_id,payload) VALUES(?,?)",
                           (sid, json.dumps(evidence, separators=(",", ":"))))
            story["event_seq"] = (i + 1) * 5
            db.execute("INSERT INTO stories VALUES (?,?,?)",
                       (sid, json.dumps(story, separators=(",", ":")), NOW.timestamp()))
            db.executemany("INSERT INTO members VALUES (?,?)", [(s["url"], sid) for s in sources])
            if i % 25 == 0:
                db.execute("INSERT INTO editorial VALUES (?,?)", (sid, '{"bookmarked":true,"version":1}'))


@pytest.mark.skipif(os.environ.get("WIRE_LOAD_TEST") != "1", reason="large synthetic benchmark")
def test_reader_load(reader, tmp_path):
    db = tmp_path / "stories.sqlite"
    count = int(os.environ.get("WIRE_LOAD_COUNT", "10000"))
    assert count in (10000, 30000)
    seed(db, count=count)
    cases = [
        ("latest", {}, 50),
        ("rare search", {"q": f"orbit {count - 1}"}, 1),
        ("absent", {"q": "nonmatching term"}, 0),
        ("saved", {"saved": True}, 50),
        ("publisher", {"source": "Publication 8", "sort": "Source"}, 50),
        ("desk", {"desk": "tech", "sort": "Desk"}, 50),
    ]
    for name, query, size in cases:
        response = reader(db, repeat=25, **query)
        assert len(response["items"]) == size
        times = response["times"]
        print(f"{name}: setup {response['setup']:.1f} ms, p50 {statistics.median(times):.1f} ms, "
              f"p95 {sorted(times)[23]:.1f} ms")
        if size == 50:
            second = reader(db, cursor=response["next"], **query)
            assert len(second["items"]) == 50
            assert set(r["id"] for r in response["items"]).isdisjoint(r["id"] for r in second["items"])
    print(f"Database size {db.stat().st_size / 1024 ** 2:.1f} MiB")


def test_reader_page_boundaries_and_filter_position(tmp_path, swift_harness):
    import subprocess

    home = tmp_path / "paging-workflow"
    home.mkdir()
    seed(home / "stories.sqlite", count=105)
    env = dict(os.environ, WIRESHADOWS_HOME=str(home), HOME=str(tmp_path),
               CFFIXED_USER_HOME=str(tmp_path))
    result = json.loads(subprocess.check_output([swift_harness, "paging-workflow"],
                                                env=env, timeout=30))
    assert result["nextPage"] == "story-00050", result
    assert result["previousPage"] == "story-00049", result
    assert result["afterRead"] == "story-00018", result
    assert result["final"] == "story-00104" and result["page"] == 3, result
    assert result["retried"], result
    assert result["autoRead"] and result["passivePage"], result
    assert result["atEnd"] and result["reset"] and result["survivedFailure"], result


def test_triage_queue_bulk_marks_undo_next_unread_and_kept_row(tmp_path, swift_harness):
    import subprocess

    home = tmp_path / "triage-workflow"
    home.mkdir()
    seed(home / "stories.sqlite", count=105)
    env = dict(os.environ, WIRESHADOWS_HOME=str(home), HOME=str(tmp_path),
               CFFIXED_USER_HOME=str(tmp_path))
    result = json.loads(subprocess.check_output([swift_harness, "triage-workflow"], env=env, timeout=60))
    assert result.pop("error") == "", result
    # Each key names one behavior; all of them must hold.
    assert result == dict.fromkeys([
        "queued", "filteredMarked", "filteredUndo", "filteredRedo", "filteredUndoAgain", "allPages", "bannerUndo",
        "older", "olderUndo", "nextAcrossPages", "nextWraps", "nextCycles",
        "autoMarkInUnread", "staysUntilReload", "leftAfterMove"], True), result


def test_mismatched_payload_cannot_redirect_reader_actions(tmp_path, reader):
    path = tmp_path / "stories.sqlite"
    seed(path, count=2)
    assert len(reader(path)["items"]) == 2
    with sqlite3.connect(path) as db:
        db.execute("UPDATE stories SET payload=(SELECT payload FROM stories WHERE id='story-00001') "
                   "WHERE id='story-00000'")
    assert reader(path) == {"error": "storage"}


def test_reopen_repairs_missing_search_rows_without_changing_stories(tmp_path, reader):
    path = tmp_path / "offline.sqlite"
    seed(path, count=105)
    assert len(reader(path, q="orbit 104")["items"]) == 1
    with sqlite3.connect(path) as db:
        before = db.execute("SELECT id,payload FROM stories ORDER BY id").fetchall()
        db.execute("DELETE FROM reader_catalog WHERE story_id IN ('story-00000','story-00104')")
    assert len(reader(path, q="orbit 104")["items"]) == 1
    with sqlite3.connect(path) as db:
        assert db.execute("SELECT COUNT(*) FROM reader_catalog").fetchone() == (105,)
        assert db.execute("SELECT id,payload FROM stories ORDER BY id").fetchall() == before
        assert db.execute("PRAGMA integrity_check").fetchone() == ("ok",)


def test_initial_catalog_rejects_mismatched_payload_even_outside_filter(tmp_path, reader):
    path = tmp_path / "first-open.sqlite"
    seed(path, count=105)
    with sqlite3.connect(path) as db:
        original = db.execute("SELECT payload FROM stories WHERE id='story-00104'").fetchone()
        db.execute("UPDATE stories SET payload=(SELECT payload FROM stories WHERE id='story-00001') "
                   "WHERE id='story-00104'")
    assert reader(path, q="orbit 20") == {"error": "storage"}
    with sqlite3.connect(path) as db:
        db.execute("UPDATE stories SET payload=? WHERE id='story-00104'", original)
    assert len(reader(path, q="orbit 104")["items"]) == 1


@pytest.mark.parametrize("mode", ["update", "replace"])
def test_reader_reindexes_changed_evidence_on_reopen(tmp_path, reader, mode):
    path = tmp_path / "restored.sqlite"
    seed(path, count=4)
    assert len(reader(path, saved=True)["items"]) == 1
    with sqlite3.connect(path) as db:
        sid = "story-00000"
        payload, updated = db.execute("SELECT payload,updated FROM stories WHERE id=?", (sid,)).fetchone()
        story = json.loads(payload)
        story["title"] = "Glacier survey"
        if mode == "update":
            db.execute("UPDATE stories SET payload=? WHERE id=?", (json.dumps(story), sid))
        else:
            db.execute("INSERT OR REPLACE INTO stories VALUES (?,?,?)", (sid, json.dumps(story), updated))
        db.execute("DELETE FROM stories WHERE id='story-00003'")
    assert len(reader(path, q="Glacier", saved=True)["items"]) == 1
    with sqlite3.connect(path) as db:
        assert db.execute("SELECT count(*) FROM reader_catalog").fetchone() == (3,)
        assert db.execute("PRAGMA integrity_check").fetchone() == ("ok",)
