"""Regression tests for 1.6.0 reliability fixes: seen-cache transactions, bridge Host checks and NUL-safe binding."""
import json
import socket
import sqlite3
from contextlib import closing
from urllib.parse import urlsplit

import pytest
import requests

from test_worldmonitor import article, native_bridge, swift, swift_harness  # noqa: F401  (fixture)

TOKEN = "integration-test-token"


def test_seen_batch_rolls_back_failed_rows_and_failed_commit(swift_harness, tmp_path):
    # A failing row must not leave half a batch behind, and a failing COMMIT must
    # not leave the long-lived connection inside a transaction that swallows
    # every later write.
    result = swift(swift_harness, "freshness-batch", tmp_path / "seen.sqlite")
    assert result == {
        "step_ok": False, "step_open": False, "partial_stored": False,
        "commit_ok": False, "commit_open": False, "commit_stored": False,
        "later_visible": True, "good_ok": True, "good_visible": True,
        "open_at_end": False, "opened_lazily": True,
    }


def raw_get(base, path, host, token=None):
    port = urlsplit(base).port
    lines = [f"GET {path} HTTP/1.1"]
    if host is not None:
        lines.append(f"Host: {host}")
    if token:
        lines.append(f"Authorization: Bearer {token}")
    with socket.create_connection(("127.0.0.1", port), timeout=5) as sock:
        sock.sendall(("\r\n".join(lines) + "\r\n\r\n").encode())
        data = b""
        while chunk := sock.recv(65536):
            data += chunk
    head, _, body = data.partition(b"\r\n\r\n")
    return int(head.split(b" ")[1]), body


def test_bridge_rejects_foreign_host_headers(swift_harness, tmp_path):
    # A DNS-rebinding page sends its own name in Host. It must not reach any
    # route, including the public /health endpoint.
    with native_bridge(swift_harness, tmp_path / "stories.sqlite") as (base, _):
        port = urlsplit(base).port
        for host in ("attacker.example", f"attacker.example:{port}", f"127.0.0.1:{port + 1 if port < 65535 else 1}",
                     "127.0.0.1.attacker.example", "localhost.:80", f"[::2]:{port}"):
            status, body = raw_get(base, "/health", host)
            assert status == 403, host
            assert json.loads(body)["error_detail"]["code"] == "forbidden"
            assert raw_get(base, "/v1/capabilities", host, TOKEN)[0] == 403, host
        for host in (f"127.0.0.1:{port}", "127.0.0.1", "localhost", f"LOCALHOST:{port}", f"[::1]:{port}", None):
            assert raw_get(base, "/health", host)[0] == 200, host
        assert raw_get(base, "/v1/capabilities", f"127.0.0.1:{port}", TOKEN)[0] == 200
        # Ordinary clients keep working.
        assert requests.get(base + "/health", timeout=5).status_code == 200


def test_bridge_story_id_with_embedded_nul_does_not_match(swift_harness, tmp_path):
    db = tmp_path / "stories.sqlite"
    data = tmp_path / "input.json"
    data.write_text(json.dumps([article()]))
    swift(swift_harness, "ingest", db, data)
    with native_bridge(swift_harness, db) as (base, _):
        headers = {"Authorization": "Bearer " + TOKEN}
        story_id = requests.get(base + "/v1/events?consumer=nul", headers=headers, timeout=5).json()["events"][0]["story"]["id"]
        found = requests.get(base + "/v1/library/editorial", params={"id": story_id}, headers=headers, timeout=5)
        assert found.status_code == 200 and found.json()["story"]["id"] == story_id
        truncated = requests.get(base + "/v1/library/editorial", params={"id": story_id + "\x00x"}, headers=headers, timeout=5)
        assert truncated.status_code == 404


@pytest.mark.parametrize("damage", ["intact", "stories-root", "not-a-database"])
def test_damaged_journal_is_named_and_stops_writes(swift_harness, tmp_path, damage):
    # SQLite corruption used to surface as a generic storage error with advice
    # about storage limits, and writes kept landing on the damaged file.
    db = tmp_path / "stories.sqlite"
    data = tmp_path / "input.json"
    data.write_text(json.dumps([article(url=f"https://example.com/{n}", title=f"Harbor report number {n} on tides")
                                for n in range(40)]))
    swift(swift_harness, "ingest", db, data)
    with closing(sqlite3.connect(db)) as conn:
        conn.execute("PRAGMA wal_checkpoint(TRUNCATE)")
        page = conn.execute("PRAGMA page_size").fetchone()[0]
        root = conn.execute("SELECT rootpage FROM sqlite_master WHERE name='stories'").fetchone()[0]
    with open(db, "r+b") as f:
        if damage == "stories-root":
            f.seek((root - 1) * page)
            f.write(b"\xa5" * page)
        elif damage == "not-a-database":
            f.write(b"\0" * 100)
    result = swift(swift_harness, "damaged-journal", db, tmp_path / "source-health.sqlite")
    assert result["advice"].startswith("The library file is damaged.") and result["other"] == "other"
    if damage == "intact":
        assert (result["page"], result["mark"], result["preflight"], result["operations"]) == ("ok", "ok", "ok", "")
        return
    # Reading finds the damage; later writes and refresh preflight are refused.
    assert (result["page"], result["mark"], result["preflight"]) == ("damaged", "damaged", "damaged")
    assert "damaged" in result["operations"]
    if damage == "stories-root":
        with closing(sqlite3.connect(db)) as conn:
            assert conn.execute("SELECT count(*) FROM reader_story_state").fetchone()[0] == 0


def test_reader_keyboard_restoration_and_inspector_logic(swift_harness):
    result = swift(swift_harness, "reader-ui-logic")
    assert result["keys"] == {
        "j": "next", "k": "previous", "space": "pageDown", "shift_space": "pageUp",
        # Single letters never reach the reader while typing or in a sheet.
        "typing_j": "nil", "sheet_j": "nil", "command_j": "nil",
        # Full Keyboard Access: Space presses the focused button.
        "button_space": "nil",
        "command_equals": "biggerText", "field_editor_typing": True,
    }
    # 300-pt viewport, 30-pt overlap: 270, 540, 700 (end), then no move, then back up.
    assert result["page_moved"] == [True, True, True, False, True]
    assert result["page_offsets"] == [270.0, 540.0, 700.0, 700.0, 430.0]
    assert result["sections_round_trip"] and result["unknown_section"]
    assert result["health_title"] == "Paused after repeated failures" and result["health_failures"] == 3
    assert result["health_missing"]
    starter = sorted(["breaking", "politics", "world", "business", "tech", "ai", "science", "health",
                      "entertainment", "sports", "hackerNews"])
    assert result["starter_desks"] == starter and result["fresh_default_desks"] == starter
    assert result["sizes"] == [18, 19, 20, 21, 22, 23, 24, 24, 24, 24, 17, 16, 15, 14, 13, 13, 13, 13]
    assert result["persisted_size"] == 13
    # Triage letters act only outside text entry, sheets and modifier chords.
    keys = result["triage_keys"]
    assert {k: keys[k] for k in ("n", "m", "s", "o", "caps_m", "button_m")} == {
        "n": "nextUnread", "m": "toggleRead", "s": "toggleSaved", "o": "openOriginal",
        "caps_m": "toggleRead", "button_m": "toggleRead"}
    blocked = [k for k in keys if k.startswith(("typing_", "sheet_", "shift_", "option_", "control_", "command_"))]
    assert len(blocked) == 12 and all(keys[k] == "nil" for k in blocked), keys
    assert keys["search_field_typing"] and keys["search_editor_typing"] and keys["button_not_typing"]
    # Only a brand-new library turns on mark-on-selection.
    assert result["mark_defaults"] == {
        "welcome_off": True, "fresh_on": True, "fresh_persisted": True, "saved_off_kept": True,
        "saved_on_kept": True, "upgrade_without_key_off": True, "recovered_off": True}


def test_cancelled_read_releases_store_and_text_round_trips(swift_harness, tmp_path):
    result = swift(swift_harness, "reader-storage", tmp_path / "stories.sqlite")
    assert result == {"nul": True, "cancelled": True, "reopened": True}


def test_read_only_queries_survive_damaged_write_stop(swift_harness, tmp_path):
    # R2-D1: Once stories-root damage stops writes, read-only queries on intact
    # tables (alerts, repairReceipt) must still succeed instead of hitting the write stop.
    db = tmp_path / "stories.sqlite"
    data = tmp_path / "input.json"
    data.write_text(json.dumps([article(url=f"https://example.com/{n}", title=f"Harbor report number {n} on tides")
                                for n in range(40)]))
    swift(swift_harness, "ingest", db, data)
    with closing(sqlite3.connect(db)) as conn:
        conn.execute("PRAGMA wal_checkpoint(TRUNCATE)")
        page = conn.execute("PRAGMA page_size").fetchone()[0]
        root = conn.execute("SELECT rootpage FROM sqlite_master WHERE name='stories'").fetchone()[0]
    with open(db, "r+b") as f:
        f.seek((root - 1) * page)
        f.write(b"\xa5" * page)
    result = swift(swift_harness, "damaged-journal", db, tmp_path / "source-health.sqlite")
    assert (result["page"], result["mark"], result["preflight"]) == ("damaged", "damaged", "damaged")
    assert result["alerts_read"] == "ok"
    assert result["receipt_read"] == "ok"


def test_stale_next_unread_does_not_clobber_navigation(swift_harness, tmp_path, monkeypatch):
    # R2-D2: Navigating to another section while N (nextUnread) is locating across
    # pages must cancel the stale locate and not clobber the new section/page/toast.
    home = tmp_path / "home"
    home.mkdir()
    db = home / "stories.sqlite"
    data = tmp_path / "input.json"
    data.write_text(json.dumps([
        article(url=f"https://example.com/u/{n}", title=f"Dispatch number {n} from the port authority")
        for n in range(60)
    ]))
    swift(swift_harness, "ingest", db, data)
    monkeypatch.setenv("WIRESHADOWS_HOME", str(home))
    result = swift(swift_harness, "stale-next-unread", db)
    assert result == {"section": "saved", "page": 1, "count": 1, "message": ""}
