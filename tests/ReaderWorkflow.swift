import Combine
import Foundation

/// Runs the same launch, settings, engine and reader model as the app, with a
/// fresh private WIRESHADOWS_HOME seeded by tests/manual/seed_reader.py.
@MainActor
enum ReaderWorkflow {
    enum Failure: Error { case unisolated, timeout, empty }

    static func settle(_ ready: () -> Bool) async throws {
        for _ in 0..<500 {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw Failure.timeout
    }

    static func run(visit: Bool) async throws -> [String: Any] {
        guard let home = ProcessInfo.processInfo.environment["WIRESHADOWS_HOME"], !home.isEmpty,
              AppPaths.bundleId.contains(".test."), AppPaths.profile.lastPathComponent == "reader-workflow",
              FileManager.default.fileExists(atPath: AppPaths.profile.appendingPathComponent("stories.sqlite").path)
        else { throw Failure.unisolated }
        let session = LaunchSession()
        let settings = SettingsStore.shared
        settings.autoRefresh = false
        settings.worldMonitorEnabled = false
        settings.agentsEnabled = false
        settings.bridgeEnabled = false
        session.check()
        guard let engine = session.engine else { throw Failure.empty }
        try await settle { !engine.isRestoring }
        guard let reader = session.reader else { throw Failure.empty }
        reader.reload()
        try await settle { !reader.loading }
        guard let top = reader.items.first, let last = reader.items.last else { throw Failure.empty }
        var out: [String: Any] = [
            "current": reader.items.count, "saved": reader.counts.saved, "alerts": reader.counts.alerts,
            "reports": top.reports().count, "cache": engine.coverageState,
            "carried": engine.carriedIDs.count, "listening": engine.bridge.isListening,
            "auto": settings.autoRefresh, "agents": settings.agentsEnabled, "connector": settings.worldMonitorEnabled,
            "followed": reader.counts.followed, "topRead": !top.unread, "lastRead": !last.unread
        ]
        if !visit { return out }
        let visible = settings.showMenuExtra
        var notifications = 0
        let token = settings.objectWillChange.sink { notifications += 1 }
        for _ in 0..<100 { settings.showMenuExtra = visible }
        out["unchangedNotifications"] = notifications
        settings.showMenuExtra.toggle()
        out["updatedNotifications"] = notifications
        settings.showMenuExtra = visible
        token.cancel()
        reader.filters.changesOnly = true
        try await settle { !reader.loading }
        out["noNew"] = reader.items.isEmpty
        reader.filters.changesOnly = false
        try await settle { !reader.loading }
        _ = try engine.stories.librarySettings(kind: "mute", name: last.article.source, value: true, write: true)
        reader.reload()
        try await settle { !reader.loading }
        out["muted"] = reader.hiddenCount(last.article.desk) == 2 && reader.items.count == 10
        _ = try engine.stories.librarySettings(kind: "mute", name: last.article.source, value: nil, write: true)
        reader.reload()
        try await settle { !reader.loading }
        reader.select(last.id)
        reader.reload()
        try await settle { !reader.loading }
        out["selectionStable"] = reader.selected?.id == last.id
        reader.navigate(.search)
        for term in ["unrelated", "school", "rail", "absent", "weather"] { reader.filters.text = term }
        try await settle { !reader.loading }
        out["search"] = reader.items.map { $0.article.title }
        reader.filters.source = "no matches"
        try await settle { !reader.loading }
        out["empty"] = reader.items.isEmpty && reader.selection == nil
        reader.navigate(.today)
        try await settle { !reader.loading }
        out["restored"] = reader.selected?.id == last.id
        settings.markOnSelection = true
        reader.select(top.id)
        reader.select(last.id)
        try await settle { reader.selected?.unread == false && !reader.loading }
        reader.bookmark(top)
        try await settle { !reader.writing && !reader.loading }
        reader.change(top, .follow(true))
        try await settle { !reader.writing && !reader.loading }
        reader.navigate(.following)
        try await settle { !reader.loading }
        out["following"] = reader.items.map { $0.article.title }
        out["updatedSaved"] = reader.counts.saved
        out["error"] = reader.problem
        return out
    }
}
