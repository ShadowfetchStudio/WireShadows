import Foundation

/// A fake destination with a real Swift journal and the same change hooks as
/// the reader. Never ask the operating system for access in a test.
@MainActor
enum NotificationWorkflow {
    final class Destination: NoticeDelivery {
        var allowed = false
        var requests = 0
        var checks = 0
        var clears = 0
        var delivered: [NoticeBatch] = []
        var failed = false
        var paused = false
        var posting = false
        var localHour = 12

        func request() async throws -> Bool { requests += 1; return allowed }
        func authorized() async -> Bool { checks += 1; return allowed }
        func post(_ batch: NoticeBatch) async throws {
            posting = true
            defer { posting = false }
            if failed { throw CocoaError(.fileWriteUnknown) }
            try await ReaderWorkflow.settle { !paused }
            delivered.append(batch)
        }
        func clear() { clears += 1 }
    }

    static func run() async throws -> [String: Bool] {
        guard AppPaths.bundleId.contains(".test."), AppPaths.profile.lastPathComponent == "notice-workflow",
              !FileManager.default.fileExists(atPath: AppPaths.profile.path) else { throw ReaderWorkflow.Failure.unisolated }
        let id = try MigrationCoordinator().startFresh()
        let settings = SettingsStore.shared
        settings.beginProfile(recovered: true, libraryID: id)
        let engine = NewsEngine()
        let db = engine.stories
        let client = Destination()
        let notices = ReaderNotices(settings: settings, journal: db, destination: client, hour: { client.localHour })
        engine.notices = notices
        var values: [String: Bool] = [:]
        func flush(_ relay: ReaderNotices) async throws {
            relay.changed()
            try await ReaderWorkflow.settle { !relay.processing }
        }
        var report = Article(id: "fixture", desk: .science, title: "Observatory survey launch",
                             url: "https://example.org/a", source: "Fixture", published: Date(),
                             summary: "Original", tweet: "", tweetChars: 0, hashtags: [], extra: [:])
        let subscription = try db.alertChange(["action": "subscribe", "name": "Private filter",
            "enabled": true, "filters": ["q": "observatory"], "expected_version": 0])
        _ = try db.ingest([report])
        guard let item = try db.readerPage(ReaderQuery()).items.first else { throw ReaderWorkflow.Failure.empty }
        try db.changeReader(item.id, revision: item.revision, .follow(true))
        try await flush(notices)
        values["off"] = !settings.notices.enabled && client.requests == 0 && client.checks == 0
        await notices.enable()
        values["denied"] = !settings.notices.enabled && !notices.status.isEmpty && client.requests == 1
        client.allowed = true
        await notices.enable()
        try await flush(notices)
        values["futureOnly"] = settings.notices.through == 1 && client.delivered.isEmpty && client.requests == 2
        var policy = settings.notices
        values["overnight"] = policy.isQuiet(hour: 22) && policy.isQuiet(hour: 0) && !policy.isQuiet(hour: 7)
        policy.start = 8; policy.end = 19
        values["daytime"] = !policy.isQuiet(hour: 7) && policy.isQuiet(hour: 8) && !policy.isQuiet(hour: 19)
        policy.start = 19
        values["invalid"] = !NoticePolicy.load(try JSONEncoder().encode(policy)).enabled
        client.localHour = 23
        report.summary = "Second"
        _ = try db.ingest([report])
        engine.libraryChanged()
        report.summary = "Third"
        _ = try db.ingest([report])
        try await flush(notices)
        values["quiet"] = client.delivered.isEmpty && settings.notices.through == 1
        client.localHour = 7
        for _ in 0..<25 { engine.libraryChanged() }
        try await ReaderWorkflow.settle { !notices.processing }
        let batch = NoticeBatch(through: 3, matches: 1, updates: 1)
        values["one"] = client.delivered == [batch] && settings.notices.through == 3
        values["private"] = client.delivered.first?.body == "1 saved search match · 1 followed story updated"
        let model = ReaderModel(engine: engine)
        model.navigate(.following)
        var opens = 0
        let router = NoticeRouter()
        router.receive(MacNoticeDelivery.identifier, open: true)
        router.connect { opens += 1; model.openInbox() }
        try await ReaderWorkflow.settle { !model.loading }
        values["inbox"] = model.panel?.id == "alerts" && model.counts.alerts == 1 && model.counts.updates == 1
        model.panel = .editor(item.id)
        router.receive("other", open: true)
        router.receive(MacNoticeDelivery.identifier, open: false)
        router.receive(MacNoticeDelivery.identifier, open: true)
        values["routing"] = opens == 2 && model.panel?.id == "editor-" + item.id
        model.panel = nil
        model.showDigest()
        guard case .digest(let digest) = model.panel else { throw ReaderWorkflow.Failure.empty }
        values["followedDigest"] = digest.selected(.updates).count == 1 &&
            digest.text(scope: .updates, limit: 1, excerpts: true).contains("Third")
        model.panel = nil
        let current = try db.readerCounts()
        values["independent"] = current.alerts == 1 && current.updates == 1 && model.selected?.unread == true
        _ = try db.ingest([report])
        try await flush(notices)
        let loaded = SettingsStore.open(for: MigrationCoordinator(), domain: AppPaths.bundleId)
        let reopened = ReaderNotices(settings: loaded, journal: db, destination: client, hour: { client.localHour })
        try await flush(reopened)
        values["persisted"] = loaded.notices.through == 3 && client.delivered == [batch]
        report.summary = "Fourth"
        _ = try db.ingest([report])
        try db.changeReader(item.id, revision: 4, .seen(4))
        _ = try db.alertChange(["action": "subscribe", "name": "Private filter",
            "enabled": false, "filters": ["q": "observatory"], "expected_version": subscription["version"]!])
        try await flush(reopened)
        values["skipped"] = loaded.notices.through == 4 && client.delivered == [batch]
        report.summary = "Fifth"
        _ = try db.ingest([report])
        client.failed = true
        try await flush(reopened)
        values["failed"] = loaded.notices.through == 4 && client.delivered == [batch]
        client.failed = false
        try await flush(reopened)
        values["retried"] = loaded.notices.through == 5 && client.delivered.last == NoticeBatch(through: 5, matches: 0, updates: 1)
        client.allowed = false
        report.summary = "Sixth"
        _ = try db.ingest([report])
        try await flush(reopened)
        values["revoked"] = !loaded.notices.enabled && client.delivered.count == 2 && client.clears == 1
        client.allowed = true
        await reopened.enable()
        try await flush(reopened)
        report.summary = "Seventh"
        _ = try db.ingest([report])
        client.paused = true
        reopened.changed()
        try await ReaderWorkflow.settle { client.posting }
        reopened.disable()
        client.paused = false
        try await ReaderWorkflow.settle { !reopened.processing }
        values["cancelled"] = client.clears == 3 && !loaded.notices.enabled
        return values
    }
}
