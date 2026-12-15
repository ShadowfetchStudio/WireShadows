"""Regression tests for 1.6.0 reliability fixes: seen-cache transactions, bridge Host checks and NUL-safe binding."""
import json
import socket
from urllib.parse import urlsplit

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
