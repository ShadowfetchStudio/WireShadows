import Foundation

/// Manual smoke test. Run in an empty isolated test profile, never as part of
/// the offline suite. Only the first invocation contacts public sources. A
/// second invocation reopens the same journal without contacting any network.
@main
@MainActor
struct SmokeReader {
    enum Failure: Error { case unisolated, unexpected, timeout }

    static func main() async throws {
        guard AppPaths.bundleId.contains(".test."), AppPaths.profile.lastPathComponent == "smoke-reader",
              ProcessInfo.processInfo.environment["WIRE_SMOKE_READER"] == "1"
        else { throw Failure.unisolated }
        let coordinator = MigrationCoordinator()
        let reopening = try coordinator.existingProfile()
        if !reopening { try coordinator.startFresh() }
        let settings = SettingsStore.shared
        settings.beginProfile(recovered: true)
        let sources = FeedRegistry.builtIns.filter {
            ($0.desk == .breaking && ["NPR", "BBC"].contains($0.name))
                || ($0.desk == .tech && $0.name == "Ars Technica")
        }
        guard sources.count == 3, settings.customFeeds.isEmpty,
              !settings.autoRefresh, !settings.worldMonitorEnabled, !settings.agentsEnabled, !settings.bridgeEnabled
        else { throw Failure.unexpected }
        settings.enabledDesks = [.breaking, .tech]
        settings.disabledSourceIDs = Set(settings.sources.map(\.id)).subtracting(sources.map(\.id))
        settings.maxPerDesk = 5
        settings.lookbackHours = 48
        let engine = NewsEngine()
        engine.start()
        for _ in 0..<500 where engine.working { try await Task.sleep(for: .milliseconds(20)) }
        guard !engine.working, !engine.bridge.isListening else { throw Failure.timeout }
        if !reopening { await engine.fetchFresh() }
        let reader = ReaderModel(engine: engine)
        reader.reload()
        for _ in 0..<500 where reader.loading { try await Task.sleep(for: .milliseconds(20)) }
        guard !reader.loading, reader.problem.isEmpty, engine.snapshotError.isEmpty else { throw Failure.unexpected }
        let counts = engine.desks.map { "\($0.desk.rawValue)=\($0.articles.count)" }.joined(separator: ", ")
        print("\(reopening ? "Reopen" : "Refresh") · coverage \(engine.coverageState) · \(counts)")
        print("Visible \(reader.items.count) · carried \(engine.carriedIDs.count) · reports \(reader.items.reduce(0) { $0 + $1.reportCount })")
        guard reader.items.count == engine.currentIDs.count,
              reader.items.allSatisfy({ $0.link != nil && !$0.article.source.isEmpty && !$0.article.title.isEmpty }),
              !reopening || Set(reader.items.map(\.id)) == engine.carriedIDs
        else { throw Failure.unexpected }
        if !reopening, let first = reader.selected {
            reader.bookmark(first)
            for _ in 0..<500 where reader.writing || reader.loading { try await Task.sleep(for: .milliseconds(20)) }
        }
        if !reader.items.isEmpty {
            guard reader.counts.saved == 1 else { throw Failure.unexpected }
            print("Verified saved bookmark")
        }
    }
}
