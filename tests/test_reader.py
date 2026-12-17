"""Exercise the real Swift journal through a fresh process for each reader action."""
from datetime import timedelta
import json
import os
from pathlib import Path
import select
import sqlite3
import subprocess

import pytest

from test_worldmonitor import NOW, agent_response, article, journal_runtime, swift_harness, swift
from agent_newsbot import recovery
from agent_newsbot.stories import StoryStore
from manual import seed_reader


@pytest.fixture
def reader(swift_harness, tmp_path):
    def perform(path, **options):
        file = tmp_path / "reader.json"
        file.write_text(json.dumps(options))
        return swift(swift_harness, "reader", path, file)
    return perform


native = pytest.mark.parametrize("journal_runtime", ["swift"], indirect=True)


def test_engine_retries_exact_batch_after_later_network_failure(tmp_path, swift_harness):
    env = dict(os.environ, WIRESHADOWS_HOME=str(tmp_path / "refresh-workflow"),
               CFFIXED_USER_HOME=str(tmp_path), HOME=str(tmp_path))
    result = json.loads(subprocess.check_output([swift_harness, "refresh-workflow"], env=env, timeout=40))
    assert result["totalCalls"] == 4 and result["events"] == 2, result
    assert all(result.values()), result


def test_local_notification_privacy_quiet_hours_cursors_and_routing(tmp_path, swift_harness):
    env = dict(os.environ, WIRESHADOWS_HOME=str(tmp_path / "notice-workflow"),
               CFFIXED_USER_HOME=str(tmp_path), HOME=str(tmp_path))
    result = json.loads(subprocess.check_output([swift_harness, "notice-workflow"], env=env, timeout=35))
    assert len(result) >= 18 and all(result.values()), result


def test_offline_launch_reader_navigation_and_reopen(tmp_path, swift_harness):
    home = tmp_path / "reader-workflow"
    seed_reader.seed(home)
    env = dict(os.environ, WIRESHADOWS_HOME=str(home), CFFIXED_USER_HOME=str(tmp_path), HOME=str(tmp_path))

    def run(mode):
        return json.loads(subprocess.check_output([swift_harness, "reader-workflow", mode], env=env, timeout=35))

    first = run("visit")
    assert first["current"] == first["carried"] == 12 and first["cache"] == "stale"
    assert first["saved"] == 3 and first["reports"] == 2 and first["alerts"] == 1
    assert first["unchangedNotifications"] == 0 and first["updatedNotifications"] == 1
    assert all(first[key] for key in ("headlinesOff", "counts", "singleLine", "menuProtected", "menuOpened",
                                     "muteApplied", "menuHidden"))
    assert first["headlines"] == [row[2] for row in seed_reader.REPORTS[:5]]
    assert first["worldHeadlines"] == [row[2] for row in seed_reader.REPORTS if row[0] == "world"]
    assert not any(first[key] for key in ("listening", "auto", "agents", "connector", "error"))
    assert first["refined"] and first["publisher"]
    assert first["selectionStable"] and first["restored"] and first["empty"]
    assert first["noNew"] and first["muted"]
    assert first["digestNoUpdates"] and first["digestProtected"] and first["noEmptyDigest"]
    digest = first["digestPreview"]
    assert digest.startswith("WireShadows · Today · Page 1\n")
    assert digest.count("https://example.org/news/") == 10 and " · 2 reports" in digest
    assert "Source excerpt" not in digest and first["digestExcerpts"].count("Source excerpt · ") == 12
    assert all("Synthetic notes" not in first[key] for key in ("digestPreview", "digestExcerpts", "filteredDigest"))
    for i, row in enumerate(seed_reader.REPORTS):
        assert (row[2] in digest) == (i < 10)
        assert (row[2] in first["filteredDigest"]) == (i == 11)
    saved = home / "reading.txt"
    assert saved.read_text() == digest and saved.stat().st_mode & 0o777 == 0o600
    assert first["search"] == [seed_reader.REPORTS[-1][2]]
    assert first["reviewUpdates"] and first["acknowledged"] and first["independent"]
    assert first["following"] == [seed_reader.REPORTS[0][2]]
    assert first["updatedSaved"] == 4
    second = run("reopen")
    assert second["saved"] == 4 and second["followed"] == 1 and second["alerts"] == 1
    assert second["lastRead"] and not second["topRead"]
    assert not (home / "bridge.token").exists()


def test_handoff_requires_review_and_uses_exact_preview_once(tmp_path, swift_harness):
    home = tmp_path / "reader-workflow"
    seed_reader.seed(home)
    env = dict(os.environ, WIRESHADOWS_HOME=str(home), CFFIXED_USER_HOME=str(tmp_path), HOME=str(tmp_path))
    value = {"choices": [{"message": {"role": "assistant", "content": "Test reply"}, "finish_reason": "stop"}]}
    with agent_response(value) as (base, calls):
        result = json.loads(subprocess.check_output(
            [swift_harness, "reader-workflow", "handoff", base], env=env, timeout=35))
    assert result["disabled"] and result["onlyLast"] and result["rerouteRejected"]
    assert result["initial"] == 8 and result["page"] == 12
    assert result["emptyRejected"] and result["unknownRejected"] and result["limit"]
    assert result["reply"] == "Test reply" and len(calls) == 1
    path, body = calls[0]
    assert path == "/v1/chat/completions" and body["model"] == "reader-test"
    assert body["messages"] == [{"role": "user", "content": result["preview"]}]
    assert "Synthetic notes" not in result["preview"] and "Sky Bulletin" in result["preview"]
    assert result["preview"].count("\nTitle: ") == 8
    for index, row in enumerate(seed_reader.REPORTS):
        assert (row[2] in result["preview"]) == (index < 8)


def test_timeline_boundary_diffs_and_concurrent_revision(tmp_path, swift_harness):
    path = tmp_path / "stories.sqlite"
    source = StoryStore(path)
    for i in range(6):
        sid = source.ingest([article(summary=f"Release {i}")])[0]["id"]

    def page(cursor="newest"):
        return swift(swift_harness, "revision-page", path, sid, cursor, 2)

    first = page()
    assert first["revisions"][0]["diff"]["summary"]["before"] == "Release 3"
    source.ingest([article(summary="Incoming revision")])
    second = page(first["earlier"])
    last = page(second["earlier"])
    assert last["earlier"] is None
    assert [[r["story"]["revision"] for r in result["revisions"]]
            for result in (first, second, last)] == [[5, 6], [3, 4], [1, 2]]
    with sqlite3.connect(path) as db:
        db.execute("DELETE FROM events WHERE seq=4")
    gap = page(7)["revisions"][0]
    assert gap["history_gap_before"] and not gap["diff"]


@native
def test_mark_page_rolls_back_on_stale_selection(journal_runtime, reader):
    db = journal_runtime
    first, other = db.ingest([article(), article(url="https://example.org/b", title="New cross-border rail service")])
    page = [dict(id=item["id"], revision=1) for item in (first, other)]
    db.ingest([article(url=other["url"], title=other["title"], summary="Revision")])
    before = db.pending("reader")
    assert reader(db.path, action="page-read", page=page) == {"error": "conflict"}
    assert len(reader(db.path, unread=True)["items"]) == 2
    page[1]["revision"] = 2
    assert not reader(db.path, action="page-read", page=page, unread=True)["items"]
    assert db.pending("reader") == before


BULK_TITLES = ["Europa ice observations", "Ancient pine forests", "Computer chip design", "Biology of honeybees",
               "Transit station reopens", "Mountain survey", "Harbor lighthouse restored", "Glacier retreat measured"]


def bulk_library(db, count=7):
    items = []
    for i, title in enumerate(BULK_TITLES[:count]):
        item = article(url=f"https://example.com/bulk-{i}", title=title, summary=f"Archive report {i}")
        item["desk"] = "science" if i < 5 else "tech"
        item["published"] = (NOW - timedelta(minutes=10 * i)).isoformat()
        items.append(item)
    rows = {row["url"]: row["id"] for row in db.ingest(items)}
    assert len(rows) == count
    return [rows[item["url"]] for item in items]


def read_marks(path):
    with sqlite3.connect(path) as conn:
        return conn.execute("SELECT story_id,read_at,read_revision,followed_at,follow_seen_seq "
                            "FROM reader_story_state ORDER BY story_id").fetchall()


def unread_ids(reader, path, **query):
    return {row["id"] for row in reader(path, unread=True, limit=100, **query)["items"]}


@native
def test_mark_all_covers_the_filtered_view_and_undo_restores_exact_marks(journal_runtime, reader):
    db = journal_runtime
    ids = bulk_library(db)
    # Every kind of earlier state: read at an older revision, followed only, already read, none.
    reader(db.path, action="read", id=ids[0], value=True)
    db.ingest([article(url="https://example.com/bulk-0", title=BULK_TITLES[0], summary="Revised")])
    reader(db.path, action="follow", id=ids[1], value=True)
    reader(db.path, action="read", id=ids[2], value=True)
    before = read_marks(db.path)
    assert unread_ids(reader, db.path, desk="science") == {ids[0], ids[1], ids[3], ids[4]}

    # A two-row page still marks every matching story, and nothing outside the filter.
    marked = reader(db.path, action="mark-read", desk="science", limit=2)
    receipt = marked["receipt"]
    assert sorted(entry[0] for entry in receipt["entries"]) == sorted([ids[0], ids[1], ids[3], ids[4]])
    first = next(entry for entry in receipt["entries"] if entry[0] == ids[0])
    assert first[1] == 2 and first[2] is not None and first[3] == 1  # Marks revision 2, remembers revision 1.
    assert unread_ids(reader, db.path, desk="science") == set()
    assert unread_ids(reader, db.path) == {ids[5], ids[6]}

    undone = reader(db.path, action="undo-read", receipt=receipt)
    assert len(undone["receipt"]["entries"]) == 4 and read_marks(db.path) == before
    redone = reader(db.path, action="redo-read", receipt=undone["receipt"])["receipt"]
    assert len(redone["entries"]) == 4 and unread_ids(reader, db.path, desk="science") == set()
    reader(db.path, action="undo-read", receipt=redone)
    assert read_marks(db.path) == before

    # A story changed by the reader after the bulk action keeps the newer state.
    receipt = reader(db.path, action="mark-read", desk="science")["receipt"]
    reader(db.path, action="read", id=ids[0], revision=2, value=False)
    partial = reader(db.path, action="undo-read", receipt=receipt)["receipt"]
    assert sorted(entry[0] for entry in partial["entries"]) == sorted([ids[1], ids[3], ids[4]])
    marks = {row[0]: row for row in read_marks(db.path)}
    assert ids[0] not in marks and marks[ids[1]] == [r for r in before if r[0] == ids[1]][0]


@native
def test_mark_older_stops_at_the_selection_and_skips_later_revisions(journal_runtime, reader):
    db = journal_runtime
    ids = bulk_library(db, count=5)
    order = [row["id"] for row in reader(db.path, desk="science")["items"]]
    second = reader(db.path, desk="science", limit=2)["next"]
    receipt = reader(db.path, action="mark-read", desk="science", **{"from": second})["receipt"]
    assert [entry[0] for entry in receipt["entries"]] == order[1:]
    assert unread_ids(reader, db.path) == {order[0]}
    reader(db.path, action="undo-read", receipt=receipt)
    assert unread_ids(reader, db.path) == set(ids) and read_marks(db.path) == []

    # A revision that arrives after the list was read stays unread.
    boundary = reader(db.path)["latest_event"]
    db.ingest([article(url="https://example.com/bulk-3", title=BULK_TITLES[3], summary="New detail")])
    receipt = reader(db.path, action="mark-read", through=boundary)["receipt"]
    assert ids[3] not in [entry[0] for entry in receipt["entries"]]
    assert unread_ids(reader, db.path) == {ids[3]}


@native
def test_next_unread_finds_the_page_and_wraps(journal_runtime, reader):
    db = journal_runtime
    bulk_library(db, count=8)
    order = [row["id"] for row in reader(db.path)["items"]]
    cursors, cursor = [], None
    for _ in range(3):
        cursor = reader(db.path, limit=3, cursor=cursor)["next"]
        cursors.append(cursor)
    for sid in order[:6]:
        reader(db.path, action="read", id=sid, value=True)
    reader(db.path, action="read", id=order[7], value=True)
    found = reader(db.path, action="next-unread", limit=3, after=cursors[0])["location"]
    # order[6] is the first row of the third page, behind two page cursors.
    assert found == {"id": order[6], "pages": cursors[:2]}
    assert reader(db.path, action="next-unread", limit=3, after=cursors[1], excluding=order[6])["location"] is None
    reader(db.path, action="read", id=order[1], value=False)
    wrapped = reader(db.path, action="next-unread", limit=3, excluding=order[6])["location"]
    assert wrapped == {"id": order[1], "pages": []}
    # Filters apply: order[6] is on the tech desk.
    assert reader(db.path, action="next-unread", desk="science", excluding=order[1])["location"] is None
    # Under the Unread filter, a kept story stays listed after it is read.
    assert unread_ids(reader, db.path, keep=order[0]) == {order[0], order[1], order[6]}


@native
def test_read_follow_and_seen_have_separate_revision_guards(journal_runtime, reader, tmp_path):
    db = journal_runtime
    db.alert_change(dict(action="subscribe", filters={"q": "lunar"}, name="Moon",
                         expected_version=0, enabled=True))
    row = db.ingest([article()])[0]
    sid = row["id"]
    initial = db.save_editorial(sid, dict(expected_revision=1, expected_editorial_version=0,
                                         bookmarked=True, generate=True, notes="Personal note"))
    approved = db.save_editorial(sid, dict(expected_revision=1, expected_editorial_version=1,
                                          platform_status={"x": "approved"}))
    assert initial["editorial"]["bookmarked"]
    events = db.pending("reader")
    assert reader(db.path, ids=[])["items"] == []
    assert reader(db.path, ids=[sid])["items"][0]["saved"]
    assert not reader(db.path, action="read", id=sid, value=True)["items"][0]["unread"]
    first = reader(db.path, action="follow", id=sid, value=True)
    assert first["followed"] == first["saved"] == first["alerts"] == 1
    assert first["updates"] == 0 and not first["items"][0]["changed"]
    assert reader(db.path, unread=True)["items"] == []
    assert db.editorial(sid) == approved
    assert db.pending("reader") == events
    assert db.ingest([article()]) == []
    assert not reader(db.path, updates=True)["items"]
    updated = db.ingest([article(summary="Revised launch time")])[0]
    revision = updated["revision"]
    assert reader(db.path, action="read", id=sid, value=True) == {"error": "conflict"}
    results = reader(db.path, updates=True, unread=True, saved=True)
    assert results["updates"] == 1 and results["items"][0]["updated"]
    assert reader(db.path, action="seen", id=sid, revision=revision, event=row["event_seq"]) == {"error": "conflict"}
    read = reader(db.path, action="read", id=sid, revision=revision, value=True)
    assert read["updates"] == read["alerts"] == 1
    seen = reader(db.path, action="seen", id=sid, revision=revision, event=updated["event_seq"])
    assert seen["updates"] == 0 and seen["alerts"] == 1
    assert not seen["items"][0]["unread"]
    cleared = reader(db.path, action="clear")
    assert cleared["items"][0]["unread"] and cleared["saved"] == cleared["followed"] == 1
    assert len(db.revisions(sid)) == 2
    assert db.editorial(sid)["editorial"]["notes"] == "Personal note"
    assert reader(db.path, action="follow", id=sid, revision=revision, value=False)["followed"] == 0


@native
def test_location_filters_paging_mutes_and_literal_unicode(journal_runtime, reader):
    db = journal_runtime
    titles = ["Europa ice observations", "Ancient pine forests", "Computer chip design",
              "Biology of honeybees", "Transit station reopens", "Mountain survey"]
    items = []
    for i, title in enumerate(titles):
        item = article(url=f"https://example.com/story-{i}", title=title,
                       summary="Café 100%_finished" if i == 0 else "Archive report")
        item["desk"] = ["science", "tech"][i % 2]
        item["source"] = ["A News", "B News", "C News"][i % 3]
        item["published"] = (NOW - timedelta(hours=i // 2)).isoformat()
        items.append(item)
    assert len(db.ingest(items)) == 6
    for sort in ("Latest", "Source", "Desk"):
        all_ids = [r["id"] for r in reader(db.path, sort=sort)["items"]]
        pages, cursor = [], None
        for _ in range(3):
            response = reader(db.path, limit=2, cursor=cursor, sort=sort)
            pages += [r["id"] for r in response["items"]]
            cursor = response["next"]
        assert len(set(pages)) == 6 and pages == all_ids and cursor is None
    assert len(reader(db.path, limit=0)["items"]) == 1
    assert len(reader(db.path, since=NOW.timestamp() - 10)["items"]) == 2
    assert len(reader(db.path, until=NOW.timestamp() - 10)["items"]) == 4
    assert len(reader(db.path, desk="tech", source="B N")["items"]) == 1
    assert len(reader(db.path, q="cafe 100%_")["items"]) == 1
    assert reader(db.path, q="' OR 1=1 --")["items"] == []
    assert reader(db.path, q="x" * 301) == {"error": "invalid"}
    db.library_settings("mute", "A News", True, write=True)
    assert len(reader(db.path)["items"]) == 4
    assert len(reader(db.path, include_muted=True)["items"]) == 6


@native
def test_merge_split_and_stale_actions(journal_runtime, reader):
    db = journal_runtime
    a, b = db.ingest([article(), article(url="https://example.com/b", title="Museum restores early paintings")])
    a_id, b_id = a["id"], b["id"]
    db.save_editorial(a_id, dict(expected_revision=1, expected_editorial_version=0, bookmarked=True))
    reader(db.path, action="follow", id=a_id, value=True)
    reader(db.path, action="read", id=b_id, value=True)
    op = dict(action="merge", operation_id="merge-1", source_id=a_id, target_id=b_id,
              expected_revision=1, expected_editorial_version=1, target_revision=1,
              target_editorial_version=0, reason="Synthetic shared coverage")
    first = db.repair_group(op)
    assert db.repair_group(op) == first
    result = reader(db.path, following=True, saved=True)
    assert len(result["items"]) == 1 and result["items"][0]["id"] == b_id
    assert result["historicalSaved"] == 1 and result["saved"] == 1
    assert result["items"][0]["unread"] and result["items"][0]["reports"] == 2
    assert reader(db.path, action="read", id=a_id, revision=2, value=True) == {"error": "conflict"}
    db.repair_group(dict(action="split", operation_id="split-1", source_id=b_id, expected_revision=2,
                         expected_editorial_version=1, source_urls=[a["url"]], reason="Separate reports"))
    rows = reader(db.path)["items"]
    assert len(rows) == 2
    child = next(r for r in rows if r["id"] != b_id)
    assert child["unread"] and not child["follow"] and not child["saved"]


def test_imported_retired_bookmarks_are_visible_without_rewriting_editorial(reader, tmp_path):
    db = StoryStore(tmp_path / "stories.sqlite")
    a, b = db.ingest([article(), article(url="https://example.com/b", title="Museum restores early paintings")])
    db.save_editorial(a["id"], dict(expected_revision=1, expected_editorial_version=0, bookmarked=True))
    db.repair_group(dict(action="merge", operation_id="merge-1", source_id=a["id"], target_id=b["id"],
                         expected_revision=1, expected_editorial_version=1, target_revision=1,
                         target_editorial_version=0, reason="Historical grouping"))
    before = db.library({"bookmarked": "true", "include_merged": "true"})
    result = reader(db.path, saved=True)
    assert result["historicalSaved"] == 1 and result["saved"] == 0
    assert before == db.library({"bookmarked": "true", "include_merged": "true"})
    assert before["stories"][0]["merged_into"] == b["id"]


def test_reader_upgrades_legacy_alias_and_round_trips_recovery(reader, tmp_path):
    original = tmp_path / "original"
    db = StoryStore(original / "stories.sqlite")
    row = db.ingest([article()])[0]
    with sqlite3.connect(db.path) as conn:
        conn.execute("INSERT INTO identity_aliases VALUES (?,?)", ("old-alias", row["id"]))
    reader(db.path, id="old-alias", action="read", value=True)
    reader(db.path, id="old-alias", action="follow", value=True)
    recovery.backup(original, tmp_path / "archive")
    recovery.restore(tmp_path / "archive", tmp_path / "restored")
    results = reader(tmp_path / "restored/stories.sqlite")
    assert not results["items"][0]["unread"] and results["followed"] == 1
    assert reader(db.path, action="read", id="old-alias", value=False)["items"][0]["unread"]
    with sqlite3.connect(db.path) as conn:
        conn.execute("UPDATE reader_story_state SET follow_seen_seq=999")
    with pytest.raises(ValueError, match="reader state"):
        recovery.backup(original, tmp_path / "bad")


def test_failed_private_export_leaves_no_partial_file(swift_harness, tmp_path):
    # A full disk or size limit must not leave a truncated digest or OPML list
    # behind, and the same name must remain usable once space is available.
    result = swift(swift_harness, "private-export-failure", tmp_path / "digest.txt")
    assert result == {"failed": True, "leftover": False, "retried": True}


@pytest.mark.parametrize("phase", ["before", "after"])
def test_offline_note_survives_writer_death(swift_harness, tmp_path, phase):
    db = tmp_path / "notes.sqlite"
    payload = tmp_path / "input.json"
    payload.write_text(json.dumps([article()]))
    sid = swift(swift_harness, "ingest", db, payload)["articles"][0]["id"]

    def library(op, **options):
        payload.write_text(json.dumps(dict(op=op, id=sid, **options)))
        return swift(swift_harness, "library-op", db, payload)["editorial"]

    first = library("save", change=dict(expected_revision=1, expected_editorial_version=0,
                                        bookmarked=True, notes="original"))
    assert first["version"] == 1
    with subprocess.Popen([swift_harness, "pause-note-write", db, sid, phase],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        try:
            assert select.select([proc.stdout], [], [], 30)[0], "writer missed the barrier"
            assert proc.stdout.read(1) == bytes([1])
        finally:
            proc.kill()
            proc.wait(timeout=10)
    state = library("editorial")
    assert state["bookmarked"] is True
    assert (state["notes"], state["version"]) == (
        ("original", 1) if phase == "before" else ("replacement", 2)
    )
    with sqlite3.connect(db) as connection:
        assert connection.execute("PRAGMA integrity_check").fetchone() == ("ok",)
    retried = library("save", change=dict(expected_revision=1, expected_editorial_version=state["version"],
                                          notes="retry"))
    assert retried["notes"] == "retry" and retried["version"] == state["version"] + 1
