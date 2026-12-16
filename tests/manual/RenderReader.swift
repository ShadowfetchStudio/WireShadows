import AppKit
import SwiftUI

/// Render only this test executable's own views using a synthetic, offline library.
/// Never linked into the application. Does not need screen recording permission.
@main
@MainActor
struct RenderReader {
    enum Failure: Error { case profile, rendering }

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Task { @MainActor in
            do {
                try await render()
                exit(0)
            } catch {
                print("View rendering failed · \(error)")
                exit(1)
            }
        }
        app.run()
    }

    static func render() async throws {
        if AppPaths.bundleId.contains(".test."), AppPaths.profile.lastPathComponent == "fresh-profile",
           !FileManager.default.fileExists(atPath: AppPaths.profile.path) {
            // A brand-new Mac: no older library, the default starter desks.
            let firstLaunch = LaunchSession()
            firstLaunch.check()
            guard firstLaunch.engine == nil, !firstLaunch.legacyFound,
                  let icon = NSImage(contentsOfFile: "Resources/AppIcon.icns") else { throw Failure.profile }
            NSApp.applicationIconImage = icon
            for mode in [AppearanceMode.light, .dark] {
                NSApp.appearance = mode.nsAppearance
                try await draw(LaunchView(session: firstLaunch), "welcome-fresh-" + mode.rawValue, 920, 620)
            }
            guard !FileManager.default.fileExists(atPath: AppPaths.profile.appendingPathComponent("stories.sqlite").path)
            else { throw Failure.profile }
            return
        }
        if AppPaths.bundleId.contains(".test."), AppPaths.profile.lastPathComponent == "new-profile",
           !FileManager.default.fileExists(atPath: AppPaths.profile.path) {
            let firstLaunch = LaunchSession()
            firstLaunch.check()
            guard firstLaunch.engine == nil, firstLaunch.legacyFound,
                  let icon = NSImage(contentsOfFile: "Resources/AppIcon.icns") else { throw Failure.profile }
            NSApp.applicationIconImage = icon
            NSApp.appearance = NSAppearance(named: .aqua)
            try await draw(LaunchView(session: firstLaunch), "welcome", 920, 620)
            let preview: [String: Any] = [
                "kind": "application", "version": 1, "bytes": 2600000, "roots": ["snapshots"],
                "digest": "synthetic", "counts": ["stories": 12, "events": 13, "editorial": 3, "consumers": 1],
                "values": ["enabledDesks": ["world", "tech", "science"], "autoRefresh": true,
                           "refreshMinutes": 20, "readerSize": 17, "appearance": "dark"]
            ]
            let value = try JSONDecoder().decode(MigrationSummary.self, from: JSONSerialization.data(withJSONObject: preview))
            firstLaunch.reviewVerified(AppPaths.legacyProfile, value)
            NSApp.appearance = NSAppearance(named: .darkAqua)
            try await draw(LaunchView(session: firstLaunch), "review", 920, 620)
            guard !FileManager.default.fileExists(atPath: AppPaths.profile.path) else { throw Failure.profile }
            return
        }
        guard AppPaths.bundleId.contains(".test."), AppPaths.profile.lastPathComponent == "synthetic",
              FileManager.default.fileExists(atPath: AppPaths.profile.appendingPathComponent("stories.sqlite").path)
        else { throw Failure.profile }
        let settings = SettingsStore.shared
        settings.beginProfile(recovered: true)
        guard !settings.compactList, !settings.systemTypeface else { throw Failure.profile }
        settings.compactList = true
        settings.systemTypeface = true
        settings.adjustReaderSize(by: 100)
        let reopened = SettingsStore()
        guard reopened.compactList, reopened.systemTypeface, reopened.readerSize == 24 else { throw Failure.profile }
        settings.beginProfile(recovered: true)
        settings.adjustReaderSize(by: nil)
        guard !settings.compactList, !settings.systemTypeface, settings.readerSize == 17 else { throw Failure.profile }
        let session = LaunchSession()
        session.check()
        guard let reader = session.reader else { throw Failure.profile }
        let engine = reader.engine
        for _ in 0..<250 where engine.isRestoring { try await Task.sleep(for: .milliseconds(20)) }
        reader.reload()
        for _ in 0..<250 where reader.loading { try await Task.sleep(for: .milliseconds(20)) }
        guard reader.items.count == 12, !engine.isFetching,
              reader.items.allSatisfy({ $0.article.host == "example.org" })
        else { throw Failure.profile }
        guard let story = reader.selected else { throw Failure.profile }
        // Exercise the same selection path as J/K while layout preferences change.
        for i in 0..<100 {
            settings.compactList = i.isMultiple(of: 2)
            settings.systemTypeface = i.isMultiple(of: 3)
            for _ in 1..<reader.items.count {
                guard reader.selectAdjacent(forward: true) else { throw Failure.profile }
            }
            guard !reader.selectAdjacent(forward: true) else { throw Failure.profile }
            for _ in 1..<reader.items.count {
                guard reader.selectAdjacent(forward: false) else { throw Failure.profile }
            }
            guard reader.selected?.id == story.id, !reader.selectAdjacent(forward: false) else { throw Failure.profile }
            await Task.yield()
        }
        settings.compactList = false
        settings.systemTypeface = false
        for mode in [AppearanceMode.light, .dark] {
            NSApp.appearance = mode.nsAppearance
            settings.appearance = mode
            // Offscreen AppKit drawing cannot composite sidebar vibrancy.
            // Render the two reader panes as they appear with the sidebar hidden.
            for tab in [StoryReaderView.Tab.article, .compare] {
                let panes = HStack(spacing: 0) {
                    ReaderListView(reader: reader, engine: engine).frame(width: 378)
                    Divider()
                    StoryReaderView(reader: reader, item: story, initialTab: tab)
                        .background(Color(nsColor: .textBackgroundColor))
                }
                try await draw(panes, tab.rawValue + "-" + mode.rawValue, 1089, 780)
            }
            try await draw(StoryReaderView(reader: reader, item: story, initialTab: .compare),
                           "narrow-" + mode.rawValue, 370, 620)
            settings.compactList = true
            settings.systemTypeface = true
            settings.readerSize = 24
            try await draw(ReaderListView(reader: reader, engine: engine), "compact-" + mode.rawValue, 305, 680)
            try await draw(StoryReaderView(reader: reader, item: story), "large-" + mode.rawValue, 370, 720)
            settings.compactList = false
            settings.systemTypeface = false
            settings.readerSize = SettingsStore.defaultReaderSize
            try await draw(StoryReaderView(reader: reader, item: story, initialTab: .history),
                           "history-" + mode.rawValue, 540, 720)
            try await draw(StoryInspector(reader: reader, item: story), "inspector-" + mode.rawValue, 300, 760)
            try await draw(SettingsView().environmentObject(engine), "settings-" + mode.rawValue, 704, 590)
        }
        NSApp.appearance = NSAppearance(named: .aqua)
        settings.appearance = .light
        try await draw(LibraryView(store: engine.stories), "library", 1020, 700)
        try await draw(EditorialView(store: engine.stories, storyID: story.id) {}, "editor", 880, 680)
        try await draw(AlertsView(store: engine.stories), "alerts", 860, 620)
        try await draw(SourceManagerView(engine: engine), "sources", 800, 580)
        try await draw(FeedEditorView(store: engine.store, original: nil) { _ in }, "add-feed", 520, 540)
        let list = try FeedList.parse(Data("""
            <opml version="2.0"><body>
              <outline text="Science"><outline text="Meridian Review" xmlUrl="https://example.org/meridian.xml"/></outline>
              <outline text="The Dispatch" xmlUrl="https://example.org/dispatch.xml"/>
              <outline text="The Dispatch" xmlUrl="https://example.org/dispatch.xml"/>
              <outline text="Old feed" xmlUrl="http://example.org/old"/>
            </body></opml>
            """.utf8))
        try await draw(FeedListReview(list: list, remaining: 50) { _ in }, "opml", 680, 482)
        try await draw(BackupView(), "backup", 520, 420)
        try await draw(BackupView { _, _ in }, "legacy", 520, 420)
        try await draw(GuideDetail(topic: .start), "guide", 620, 640)
        try await draw(NotificationPreferences(settings: settings, notices: engine.notices), "notifications", 704, 520)
        try await draw(DigestView(digest: ReadingDigest(section: .today, page: 1, items: reader.items)), "digest", 690, 528)
        // No discovery or connection. Inspect the review sheet without sending.
        settings.agentsEnabled = true
        settings.hermesUseCLI = false
        settings.hermesAPIURL = "http://127.0.0.1:8642"
        engine.hermes.canSend = true
        guard let batch = ReaderHandoff(stories: reader.items, agent: .hermes, engine: engine)
        else { throw Failure.rendering }
        try await draw(HandoffView(reader: reader, review: batch), "handoff", 760, 520)
        settings.agentsEnabled = false
        reader.navigate(.search)
        reader.filters.text = "research"
        try await draw(ReaderListView(reader: reader, engine: engine), "search", 378, 720)
        reader.findPublisher("Meridian Review")
        try await draw(ReaderListView(reader: reader, engine: engine), "publisher", 305, 680)
        reader.filters.text = "nothing-matches"
        try await draw(ReaderListView(reader: reader, engine: engine), "filtered-empty", 305, 680)

        // The fixture has two revisions. Simulate following after the first.
        _ = try engine.stories.withDB { db in
            try engine.stories.run(db, "INSERT INTO reader_story_state(story_id,followed_at,follow_seen_seq) VALUES (?,1,1)", [story.id])
        }
        reader.showUpdates()
        for _ in 0..<250 where reader.loading { try await Task.sleep(for: .milliseconds(20)) }
        guard let update = reader.selected, update.followUpdate else { throw Failure.profile }
        for mode in [AppearanceMode.light, .dark] {
            NSApp.appearance = mode.nsAppearance
            try await draw(StoryReaderView(reader: reader, item: update), "updates-" + mode.rawValue, 380, 730)
        }
        reader.markUpdateSeen(update)
        for _ in 0..<250 where reader.loading || reader.writing { try await Task.sleep(for: .milliseconds(20)) }
        guard reader.items.isEmpty, reader.counts.updates == 0 else { throw Failure.profile }
        try await draw(ReaderListView(reader: reader, engine: engine), "caught-up", 305, 680)

        // Mark All (⌘K): the header button, then the undo banner it offers.
        reader.navigate(.today)
        for _ in 0..<250 where reader.loading { try await Task.sleep(for: .milliseconds(20)) }
        guard reader.canMarkAll, reader.undoOffer == nil else { throw Failure.profile }
        for mode in [AppearanceMode.light, .dark] {
            NSApp.appearance = mode.nsAppearance
            try await draw(ReaderListView(reader: reader, engine: engine), "mark-all-ready-" + mode.rawValue, 378, 680)
        }
        reader.markAllRead()
        for _ in 0..<250 where reader.undoOffer == nil || reader.writing || reader.loading {
            try await Task.sleep(for: .milliseconds(20))
        }
        guard reader.undoOffer != nil, reader.items.allSatisfy({ !$0.unread }) else { throw Failure.profile }
        for mode in [AppearanceMode.light, .dark] {
            NSApp.appearance = mode.nsAppearance
            try await draw(ReaderListView(reader: reader, engine: engine), "mark-all-undo-" + mode.rawValue, 378, 680)
        }
        reader.undoOffered()
        for _ in 0..<250 where reader.writing || reader.loading || reader.items.allSatisfy({ !$0.unread }) {
            try await Task.sleep(for: .milliseconds(20))
        }
        guard reader.undoOffer == nil, reader.items.contains(where: \.unread) else { throw Failure.profile }
        NSApp.appearance = NSAppearance(named: .aqua)
        try await draw(ReaderListView(reader: reader, engine: engine), "mark-all-restored", 378, 680)
    }

    static func draw<V: View>(_ content: V, _ name: String, _ width: CGFloat, _ height: CGFloat) async throws {
        let root = content.frame(width: width, height: height).background(Color(nsColor: .windowBackgroundColor))
        let bounds = NSRect(x: 0, y: 0, width: width, height: height)
        let window = NSWindow(contentRect: bounds, styleMask: [.titled, .closable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "WireShadows"
        window.appearance = NSApp.appearance
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: root)
        window.contentView = host
        host.frame = bounds
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(500))
        host.layoutSubtreeIfNeeded()
        guard let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw Failure.rendering }
        host.cacheDisplay(in: host.bounds, to: image)
        guard let data = image.representation(using: .png, properties: [:]) else { throw Failure.rendering }
        let file = AppPaths.profile.deletingLastPathComponent().appendingPathComponent(name + ".png")
        try data.write(to: file, options: .withoutOverwriting)
        print("\(name) · \(image.pixelsWide) × \(image.pixelsHigh)")
        window.close()
    }
}
