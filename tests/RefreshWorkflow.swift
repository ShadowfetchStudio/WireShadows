import Foundation

/// Run a real fetch pipeline with deterministic direct results. No network,
/// accounts or user files. Simulate a blocked snapshot destination in scratch.
@MainActor
enum RefreshWorkflow {
    actor Requests {
        var count = 0
        var sources: [String] = []
        func record(_ active: [RegisteredSource]) {
            count += 1
            sources = active.map(\.id)
        }
    }

    static func run() async throws -> [String: Any] {
        guard AppPaths.bundleId.contains(".test."), AppPaths.profile.lastPathComponent == "refresh-workflow",
              !FileManager.default.fileExists(atPath: AppPaths.profile.path)
        else { throw ReaderWorkflow.Failure.unisolated }
        try MigrationCoordinator().startFresh()
        let settings = SettingsStore.shared
        settings.beginProfile(recovered: true)
        let chosen = FeedRegistry.builtIns.first(where: { $0.desk == .science })!
        settings.enabledDesks = [.science]
        settings.disabledSourceIDs = Set(settings.sources.map(\.id)).subtracting([chosen.id])
        settings.lookbackHours = 12
        let engine = NewsEngine()
        engine.start()
        try await ReaderWorkflow.settle { !engine.working }
        let calls = Requests()
        let first: NewsEngine.DeskLoader = { desk, active, _ in
            await calls.record(active)
            try? await Task.sleep(for: .milliseconds(100))
            let row = Article(id: "fixture", desk: desk, title: "Observatory survey launch", url: "https://example.org/a",
                              source: "Fixture", published: Date(), summary: "Initial report", tweet: "", tweetChars: 0,
                              hashtags: [], extra: [:])
            return DeskResult(desk: desk, articles: [row], skippedOld: 0, skippedDup: 0, sourceErrors: [],
                              cacheUpdates: [FeedCacheUpdate(url: "fixture", body: Data("sample".utf8))],
                              sourceChecks: [SourceCheck(source: "Fixture")])
        }
        let second: NewsEngine.DeskLoader = { desk, active, _ in
            await calls.record(active)
            let row = Article(id: "fixture", desk: desk, title: "Observatory survey launch", url: "https://example.org/a",
                              source: "Fixture", published: Date(), summary: "Changed report", tweet: "", tweetChars: 0,
                              hashtags: [], extra: [:])
            return DeskResult(desk: desk, articles: [row], skippedOld: 0, skippedDup: 0, sourceErrors: ["Other failed"],
                              sourceChecks: [SourceCheck(source: "Fixture"), SourceCheck(source: "Other", state: "unavailable")])
        }
        let failure: NewsEngine.DeskLoader = { desk, active, _ in
            await calls.record(active)
            return DeskResult(desk: desk, articles: [], skippedOld: 0, skippedDup: 0, sourceErrors: ["Offline"],
                              sourceChecks: [SourceCheck(source: "Fixture", state: "unavailable")])
        }
        let work = Task { await engine.fetchFresh(using: first) }
        try await ReaderWorkflow.settle { engine.isFetching }
        await engine.fetchFresh(using: first)
        await work.value
        var values: [String: Any] = [:]
        let requestCount = await calls.count
        values["single"] = requestCount == 1
        values["sources"] = await calls.sources == [chosen.id]
        values["success"] = engine.coverageState == "success" && engine.articles.first?.summary == "Initial report"
        values["trim"] = engine.desks.first?.cacheUpdates.isEmpty == true && engine.store.feedDocument("fixture") != nil
        let folder = AppPaths.exports
        let latest = folder.appendingPathComponent("latest.json")
        let original = try Data(contentsOf: latest)
        let usable = engine.lastUsable
        await engine.fetchFresh(using: failure)
        let preserved = try Data(contentsOf: latest)
        values["offline"] = preserved == original && engine.lastUsable == usable && engine.coverageState == "unavailable"
            && engine.articles.first?.summary == "Initial report"
        let previous = folder.appendingPathComponent("preserved.json")
        try FileManager.default.moveItem(at: latest, to: previous)
        try FileManager.default.createDirectory(at: latest, withIntermediateDirectories: false)
        await engine.fetchFresh(using: second)
        values["partial"] = engine.coverageState == "partial" && engine.articles.first?.summary == "Changed report"
        values["warning"] = !engine.snapshotError.isEmpty
        settings.lookbackHours = 30
        await engine.fetchFresh(using: failure)
        try FileManager.default.moveItem(at: latest, to: folder.appendingPathComponent("obstruction"))
        await engine.retrySnapshotSave()
        let recovered = try JSONSerialization.jsonObject(with: Data(contentsOf: latest)) as! [String: Any]
        let coverage = recovered["coverage"] as? [String: Any]
        let articles = recovered["articles"] as? [[String: Any]]
        let categories = recovered["categories"] as? [String: [[String: Any]]]
        values["retried"] = coverage?["state"] as? String == "partial" && engine.snapshotError.isEmpty &&
            recovered["lookback_hours"] as? Double == 12 && articles?.first?["summary"] as? String == "Changed report" &&
            categories?["Science"]?.count == 1 && categories?["World"]?.isEmpty == true
        settings.disabledSourceIDs.insert(chosen.id)
        await engine.fetchFresh(using: first)
        values["disabled"] = engine.status.contains("No sources enabled")
        values["totalCalls"] = await calls.count
        values["events"] = try engine.stories.revisions("fixture").count
        return values
    }
}
