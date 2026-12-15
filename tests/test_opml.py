"""No network. Exercise the same OPML import, selection commit and export used by Sources."""
from xml.etree import ElementTree

import pytest

from test_worldmonitor import swift, swift_harness


def run(binary, folder, contents, link=False):
    source = folder / "List with spaces.opml"
    target = folder / "Exported feeds.opml"
    source.write_bytes(contents if isinstance(contents, bytes) else contents.encode())
    if link:
        path = folder / "reference.opml"
        path.symlink_to(source)
        source = path
    result = swift(binary, "feed-list", source, target)
    return result, target


def test_import_pauses_public_feeds_ignores_includes_and_roundtrips(swift_harness, tmp_path):
    data = """<?xml version="1.0" encoding="UTF-8"?>
    <opml version="2.0"><head><title>Sample</title></head><body>
      <outline text="Science">
        <outline type="rss" text="Sky &amp; &quot;Stars&quot; 🌙" xmlUrl="https://NEWS.example.org/rss?lang=en&amp;format=rss"/>
        <outline text="Subfolder"><outline xmlurl="https://other.example.org"/></outline>
      </outline>
      <outline text="Unmapped"><outline title="Untitled" xmlUrl="https://example.org/weekly"/></outline>
      <outline type="include" url="https://example.org/remote.opml"/>
      <outline text="Already saved" xmlUrl="https://www.example.org/feed"/>
      <outline text="Curated" xmlUrl="https://feeds.npr.org/1001/rss.xml"/>
      <outline text="Duplicate" xmlUrl="https://EXAMPLE.ORG:443/weekly"/>
      <outline text="No" xmlUrl="https://example.org/rss?token=withheld"/>
      <outline text="No" xmlUrl="http://example.org/old"/>
      <outline text="No" xmlUrl="https://127.0.0.1/"/>
    </body></opml>"""
    result, out = run(swift_harness, tmp_path, data)
    assert result["duplicates"] == result["invalid"] == result["valid"] == 3
    assert all(result[key] for key in ("paused", "preserved", "atomic", "roundTrip", "refused"))
    assert result["rows"] == [
        ['Sky & "Stars" 🌙', "Science", "https://news.example.org/rss?lang=en&format=rss"],
        ["other.example.org", "Science", "https://other.example.org/"],
        ["Untitled", "World", "https://example.org/weekly"]]
    assert out.stat().st_mode & 0o777 == 0o600
    xml = ElementTree.parse(out)
    assert len(xml.findall(".//outline[@xmlUrl]")) == 4
    for private in ("withheld", "remote.opml", "127.0.0.1", "bridge.token", "newsbot", "notes"):
        assert private not in out.read_text()


@pytest.mark.parametrize("data", [
    b"", b"x" * (1024 * 1024 + 1), b"<opml><body>\xff</body></opml>",
    "<rss/>", "<opml/>", "<opml><body/><body/></opml>", "<opml><body>",
    '<!DOCTYPE opml [<!ENTITY hidden "blocked">]><opml><body/></opml>',
    '<?xml version="1.0" encoding="utf-16"?><opml><body/></opml>',
    "<opml><body>" + "<outline>" * 32 + "</outline>" * 32 + "</body></opml>",
    "<opml><body>" + '<outline xmlUrl="https://example.org/"/>' * 501 + "</body></opml>",
])
def test_unreadable_documents_never_write_anything(swift_harness, tmp_path, data):
    result, out = run(swift_harness, tmp_path, data)
    assert result == {"rejected": True} and not out.exists()


def test_symlink_is_not_followed(swift_harness, tmp_path):
    result, out = run(swift_harness, tmp_path, "<opml><body/></opml>", link=True)
    assert result == {"rejected": True} and not out.exists()


def test_capacity_failure_keeps_original_preferences(swift_harness, tmp_path):
    entries = "".join(f'<outline xmlUrl="https://example.org/{i}"/>' for i in range(50))
    result, out = run(swift_harness, tmp_path, f"<opml><body>{entries}</body></opml>")
    assert result["unchanged"] and result["valid"] == 50 and not out.exists()
