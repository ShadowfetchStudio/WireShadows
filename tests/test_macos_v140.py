"""Regression tests for macOS native v1.4.0 Apple-native UI, speed, and workflow upgrades."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def test_macos_v140_adaptive_apple_theme_and_appearance():
    theme = (ROOT / "Sources/Theme.swift").read_text()
    assert "extension AppearanceMode" in theme
    assert "NSColor(name: nil)" in theme
    assert "static let accent" in theme

    settings_store = (ROOT / "Sources/SettingsStore.swift").read_text()
    assert "enum AppearanceMode" in settings_store
    assert "@Published var appearance: AppearanceMode" in settings_store
    assert 'defaults.set(appearance.rawValue, forKey: "appearance")' in settings_store

    app = (ROOT / "Sources/App.swift").read_text()
    assert ".preferredColorScheme(settings.appearance.colorScheme)" in app
    assert "NSApplication.shared.appearance = settings.appearance.nsAppearance" in app


def test_macos_v140_performance_caches_and_concurrency():
    engine = (ROOT / "Sources/Engine.swift").read_text()
    assert "private(set) var displayIDs: [Desk: Set<String>]" in engine
    assert "private(set) var currentIDs: Set<String>" in engine
    assert "deskCounts = ids.mapValues" in engine
    assert "@Published private(set) var deskCounts: [Desk: Int]" in engine
    assert "async let agentsRefresh: Void = refreshAgents()" in engine
    assert "async let wmTask = WorldMonitorClient.fetch(" in engine
    assert "async let hermesTask = HermesClient.probe(" in engine
    assert "freshness.markBatch(" in engine

    freshness = (ROOT / "Sources/Freshness.swift").read_text()
    assert 'PRAGMA synchronous=NORMAL;' in freshness
    assert "func markBatch(" in freshness
    assert 'exec("BEGIN IMMEDIATE")' in freshness


def test_macos_v140_workflow_and_tabbed_settings():
    content = (ROOT / "Sources/ContentView.swift").read_text()
    assert "engine.deskCounts[desk, default: 0]" in content
    listing = (ROOT / "Sources/ReaderListView.swift").read_text()
    assert "if reader.items.isEmpty" in listing
    assert "if engine.working || reader.loading" in listing
    assert "var working: Bool { isFetching || isRestoring || snapshotBusy }" in (ROOT / "Sources/Engine.swift").read_text()
    # 1.6.0: search lives in the window toolbar and ⌘F presents it.
    assert ".searchable(" in content and "placement: .toolbar" in content
    assert "isPresented: $reader.searchPresented" in content
    reader = (ROOT / "Sources/ReaderModel.swift").read_text()
    assert "try journal.readerPage(query)" in reader
    assert "self.request == token" in reader
    app = (ROOT / "Sources/App.swift").read_text()
    assert '.keyboardShortcut("f", modifiers: .command)' in app

    settings_view = (ROOT / "Sources/SettingsView.swift").read_text()
    assert "TabView {" in settings_view
    assert '.pickerStyle(.segmented)' in settings_view
