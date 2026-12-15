"""Deterministic native transport, parser, preview, registry and journal checks."""
import json
import subprocess

import pytest

from test_worldmonitor import ROOT, swift, swift_harness


def test_feed_peer_and_response_callbacks(tmp_path):
    binary = tmp_path / "feed-transfer"
    subprocess.run(["clang", "-std=c11", "-Wall", "-Wextra", "-Werror", "-target",
                    "arm64-apple-macos14.0", ROOT / "tests/FeedTransferTests.c", "-lcurl", "-o", binary], check=True)
    subprocess.run([binary], check=True, timeout=15)


def test_feed_urls(swift_harness, tmp_path):
    permitted = ["https://EXAMPLE.org:443", "https://blog.example.org/feeds/news.xml",
                 "https://example.org/?feed=rss2"]
    rejected = ["http://example.org", "file:///tmp/a.xml", "ftp://example.org/a",
                "https://intranet", "https://a.local/", "https://metadata.internal/feed",
                "https://example.org:444/", "https://example.org/secret?token=secret",
                "https://user:pass@example.org/feed", "https://example.org/feed#secret",
                "https://127.1/", "https://2130706433/", "https://0x7f000001/", "https://[::1]/",
                "https://example.org%2f.test", "https://example.org/%5c", "https://example.org/%zz",
                "https://example.org/a\\b", "https://example.org/\r", "https://example.org/a/%2e%2e/feed",
                "https://example.org/%0D%0A", "https://.example.org", "https://example.org/" + "a" * 2048]
    file = tmp_path / "urls.json"
    file.write_text(json.dumps(permitted + rejected))
    urls = swift(swift_harness, "feed-urls", file)["urls"]
    assert urls[:3] == ["https://example.org/", *permitted[1:]]
    assert not any(urls[3:]), [pair for pair in zip(rejected, urls[3:]) if pair[1]]


def test_redirect_destinations_use_the_feed_transport_address_policy(swift_harness, tmp_path):
    # Test URL routing separately from the actual socket policy above.
    assert swift(swift_harness, "redirect-policy")["urls"] == [
        "https://news.example.org/new", "https://cdn.example.org/feed", "", "", "", ""]
    public = ["93.184.216.34", "2606:2800:220:1:248:1893:25c8:1946"]
    # The adapter rejects transition ranges even when they embed a public IP.
    private = ["::ffff:93.184.216.34", "64:ff9b::5db8:d822", "127.0.0.1", "10.1.2.3", "169.254.169.254", "100.64.0.1", "192.0.0.8", "192.0.2.1",
               "198.18.0.1", "198.51.100.7", "203.0.113.9", "224.0.0.1", "::1", "fe80::1", "fd00::1",
               "::ffff:100.64.0.1", "::ffff:198.18.0.1", "::ffff:169.254.169.254", "64:ff9b::a9fe:a9fe",
               "64:ff9b::7f00:1", "2002:a9fe:a9fe::1", "2001:db8::1", "::a9fe:a9fe", "localhost", "metadata.internal"]
    file = tmp_path / "hosts.json"
    file.write_text(json.dumps(public + private))
    result = swift(swift_harness, "public-hosts", file)["public"]
    assert result[:len(public)] == [True] * len(public), list(zip(public, result))
    assert not any(result[len(public):]), [host for host, ok in zip(private, result[len(public):]) if ok]


def test_custom_sources_survive_relaunch_and_stay_disabled(swift_harness, tmp_path):
    row = swift(swift_harness, "feed-settings", tmp_path)
    assert row["desks"] == 14 and row["connections"] >= 50
    assert all(row.values()), row


def test_documented_inventory_matches_enabled_registry(swift_harness):
    sources = swift(swift_harness, "source-inventory")["sources"]
    assert sum(row[1] == "RSS" for row in sources) == 52
    assert len(sources) == 56
    text = (ROOT / "docs/DATA_RIGHTS.md").read_text()
    lines = [line for line in text.splitlines() if " | RSS | " in line or " | Data | " in line]
    assert lines == [f"| {desk} | {kind} | [{name}]({url}) |" for desk, kind, name, url in sources]


def test_custom_preview_cache_and_attribution(swift_harness, tmp_path):
    excerpt = "A source excerpt that is longer than the publisher’s original."
    xml = '<rss xmlns:content="https://example.org/modules/"><channel><item><title>Fixture</title>'
    xml += f"<description>{excerpt}</description><link>https://www.example.org/story</link>"
    xml += "<content:encoded><![CDATA[" + "private article body " * 500 + "]]></content:encoded>"
    xml += "</item></channel></rss>"
    (tmp_path / "sample.xml").write_text(xml)
    result = swift(swift_harness, "feed-fixture", tmp_path)
    assert result["preview"] == 1 and result["noWrites"] and not result["errors"]
    assert result["summary"] == excerpt and result["snapshotBytes"] < 500
    assert result["same"] and result["source"] == "Curated" and result["curated"] == "Short original."
    assert result["observations"] == 2


def test_custom_atom_uses_bounded_plain_excerpt(swift_harness, tmp_path):
    text = "a" * 600
    xml = '<?xml version="1.0" encoding="utf-8"?><feed><entry><title>Headline</title>'
    xml += '<link rel="alternate" href="https://example.org/123"/><content><![CDATA[<b>' + text * 10
    xml += '</b>]]></content></entry></feed>'
    (tmp_path / "sample.xml").write_text(xml)
    result = swift(swift_harness, "feed-fixture", tmp_path)
    assert result["summary"] == text and result["same"]


@pytest.mark.parametrize("xml", [
    b'<!DOCTYPE rss [<!ENTITY a "example">]><rss><item><title>&a;</title></item></rss>',
    b'<?xml version="1.0" encoding="ISO-8859-1"?><rss><item><title>A</title></item></rss>',
    '<!DOCTYPE rss><rss/>'.encode("utf-16"),
    b'<rss><item><title>X</title><link>https://127.0.0.1/private</link></item></rss>',
    b'<rss><item><title>X</title><link>javascript:bad</link></item></rss>',
    b'<rss>' + b'<a>' * 65 + b'</a>' * 65 + b'</rss>',
    b'<rss>' + b'<item><title>A</title></item>' * 2001 + b'</rss>',
    b'<rss><item><title>Unclosed',
    b'oversize'
], ids=["dtd", "encoding", "utf16", "private-link", "script", "depth", "item-count", "truncated", "bytes"])
def test_invalid_feed_rejected_before_ingestion_and_backed_off(xml, swift_harness, tmp_path):
    if xml == b"oversize":
        xml = b"<rss>" + b" " * (4 * 1024 * 1024) + b"</rss>"
    (tmp_path / "sample.xml").write_bytes(xml)
    result = swift(swift_harness, "feed-fixture", tmp_path)
    assert result["preview"] == 0 and result["noWrites"] and result["errors"]
    assert "paused" in result["immediateRetry"][0]
    assert not (tmp_path / "stories.sqlite").exists()


def test_stream_boundary_and_cancellation(swift_harness):
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
    import gzip
    import threading

    stop = threading.Event()

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            self.send_response(200)
            self.send_header("Content-Encoding", "gzip")
            self.end_headers()
            if self.path == "/slow":
                stop.wait(4)
                return
            self.wfile.write(gzip.compress(b"x" * (4194304 + int(self.path == "/over"))))

    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        url = f"http://127.0.0.1:{server.server_port}"
        try:
            assert swift(swift_harness, "http-get", url, 8) == {"bytes": 4194304}
            assert "error" in swift(swift_harness, "http-get", url + "/over", 8)
            assert swift(swift_harness, "http-cancel", url + "/slow")["cancelled"]
        finally:
            stop.set()
            server.shutdown()
            thread.join()
