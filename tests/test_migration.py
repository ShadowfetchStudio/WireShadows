"""Synthetic cutovers, with no installed app data or production defaults."""
import hashlib
import json
import os
import plistlib
import sqlite3
import sys

import pytest

from test_worldmonitor import ROOT, article, swift_harness, swift
from agent_newsbot.stories import StoryStore

sys.path.insert(0, str(ROOT))
from tools.recovery import migrate, application_recovery, recovery


@pytest.fixture
def legacy(tmp_path):
    home = tmp_path / "AgentNewsBot"
    store = StoryStore(home / "stories.sqlite")
    store.alert_change(dict(action="subscribe", name="Moon", filters={"q": "lunar"},
                            expected_version=0, enabled=True))
    story = store.ingest([article()])[0]
    store.save_editorial(story["id"], dict(expected_revision=1, expected_editorial_version=0,
                         generate=True, notes="Pinned research", bookmarked=True))
    store.save_editorial(story["id"], dict(expected_revision=1, expected_editorial_version=1,
                         platform_status={"x": "approved"}))
    store.library_settings("mute", "Another source", True, write=True)
    store.library_settings("search", "Space", {"q": "orbiter"}, write=True)
    consumer = store.consumer_change(dict(action="create", start="history", consumer="fixture"))
    store.pending("fixture")
    store.consumer_change(dict(action="lease", expected_generation=consumer["generation"],
                               consumer="fixture", worker="paused"))
    (home / "bridge.token").write_text("legacy-fixture-never-import")
    exports = home / "Exports"
    exports.mkdir()
    (exports / "latest.json").write_text(json.dumps(dict(articles=[story])))
    (exports / "bridge.token").write_text("legacy-fixture-never-import")
    extra = tmp_path / "Research notes"
    extra.mkdir()
    (extra / "readme.txt").write_text("Exported fixture")
    config = tmp_path / "prefs.plist"
    config.write_bytes(plistlib.dumps(dict(autoRefresh=False, appearance="dark", hermesToken="omit-me",
                           enabledDesks=["world", "science"], bridgePort=18081, markOnSelection=True,
                           marketSymbols="AAPL,MSFT", weatherCity="Paris", maxPerDesk=500,
                           worldMonitorURL="https://private.invalid", destination="/untrusted",
                           hermesUseCLI=True, bridgeEnabled=True)))
    archive = tmp_path / "backup"
    application_recovery.backup(home, archive, platform="macos", config=config,
                                exports={"snapshots": exports, "research": extra}, writers_stopped=True)
    return home, archive, story["id"]


def operation(binary, dest, archive, action="activate", snapshots="snapshots"):
    return swift(binary, "migration", dest, ROOT / "tools/recovery/migrate.py", sys.executable,
                 archive, action, snapshots)


def test_application_cutover_through_native_coordinator(legacy, swift_harness, tmp_path):
    old, archive, sid = legacy
    target = tmp_path / "WireShadows"
    original = (old / "stories.sqlite").read_bytes()
    detail = operation(swift_harness, target, archive, "review")
    assert detail["kind"] == "application" and detail["counts"]["stories"] == 1
    assert not target.exists()
    report = operation(swift_harness, target, archive)
    assert report == detail
    assert (target / "Exports/latest.json").read_bytes() == (old / "Exports/latest.json").read_bytes()
    assert (target / "Imported Exports/research/readme.txt").read_text() == "Exported fixture"
    assert not (target / "Exports/bridge.token").exists()
    assert not (target / "configuration").exists()
    assert not list(tmp_path.glob(".WireShadows-Import-*/verified/configuration/*"))
    assert (target / "bridge.token").stat().st_mode & 0o777 == 0o600
    assert (target / "WireShadows-Library.id").stat().st_mode & 0o777 == 0o600
    assert (target / "bridge.token").read_bytes() != (old / "bridge.token").read_bytes()
    receipt = target / "WireShadows-Import.json"
    assert receipt.stat().st_mode & 0o777 == 0o600
    assert "omit-me" not in receipt.read_text() and "Paris" not in receipt.read_text()
    assert json.loads(receipt.read_text())["source_counts"]["watch_matches"] == 1
    with sqlite3.connect(old / "stories.sqlite") as a, sqlite3.connect(target / "stories.sqlite") as b:
        for table in ["stories", "members", "identity_aliases", "editorial", "events", "library_preferences",
                      "watch_alerts", "watch_matches", "group_repairs"]:
            assert a.execute(f"SELECT * FROM {table}").fetchall() == b.execute(f"SELECT * FROM {table}").fetchall()
        previous = a.execute("SELECT generation FROM consumer_meta").fetchone()[0]
        assert b.execute("SELECT generation,lease_token FROM consumer_meta").fetchone() == (previous + 1, "")
        assert b.execute("SELECT cursor,offered FROM consumers").fetchone() == (0, 0)
        assert b.execute("SELECT story_id FROM reader_catalog").fetchone() == (sid,)
        assert b.execute("PRAGMA integrity_check").fetchone()[0] == "ok"
    assert (old / "stories.sqlite").read_bytes() == original
    token = (target / "bridge.token").read_bytes()
    assert "already exists" in operation(swift_harness, target, archive)["error"]
    assert (target / "bridge.token").read_bytes() == token
    application_recovery.verify(archive)
    # Rollback just means reopening the original journal with the original app.
    assert StoryStore(old / "stories.sqlite").editorial(sid)["editorial"]["notes"] == "Pinned research"


def test_preferences_require_opt_in_and_exclude_secrets_and_paths(legacy):
    _, archive, _ = legacy
    assert "values" not in migrate.review(archive)
    settings = migrate.review(archive, show_settings=True)["values"]
    assert settings == dict(autoRefresh=False, appearance="dark", enabledDesks=["science", "world"],
                            markOnSelection=True, bridgePort=18081, weatherCity="Paris", marketSymbols="AAPL,MSFT")


def test_backup_sheets_create_verified_archives_without_opening_legacy(legacy, swift_harness, tmp_path):
    old, _, sid = legacy
    target = tmp_path / "WireShadows"
    archive = tmp_path / "first-run-copy"
    config = tmp_path / "prefs.plist"
    original = (old / "stories.sqlite").read_bytes()

    def copy(action, path=archive):
        return swift(swift_harness, "migration", target, ROOT / "tools/recovery/migrate.py", sys.executable,
                     path, action, old, config)

    assert "Quit" in copy("backup-running")["error"]
    assert not archive.exists() and not target.exists()
    assert "error" in copy("backup-application", old / "nested")
    result = copy("backup-application")
    assert result["kind"] == "application" and result["theme"] == "dark"
    assert result["roots"] == ["snapshots"] and result["counts"]["stories"] == 1
    assert not (archive / "exports/snapshots/bridge.token").exists()
    assert "error" in copy("backup-application")
    assert not target.exists()
    application_recovery.verify(archive)
    assert operation(swift_harness, target, archive)["kind"] == "application"
    assert (old / "stories.sqlite").read_bytes() == original

    live = tmp_path / "online"
    with sqlite3.connect(target / "stories.sqlite") as db:
        db.execute("PRAGMA journal_mode=WAL")
        db.execute("INSERT INTO reader_story_state(story_id,read_at,read_revision) VALUES(?,100,1)", (sid,))
        db.commit()
        db.execute("BEGIN IMMEDIATE")
        db.execute("UPDATE reader_story_state SET read_at=200")
        result = operation(swift_harness, target, live, "backup-research")
        assert result["kind"] == "research" and result["counts"]["reader_story_state"] == 1
        db.rollback()
    recovery.verify(live)
    with sqlite3.connect((live / "stories.sqlite").as_uri() + "?immutable=1", uri=True) as db:
        assert db.execute("SELECT read_at FROM reader_story_state").fetchone() == (100,)
    assert not (live / "bridge.token").exists()
    assert "error" in operation(swift_harness, target, target / "nested", "backup-research")
    assert "error" in operation(swift_harness, target, live, "backup-research")
    recovery.verify(live)


def test_mac_settings_roundtrip_large_feed_list_is_paused(legacy, swift_harness, tmp_path):
    home, _, _ = legacy
    disabled = hashlib.sha256(b"direct:rss:breaking:https://feeds.npr.org/1001/rss.xml").hexdigest()
    rows = [dict(desk="science", label="Synthetic", url=f"https://example.org/{i}/" + "a" * 1730)
            for i in range(42)]
    rows.extend([rows[0], dict(desk="science", label="Bad", url="https://127.0.0.1/news"),
                 dict(desk="weather", label="Unsupported", url="https://example.org/weather"),
                 dict(desk="science", label="Secret", url="https://example.org/", token="not-a-field")])
    prefs = dict(showMenuExtra=False, agentsEnabled=True, bridgeEnabled=True, worldMonitorEnabled=True,
                 disabledSourceIDs=[disabled, "0" * 64], customFeeds=json.dumps(rows).encode())
    config = tmp_path / "feed-prefs.plist"
    config.write_bytes(plistlib.dumps(prefs))
    assert config.stat().st_size > 65536
    archive = tmp_path / "feed-backup"
    application_recovery.backup(home, archive, platform="macos", config=config, exports={}, writers_stopped=True)
    assert "feeds" not in migrate.review(archive)
    assert "not-a-field" not in json.dumps(migrate.review(archive, show_settings=True))
    result = operation(swift_harness, tmp_path / "WireShadows", archive, "preferences", snapshots="")
    assert result == dict(feeds=42, paused=True, disabled=["NPR"], menu=False, agents=False)
    assert not (tmp_path / "WireShadows").exists()
    config.write_bytes(b"x" * (512 * 1024 + 1))
    with pytest.raises(recovery.RecoveryError):
        application_recovery.backup(home, tmp_path / "oversize", platform="macos", config=config,
                                    exports={}, writers_stopped=True)


def test_research_only_backup_and_fresh_profile(legacy, swift_harness, tmp_path):
    _, archive, _ = legacy
    target = tmp_path / "WireShadows"
    result = operation(swift_harness, target, archive / "research", snapshots="")
    assert result["kind"] == "research" and not result["roots"] and not (target / "Exports").exists()
    fresh = tmp_path / "fresh"
    assert operation(swift_harness, fresh, archive, "new") == {"fresh": True}
    assert fresh.stat().st_mode & 0o777 == 0o700
    assert operation(swift_harness, fresh, archive, "new").get("error")


def test_new_library_ignores_previous_settings_and_keychain_namespace(tmp_path, swift_harness):
    result = operation(swift_harness, tmp_path / "fresh", tmp_path / "earlier", "profile-isolation")
    assert set(result) == {"same", "welcome", "interrupted", "distinct", "reopen", "keychain"}
    assert all(result.values()), result


@pytest.mark.parametrize("fault", ["symlink", "readable", "malformed", "directory"])
def test_invalid_library_identity_blocks_open(tmp_path, swift_harness, fault):
    dest = tmp_path / "WireShadows"
    dest.mkdir(mode=0o700)
    marker = dest / "WireShadows-Library.id"
    if fault == "symlink":
        marker.symlink_to(tmp_path / "missing")
    elif fault == "directory":
        marker.mkdir()
    else:
        marker.write_text("00000000-0102-0304-0506-0708090A0B0C" if fault == "readable" else "invalid")
        marker.chmod(0o644 if fault == "readable" else 0o600)
    assert "private WireShadows directory" in operation(swift_harness, dest, dest, "new")["error"]


@pytest.mark.parametrize("fault", ["interrupted", "tamper", "existing", "linked", "wrong-root", "race", "legacy"])
def test_failure_preserves_both_profiles(fault, legacy, swift_harness, tmp_path):
    old, archive, _ = legacy
    before = (old / "stories.sqlite").read_bytes()
    target = tmp_path / "WireShadows"
    action, snapshots = "activate", "snapshots"
    if fault == "interrupted":
        (archive / "INCOMPLETE.json").touch()
    elif fault == "tamper":
        (archive / "configuration/settings.plist").write_text("altered")
    elif fault == "existing":
        target.mkdir()
        (target / "sentinel").touch()
    elif fault == "linked":
        target.symlink_to(old)
    elif fault == "wrong-root":
        snapshots = "../configuration"
    elif fault == "race":
        action = "race"
    elif fault == "legacy":
        target = old
    assert "error" in operation(swift_harness, target, archive, action, snapshots)
    if fault == "existing":
        assert (target / "sentinel").exists()
    if fault == "race":
        assert [p.name for p in target.iterdir()] == ["WireShadows-Library.id"]
    if fault not in ("existing", "linked", "race", "legacy"):
        assert not target.exists()
    assert (old / "stories.sqlite").read_bytes() == before
    assert (old / "bridge.token").read_text() == "legacy-fixture-never-import"


def test_rejects_replaced_archive_and_insufficient_space(legacy, tmp_path, monkeypatch):
    old, archive, _ = legacy
    dest = tmp_path / "staging"
    with pytest.raises(recovery.RecoveryError, match="changed"):
        migrate.stage(archive, dest, digest="0" * 64)
    digest = migrate.review(archive)["digest"]
    monkeypatch.setattr(migrate.shutil, "disk_usage", lambda p: type("Disk", (), {"free": 0}))
    with pytest.raises(recovery.RecoveryError, match="space"):
        migrate.stage(archive, dest, digest=digest)
    assert not os.path.lexists(dest)
    assert (old / "stories.sqlite").exists()
