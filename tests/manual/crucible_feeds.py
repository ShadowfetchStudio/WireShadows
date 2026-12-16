"""Write a corpus of malformed and hostile feed documents into a new folder.

Usage: python3 tests/manual/crucible_feeds.py /path/to/new/folder

Each file is synthetic. `CrucibleStress feeds <folder>` parses every case through
RSSParser (strict and built-in modes) and RSSClient's collector.
"""
import codecs
import pathlib
import sys

ITEM = ("<item><title>{title}</title><link>{link}</link><description>{summary}</description>"
        "<pubDate>{date}</pubDate></item>")


def rss(items, declaration='<?xml version="1.0" encoding="UTF-8"?>', prolog=""):
    return f'{declaration}{prolog}<rss version="2.0"><channel><title>Fixture</title>{"".join(items)}</channel></rss>'


def item(n=1, title=None, link=None, summary="Plain summary", date="Mon, 14 Dec 2026 10:00:00 +0000"):
    return ITEM.format(title=title or f"Fixture headline number {n} for testing",
                       link=link or f"https://news.example.org/{n}", summary=summary, date=date)


LAUGHS = """<!DOCTYPE lolz [<!ENTITY lol "lol"><!ENTITY lol1 "&lol;&lol;&lol;&lol;&lol;&lol;&lol;&lol;&lol;&lol;">
<!ENTITY lol2 "&lol1;&lol1;&lol1;&lol1;&lol1;&lol1;&lol1;&lol1;&lol1;&lol1;">
<!ENTITY lol3 "&lol2;&lol2;&lol2;&lol2;&lol2;&lol2;&lol2;&lol2;&lol2;&lol2;">
<!ENTITY lol4 "&lol3;&lol3;&lol3;&lol3;&lol3;&lol3;&lol3;&lol3;&lol3;&lol3;">
<!ENTITY lol5 "&lol4;&lol4;&lol4;&lol4;&lol4;&lol4;&lol4;&lol4;&lol4;&lol4;">
<!ENTITY lol6 "&lol5;&lol5;&lol5;&lol5;&lol5;&lol5;&lol5;&lol5;&lol5;&lol5;">
<!ENTITY lol7 "&lol6;&lol6;&lol6;&lol6;&lol6;&lol6;&lol6;&lol6;&lol6;&lol6;">
<!ENTITY lol8 "&lol7;&lol7;&lol7;&lol7;&lol7;&lol7;&lol7;&lol7;&lol7;&lol7;">
<!ENTITY lol9 "&lol8;&lol8;&lol8;&lol8;&lol8;&lol8;&lol8;&lol8;&lol8;&lol8;">]>"""
XXE = '<!DOCTYPE r [<!ENTITY xxe SYSTEM "file:///etc/hosts"><!ENTITY secret "SECRET">]>'
INTERNAL = '<!DOCTYPE r [<!ENTITY secret "SECRET-ENTITY-TEXT">]>'


def utf7_doctype(prolog, title_entity):
    # The declaration stays ASCII; everything after it is UTF-7, where "<" and
    # "!" become "+ADw-" and "+ACE-", so no raw "<!DOCTYPE" bytes appear.
    head = '<?xml version="1.0" encoding="UTF-7"?>'
    body = prolog + rss([item(1, title=f"Entity {title_entity} headline in this fixture")], declaration="")
    encoded = codecs.encode(body, "utf-7")
    # Python leaves "<" and "!" as direct characters; force them into base64.
    encoded = encoded.replace(b"<!", b"+ADwAIQ-").replace(b"<", b"+ADw-")
    return head.encode() + encoded


def cases():
    yield "ok-baseline.xml", rss([item(n) for n in range(5)]).encode()
    yield "billion-laughs-utf8.xml", rss([item(1, title="&lol9;")], prolog=LAUGHS).encode()
    yield "xxe-utf8.xml", rss([item(1, title="&xxe;")], prolog=XXE).encode()
    yield "billion-laughs-utf7.xml", utf7_doctype(LAUGHS, "&lol9;")
    yield "xxe-utf7.xml", utf7_doctype(XXE, "&xxe;")
    yield "internal-entity-utf7.xml", utf7_doctype(INTERNAL, "&secret;")
    yield "internal-entity-utf16.xml", ('﻿' + INTERNAL + rss([item(1, title="&secret; headline here now")], declaration='<?xml version="1.0" encoding="UTF-16"?>')).encode("utf-16-le")
    try:
        ebcdic = ('<?xml version="1.0" encoding="IBM037"?>' + INTERNAL +
                  rss([item(1, title="&secret; headline in fixture")], declaration="")).encode("cp037")
        yield "internal-entity-ebcdic.xml", ebcdic
    except LookupError:
        pass
    yield "doctype-lowercase.xml", rss([item(1)], prolog="<!doctype rss>").encode()
    yield "deep-nesting.xml", ("<rss><channel>" + "<x>" * 200_000 + "</x>" * 200_000 + "</channel></rss>").encode()
    yield "deep-in-item.xml", rss(["<item><title>Deep headline in item here</title><link>https://n.example.org/1</link>"
                                   + "<d>" * 60 + "</d>" * 60 + "</item>"]).encode()
    yield "many-nodes.xml", rss(["<item>" + "<x/>" * 120_000 + "</item>"]).encode()
    yield "too-many-items.xml", rss([item(n) for n in range(2_100)]).encode()
    yield "max-items.xml", rss([item(n) for n in range(2_000)]).encode()
    big = "A" * (4 * 1024 * 1024)
    yield "over-4mib.xml", rss([item(1, summary=big)]).encode()
    yield "huge-title.xml", rss([item(1, title="Headline " + "word " * 300_000)]).encode()
    yield "huge-link.xml", rss([item(1, link="https://news.example.org/" + "a" * 20_000)]).encode()
    yield "huge-cdata.xml", rss(["<item><title><![CDATA[" + "C" * 2_000_000 + "]]></title><link>https://n.example.org/c</link></item>"]).encode()
    yield "script-links.xml", rss([
        item(1, link="javascript:alert(1)"), item(2, link="JaVaScRiPt:alert(2)"),
        item(3, link="java&#x09;script:alert(3)"), item(4, link="data:text/html,&lt;script&gt;alert(4)&lt;/script&gt;"),
        item(5, link="vbscript:msgbox(5)"), item(6, link="file:///etc/passwd"),
        item(7, link="https://user:pass@news.example.org/7"), item(8, link=" https://news.example.org/8 "),
        item(9, link="https://news.example.org/9‮"), item(10, link="http://127.0.0.1:8080/admin"),
        item(11, link="https://news.example.org/11#frag"), item(12, link="//news.example.org/12"),
        item(13, link="https://xn--80ak6aa92e.com/13"), item(14, link="https://news.example.org:8443/14"),
    ]).encode()
    yield "script-content.xml", rss([item(1, title="&lt;script&gt;alert(1)&lt;/script&gt;Headline with script tag",
                                          summary="&lt;img src=x onerror=alert(1)&gt;&lt;script&gt;steal()&lt;/script&gt;Text"
                                                  "&lt;a href='javascript:alert(1)'&gt;click&lt;/a&gt;")]).encode()
    yield "control-chars.xml", rss([item(1, title="Bidi ‮ reversed ‏ headline &#x7; bell char",
                                         summary="Nul &#x1; and escape \u001b[31m red")]).encode()
    yield "nul-byte.xml", rss([item(1, title="Nul\x00byte headline in a fixture")]).encode()
    yield "invalid-utf8.xml", rss([item(1)]).encode().replace(b"Plain summary", b"Plain \xff\xfe\xc3 summary")
    yield "latin1-declared.xml", rss([item(1, title="Café headline in Latin one encoding")],
                                     declaration='<?xml version="1.0" encoding="ISO-8859-1"?>').encode("latin-1")
    yield "latin1-undeclared.xml", rss([item(1, title="Café headline undeclared Latin one")]).encode("latin-1")
    yield "unknown-encoding.xml", rss([item(1)], declaration='<?xml version="1.0" encoding="X-NOPE-9"?>').encode()
    yield "bad-dates.xml", rss([
        item(1, date="yesterday"), item(2, date="2026-13-45T99:99:99Z"), item(3, date="Fri, 31 Dec 9999 23:59:59 +0000"),
        item(4, date="0001-01-01T00:00:00Z"), item(5, date="Mon, 32 Foo 2026 25:61:61 +9999"),
        item(6, date="1797430000"), item(7, date="x" * 5000), item(8, date=""),
        item(9, date="2099-01-01T00:00:00Z"), item(10, date="1970-01-01T00:00:00Z"),
    ]).encode()
    yield "atom-hostile.xml", ('<?xml version="1.0" encoding="utf-8"?><feed xmlns="http://www.w3.org/2005/Atom">'
                               '<entry><title>Atom javascript link headline here</title><link rel="alternate" href="javascript:alert(1)"/></entry>'
                               '<entry><title>Atom relative link headline here</title><link href="/relative/path"/></entry>'
                               '<entry><title>Atom good link headline here</title><link href="https://news.example.org/a"/>'
                               '<updated>2026-12-14T10:00:00Z</updated></entry></feed>').encode()
    yield "duplicate-items.xml", rss([item(1, link="https://news.example.org/1?utm_source=a"),
                                      item(1, link="https://news.example.org/1?utm_source=b"),
                                      item(1, link="https://NEWS.example.org/1"),
                                      item(1, link="https://news.example.org/1")]).encode()
    yield "truncated.xml", rss([item(n) for n in range(3)]).encode()[:-40]
    yield "not-xml.json", b'{"items": [{"title": "json"}]}'
    yield "html-page.html", b"<html><head><title>Not a feed</title></head><body><p>hi</p></body></html>"
    yield "empty.xml", b""
    yield "only-bom.xml", b"\xef\xbb\xbf"
    yield "pi-and-comments.xml", rss([item(1)], prolog="<?evil instruction?><!-- " + "-" * 100 + " -->").encode()


def main():
    folder = pathlib.Path(sys.argv[1])
    folder.mkdir(parents=True)
    for name, data in cases():
        (folder / name).write_bytes(data)
    print(f"wrote {len(list(folder.iterdir()))} cases to {folder}")


if __name__ == "__main__":
    main()
