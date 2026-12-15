#!/usr/bin/env python3
"""Create an isolated, offline fixture for screenshot and keyboard testing. Never reuse an existing folder."""
from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests/reference"))
from agent_newsbot.stories import StoryStore
from agent_newsbot.store import article_id

REPORTS = [
    ("science", "Meridian Review", "Observatory releases its first map of the southern sky",
     "A survey team has opened a catalog of 12 million stars to the public. The first release brings together two winters of observations from a mountaintop telescope, with a second survey planned for next spring."),
    ("world", "The Dispatch", "Coastal towns open a cross-border rail link",
     "The first passenger service left the old harbor station this morning. The new route connects six towns along the coast."),
    ("tech", "Circuit Journal", "An open standard for archiving digital photographs",
     "Libraries are testing a new format that preserves annotations and edits alongside the original files."),
    ("business", "Ledger Weekly", "Independent bookstores find new space on the high street",
     "Three local cooperatives have turned vacant storefronts into shared reading rooms and shops."),
    ("ai", "Model Notes", "Research group publishes a benchmark for small language models",
     "The evaluation suite includes low-memory tasks and an open collection of multilingual prompts."),
    ("world", "Northline", "Historic footbridge reopens after a two-year restoration",
     "The reopening connects two walking routes on opposite sides of the river."),
    ("science", "Fieldwork", "Researchers record a rare migration across the high desert",
     "A volunteer network traced the movement of pollinators between desert basins."),
    ("entertainment", "Frame Quarterly", "A restored cinema brings silent films back to the waterfront",
     "The opening program features live piano accompaniment and newly restored prints."),
    ("sports", "Track Report", "City marathon moves its finish line to the riverfront",
     "The race will follow the new greenway through the center of town."),
    ("health", "Community Journal", "Library lends out equipment for community gardens",
     "The new lending program pairs local volunteers with first-time gardeners."),
    ("politics", "Civic Desk", "Council approves a renovation plan for the public archives",
     "The proposal includes a dedicated room for visiting researchers and digitization equipment."),
    ("tech", "Circuit Journal", "Weather sensors get a second life in school workshops",
     "Students are assembling low-cost field stations with refurbished equipment."),
]


def seed(home):
    os.umask(0o077)
    home.mkdir(mode=0o700)
    store = StoryStore(home / "stories.sqlite")
    now = datetime.now(timezone.utc).replace(microsecond=0)
    def report(i, desk, name, title, excerpt, minutes):
        url = f"https://example.org/news/{i}"
        return dict(id=article_id(url, title), desk=desk, category=desk.title(), title=title, url=url,
                    source=name, published=(now - timedelta(minutes=minutes)).isoformat(), summary=excerpt,
                    tweet="", tweet_chars=0, hashtags=["#" + desk.title(), "#Research"], extra={})
    first = report(0, *REPORTS[0], 8)
    first["summary"] = "A survey team has opened its first catalog of stars to the public."
    store.ingest([first])
    store.alert_change(dict(action="subscribe", name="Astronomy", enabled=True,
                            filters={"q": "observatory"}, expected_version=0))
    second = report(90, "breaking", "Sky Bulletin", first["title"],
                    "The research team says the first public map covers the southern sky. An upcoming release will include data from additional telescopes.", 6)
    first["summary"] = REPORTS[0][3]
    stories = store.ingest([first, second])
    for i, row in enumerate(REPORTS[1:], start=1):
        stories += store.ingest([report(i, *row, i * 17)])
    for i in [1, 3, 6]:
        row = stories[i]
        store.save_editorial(row["id"], dict(expected_revision=row["revision"], expected_editorial_version=0,
                                              bookmarked=True, generate=True, notes="Synthetic notes for interface testing."))
    exports = home / "Exports"
    exports.mkdir()
    desks = []
    for key in sorted({row["desk"] for row in stories}):
        checks = [dict(source=r["source"], state="success", checked_at=now.isoformat()) for r in stories if r["desk"] == key]
        desks.append(dict(desk=key, coverage=dict(sources=checks)))
    (exports / "latest.json").write_text(json.dumps(dict(fetched_at=now.isoformat(), articles=stories, desks=desks)))
    print(f"Created {len(stories)} synthetic stories. Use WIRESHADOWS_HOME={home}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Supply one new temporary profile path.")
    seed(Path(sys.argv[1]).absolute())
