#!/usr/bin/env python3
"""Check or stage a trusted local Mac backup. Never opens or replaces a live profile."""
from __future__ import annotations

import argparse
from contextlib import closing
import hashlib
from itertools import zip_longest
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import sqlite3
import sys
import time

if __package__:
    from . import application_recovery as application, recovery
else:
    # The app invokes this with -I -B -S and a fixed signed resource path.
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import application_recovery as application
    import recovery

DESKS = frozenset("breaking politics world business markets tech ai science health entertainment "
                  "sports hackerNews polymarket weather".split())
BOUNDS = dict(max_bytes=8 * 1024 ** 3, timeout=240)
STABLE_TABLES = (
    "stories", "events", "members", "identity_aliases", "editorial", "library_preferences",
    "group_repairs", "journal_retention", "watch_clock", "watch_alerts", "watch_matches",
    "reader_story_state", "reader_catalog",
)


def preferences(data):
    """Only these primitive values can be proposed for the new defaults domain."""
    raw = plistlib.loads(data)
    if not isinstance(raw, dict):
        raise recovery.RecoveryError("Invalid preference list")
    result = {}
    for name, low, high in [("bridgePort", 1025, 64999), ("refreshMinutes", 5, 120),
                            ("maxPerDesk", 5, 50), ("lookbackHours", 2, 48)]:
        value = raw.get(name)
        types = (int, float) if name == "lookbackHours" else (int,)
        if type(value) in types and low <= value <= high:
            result[name] = value
    for name in ["autoRefresh", "markOnSelection", "showMenuExtra"]:
        if type(raw.get(name)) is bool:
            result[name] = raw[name]
    if raw.get("appearance") in ("system", "light", "dark"):
        result["appearance"] = raw["appearance"]
    if raw.get("readerSort") in ("Latest", "Source", "Desk"):
        result["readerSort"] = raw["readerSort"]
    if type(raw.get("readerSize")) is int and 13 <= raw["readerSize"] <= 24:
        result["readerSize"] = raw["readerSize"]
    disabled = raw.get("disabledSourceIDs")
    if (isinstance(disabled, list) and len(disabled) <= 512
            and all(isinstance(i, str) and re.fullmatch(r"[0-9a-f]{64}", i) for i in disabled)):
        result["disabledSourceIDs"] = sorted(set(disabled))
    desks = raw.get("enabledDesks")
    if (isinstance(desks, list) and 0 < len(desks) <= len(DESKS)
            and all(isinstance(i, str) and i in DESKS for i in desks)):
        result["enabledDesks"] = sorted(set(desks))
    for name, pattern in [("weatherCity", r"[\w .,'’\-]{1,128}"), ("marketSymbols", r"[A-Za-z0-9 .,=^\-]{1,512}")]:
        value = raw.get(name)
        if isinstance(value, str) and re.fullmatch(pattern, value) and value.strip():
            result[name] = value.strip()
    return result


def feed_candidates(data):
    """Forward only feed fields for separate review. Swift revalidates every address."""
    value = plistlib.loads(data).get("customFeeds")
    if not isinstance(value, bytes) or len(value) > 256 * 1024:
        return []
    try:
        feeds = json.loads(value)
    except (ValueError, RecursionError):
        return []
    if not isinstance(feeds, list) or len(feeds) > 50:
        return []
    return [row for row in feeds if isinstance(row, dict)
            and set(row) == {"desk", "label", "url"} and all(isinstance(v, str) for v in row.values())
            and row["desk"] in DESKS and len(row["label"]) <= 60 and len(row["url"]) <= 2048
            and row["url"].lower().startswith("https://")]


def review(folder, *, show_settings=False):
    folder = application.root(folder)
    path = folder / "manifest.json"
    recovery.regular(path, application.MANIFEST_LIMIT)
    raw = path.read_bytes()
    descriptor = json.loads(raw)
    if not isinstance(descriptor, dict):
        raise recovery.RecoveryError("Unknown backup format")
    settings = {}
    roots = []
    if descriptor.get("format") == application.FORMAT:
        manifest = application.verify(folder, **BOUNDS)
        if manifest["platform"] != "macos":
            raise recovery.RecoveryError("Choose a Mac application or research archive")
        data = (folder / "configuration/settings.plist").read_bytes()
        if hashlib.sha256(data).hexdigest() != manifest["files"]["configuration/settings.plist"]["sha256"]:
            raise recovery.RecoveryError("Preferences changed")
        settings = preferences(data)
        roots = sorted(p.split("/")[1] for p in manifest["directories"]
                       if p.startswith("exports/") and p.count("/") == 1)
        if len(roots) > 32 or any(not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_-]{0,63}", r) for r in roots):
            raise recovery.RecoveryError("Invalid export selection")
        journal = manifest["research"]
        extra = sum(f["bytes"] for f in manifest["files"].values())
        kind = "application"
    else:
        manifest = journal = recovery.verify(folder, **BOUNDS)
        extra = 0
        kind = "research"
    if descriptor != manifest or path.read_bytes() != raw:
        raise recovery.RecoveryError("Archive changed during verification")
    size = extra + sum(f["bytes"] for f in journal["files"].values())
    counts = journal["files"]["stories.sqlite"]["counts"]
    result = dict(kind=kind, version=1, bytes=size, counts=counts, roots=roots,
                  digest=hashlib.sha256(raw).hexdigest(), settings=sorted(settings))
    if show_settings:
        result["values"] = settings
        if kind == "application":
            result["feeds"] = feed_candidates(data)
    return result


def compare_research(source, restored, counts):
    deadline = time.monotonic() + BOUNDS["timeout"]
    with closing(recovery.connection(source, immutable=True)) as old, \
            closing(recovery.connection(restored, immutable=True)) as new:
        for db in (old, new):
            db.set_progress_handler(lambda: int(time.monotonic() >= deadline), 1000)
        for table in STABLE_TABLES:
            if table not in counts:
                continue
            # The original archive bytes were copied exactly. Only the documented
            # lease/generation changes are permitted afterwards.
            sql = f'SELECT * FROM "{table}" ORDER BY rowid'
            for lhs, rhs in zip_longest(old.execute(sql), new.execute(sql)):
                if lhs != rhs:
                    raise recovery.RecoveryError("Restored research differs from the selected archive")
        before = old.execute("""SELECT c.name,c.cursor,coalesce(m.generation,0)+1 FROM consumers c
                                 LEFT JOIN consumer_meta m ON c.name=m.name ORDER BY c.name""")
        after = new.execute("""SELECT c.name,c.cursor,m.generation FROM consumers c
                                 JOIN consumer_meta m ON c.name=m.name
                                 WHERE c.offered=c.cursor AND m.lease_token='' AND m.lease_worker=''
                                   AND m.lease_until=0 AND typeof(m.generation)='integer' ORDER BY c.name""")
        if any(a != b for a, b in zip_longest(before, after)):
            raise recovery.RecoveryError("Consumer checkpoints did not reconcile")


def stage(folder, target, *, digest, snapshots=""):
    folder = application.root(folder)
    target = Path(target).absolute()
    info = review(folder)
    if info["digest"] != digest or snapshots and snapshots not in info["roots"]:
        raise recovery.RecoveryError("Selection changed since review")
    if shutil.disk_usage(target.parent).free < info["bytes"] + recovery.RESERVE:
        raise recovery.RecoveryError("Not enough free space")
    target = application.destination(target, [folder])
    work = target / "verified"
    if info["kind"] == "application":
        # Never stage the raw defaults file, including keys we didn't import.
        application.restore(folder, work, include_configuration=False, **BOUNDS)
        home = work / "home"
        source = folder / "research"
        if snapshots:
            (work / "exports" / snapshots).rename(home / "Exports")
        if len(info["roots"]) > int(bool(snapshots)):
            (work / "exports").rename(home / "Imported Exports")
    else:
        home = work
        source = folder
        recovery.restore(folder, home, **BOUNDS)
    compare_research(source / "stories.sqlite", home / "stories.sqlite", info["counts"])
    if review(folder) != info:
        raise recovery.RecoveryError("Archive changed during restore")
    if any(os.path.lexists(home / name) for name in ("bridge.token", "INCOMPLETE.json", "RECOVERY_INCOMPLETE.json")):
        raise recovery.RecoveryError("Staging could not be verified")
    home.rename(target / "profile")
    application.finish(target, [target / "INCOMPLETE.json"])
    return info


def create(home, folder, *, configuration=None, writers_stopped=False):
    """Create and immediately verify a new archive for the native backup sheet."""
    home = application.root(home)
    folder = Path(folder).absolute()
    parent = application.root(folder.parent)
    if parent == home or home in parent.parents:
        raise recovery.RecoveryError("Choose a folder outside the library")
    if configuration is None:
        # Live research copies have a separate SQLite snapshot per database.
        # Never claim a consistent configuration or exports while running.
        recovery.backup(home, folder, **BOUNDS)
    else:
        exports = home / "Exports"
        application.backup(home, folder, platform="macos", config=configuration,
                           exports={"snapshots": exports} if os.path.lexists(exports) else {},
                           writers_stopped=writers_stopped, **BOUNDS)
    return review(folder, show_settings=configuration is not None)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("review", "stage", "backup-research", "backup-application"))
    parser.add_argument("--backup", required=True, type=Path)
    parser.add_argument("--home", type=Path)
    parser.add_argument("--config", type=Path)
    parser.add_argument("--writers-stopped", action="store_true")
    parser.add_argument("--destination", type=Path)
    parser.add_argument("--digest")
    parser.add_argument("--snapshots", default="")
    parser.add_argument("--show-settings", action="store_true",
                        help="Include ordinary whitelisted values for local review. Keep this output private.")
    args = parser.parse_args()
    os.umask(0o077)
    try:
        if args.action == "review":
            result = review(args.backup, show_settings=args.show_settings)
        elif args.action == "stage":
            if not args.destination or not args.digest:
                parser.error("stage requires --digest and --destination")
            result = stage(args.backup, args.destination, digest=args.digest, snapshots=args.snapshots)
        else:
            application_backup = args.action == "backup-application"
            if not args.home or application_backup != bool(args.config) or application_backup != args.writers_stopped:
                parser.error("backup requires --home, application backup also requires --config and --writers-stopped")
            result = create(args.home, args.backup, configuration=args.config, writers_stopped=args.writers_stopped)
            if not args.show_settings:
                result.pop("values", None)
                result.pop("feeds", None)
        print(json.dumps(result, separators=(",", ":")))
        return 0
    except (OSError, ValueError, TypeError, KeyError, sqlite3.Error, OverflowError, RecursionError):
        print("Import validation failed. Check the original Mac backup, inventory, "
              "available disk space and file permissions. No profile was activated.", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
