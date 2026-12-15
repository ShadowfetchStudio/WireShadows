"""Opt in with WIRE_LOAD_TEST=1. Synthetic content only. Reports wall times in ms."""
import json
import os
import sqlite3
import statistics

import pytest

from test_reader import reader, swift_harness
from test_worldmonitor import NOW
from agent_newsbot.stories import StoryStore


def seed(path):
    StoryStore(path)
    with sqlite3.connect(path) as db:
        for i in range(10_000):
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
    seed(db)
    cases = [
        ("latest", {}, 50),
        ("rare search", {"q": "orbit 9999"}, 1),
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
