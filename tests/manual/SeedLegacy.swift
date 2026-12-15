import Foundation

/// Build this file against the unmodified Mac sources at 5cbbec4 only.
/// No app is launched, no listener is started and no external request is made.
@main
struct SeedLegacy {
    enum Failure: Error { case profile, fixture }

    static func main() throws {
        guard let raw = ProcessInfo.processInfo.environment["AGENT_NEWSBOT_HOME"],
              AppPaths.bundleId.hasPrefix("ai.shadowfetch.agentnewsbot.test."),
              raw.hasSuffix("/AgentNewsBot"), !FileManager.default.fileExists(atPath: raw)
        else { throw Failure.profile }
        let directory = AppPaths.support
        let journal = StoryStore(path: directory.appendingPathComponent("stories.sqlite"))
        let cache = FreshnessStore(path: AppPaths.seenDB)
        _ = try BridgeCredential.loadOrCreate(at: AppPaths.tokenFile)
        _ = try journal.alertChange(["name": "Night sky", "action": "subscribe", "filters": ["q": "Lunar"],
                                     "enabled": true, "expected_version": 0])
        let time = Date().addingTimeInterval(-120)
        let title = "Lunar science team records the first winter observations"
        func report(_ number: Int, _ summary: String) -> Article {
            let url = "https://example.org/observations/\(number)"
            return Article(id: FreshnessStore.articleID(url: url, fallback: title), desk: .science, title: title,
                           url: url, source: "Synthetic \(number)", published: time, summary: summary,
                           tweet: title + " " + url, tweetChars: 88, hashtags: ["#Science"], extra: [:])
        }
        _ = try journal.ingest([report(1, "Initial results")])
        let current = try journal.ingest([report(1, "Updated findings"), report(2, "Reporting on the same survey")])
        guard let top = current.first, current.count == 1, let revision = top.wire["revision"] as? Int,
              revision == 2 else { throw Failure.fixture }
        _ = try journal.saveEditorial(top.id, change: [
            "expected_revision": revision, "expected_editorial_version": 0, "bookmarked": true,
            "generate": true, "notes": "Private synthetic evidence from version 1.4"
        ])
        _ = try journal.saveEditorial(top.id, change: [
            "expected_revision": revision, "expected_editorial_version": 1, "platform_status": ["x": "approved"]
        ])
        _ = try journal.librarySettings(kind: "search", name: "Moon", value: ["q": "Lunar"], write: true)
        _ = try journal.librarySettings(kind: "mute", name: "Other publisher", value: true, write: true)
        let identity = try journal.consumerChange(["consumer": "cold-start", "action": "create", "start": "history"])
        guard let generation = identity["generation"] as? Int else { throw Failure.fixture }
        _ = try journal.pending(consumer: "cold-start")
        _ = try journal.acknowledge(consumer: "cold-start", through: 1, generation: generation)
        _ = try journal.consumerChange(["consumer": "cold-start", "action": "lease", "expected_generation": generation,
                                        "worker": "old-client", "ttl_seconds": 180])
        cache.markBatch([(id: top.id, url: top.url, title: top.title, desk: top.desk.rawValue)])
        let key = "direct:rss:science:https://example.org/news"
        if let lease = try cache.health.begin(key: key, source: "Synthetic").0 {
            _ = try cache.health.finish(key: key, lease: lease, state: "success")
        } else { throw Failure.fixture }
        let unfinished = "direct:rss:science:https://example.org/in-flight"
        guard try cache.health.begin(key: unfinished, source: "In flight").0 != nil else { throw Failure.fixture }
        let clock = ISO8601DateFormatter().string(from: Date())
        let result = DeskResult(desk: .science, articles: current, skippedOld: 0, skippedDup: 0, sourceErrors: [],
                                sourceChecks: [SourceCheck(source: "Synthetic")])
        try SnapshotWriter.save(["fetched_at": clock, "articles": current.map(\.wire), "desks": [result.wire]],
                                in: AppPaths.exports)
        print("Synthetic 1.4 profile ready")
    }
}
