import Foundation

enum FeedWorkflow {
    @MainActor
    static func run(_ args: [String]) async throws -> [String: Any] {
        let path = URL(fileURLWithPath: args[2])
        if args[1] == "feed-urls" {
            let values = try JSONDecoder().decode([String].self, from: Data(contentsOf: path))
            return ["urls": values.map { (try? CustomFeed.address($0)) ?? "" }]
        }
        let prefs = "ai.shadowfetch.wireshadows.feed-test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: prefs)!
        defer { defaults.removePersistentDomain(forName: prefs) }
        let settings = SettingsStore(defaults: defaults)
        let registry = FeedRegistry.builtIns
        let custom = try CustomFeed(label: "Fixture", url: "https://www.example.org/feed", desk: .world)
        if args[1] == "feed-list" {
            try settings.setCustomFeed(custom, enabled: true)
            let list: FeedList
            do { list = try FeedList.read(path, excluding: settings.customFeeds) }
            catch { return ["rejected": true] }
            var result: [String: Any] = ["duplicates": list.duplicates, "invalid": list.invalid,
                                          "valid": list.feeds.count]
            do {
                try settings.importPaused(list.feeds)
            } catch {
                result["unchanged"] = settings.customFeeds == [custom] && settings.disabledSourceIDs.isEmpty
                return result
            }
            let loaded = SettingsStore(defaults: defaults)
            result["paused"] = loaded.disabledSourceIDs == Set(list.feeds.map(\.id))
            result["preserved"] = loaded.customFeeds == [custom] + list.feeds
            let extra = try CustomFeed(label: "Another", url: "https://www.example.org/extra", desk: .tech)
            result["atomic"] = (try? loaded.importPaused([extra, custom])) == nil &&
                               SettingsStore(defaults: defaults).customFeeds == loaded.customFeeds &&
                               loaded.customFeeds == settings.customFeeds
            let export = URL(fileURLWithPath: args[3])
            try FeedList.save(loaded.customFeeds, to: export)
            result["refused"] = (try? FeedList.save([custom], to: export)) == nil
            let roundTrip = try FeedList.read(export, excluding: [])
            result["roundTrip"] = roundTrip.feeds.count == loaded.customFeeds.count &&
                                  loaded.customFeeds.allSatisfy(roundTrip.feeds.contains)
            result["rows"] = list.feeds.map { [$0.label, $0.desk.title, $0.url] }
            return result
        }
        if args[1] == "feed-settings" {
            let disabled = Set(registry.map(\.id))
            settings.disabledSourceIDs = disabled
            try settings.setCustomFeed(custom, enabled: true)
            let reloaded = SettingsStore(defaults: defaults)
            let active = FeedRegistry.active(reloaded.sources, desks: Set(Desk.allCases), disabled: reloaded.disabledSourceIDs)
            let onlyCustom = active.values.flatMap { $0 } == [custom.source]
            let duplicate = (try? reloaded.setCustomFeed(custom, enabled: true)) == nil
            let restricted = (try? CustomFeed(label: "Bad desk", url: custom.url, desk: .markets)) == nil
            let feed = try CustomFeed(label: "New source", url: custom.url, desk: .science)
            try reloaded.setCustomFeed(feed, replacing: custom.id, enabled: false)
            let renamed = SettingsStore(defaults: defaults)
            let count = FeedRegistry.active(renamed.sources, desks: [.world, .science], disabled: renamed.disabledSourceIDs).count
            try renamed.removeCustomFeed(feed.id)
            let stored = SettingsStore(defaults: defaults)
            defaults.set(Data(#"[{"label":"i","url":"https://localhost/feed","desk":"ai"}]"#.utf8), forKey: "customFeeds")
            return ["distinct": disabled.count == registry.count, "connections": registry.count, "desks": Set(registry.map(\.desk)).count,
                    "onlyCustom": onlyCustom, "duplicate": duplicate, "restricted": restricted, "disabled": count == 0,
                    "removed": stored.sources == registry && stored.disabledSourceIDs == disabled,
                    "ignored": SettingsStore(defaults: defaults).customFeeds.isEmpty]
        }
        let feed = custom.source.feed!
        let store = FreshnessStore(path: path.appendingPathComponent("seen.sqlite"))
        let data = try Data(contentsOf: path.appendingPathComponent("sample.xml"))
        let load: RSSClient.Request = { _, tag, _ in
            if tag != nil { throw URLError(.badServerResponse) }
            return ConditionalResponse(notModified: false, data: data, etag: "v1")
        }
        let preview = await RSSClient.fetch(desk: .world, lookbackHours: 12, maxItems: 5,
                                            store: store, feeds: [feed], preview: true, request: load)
        let noWrites = preview.cacheUpdates.isEmpty && !FileManager.default.fileExists(atPath: path.appendingPathComponent("stories.sqlite").path)
        var out: [String: Any] = ["preview": preview.articles.count, "errors": preview.sourceErrors, "noWrites": noWrites]
        let first = await RSSClient.fetch(desk: .world, lookbackHours: 12, maxItems: 5,
                                          store: store, feeds: [feed], request: load)
        out["immediateRetry"] = first.sourceErrors
        guard let snapshot = first.cacheUpdates.first, let news = first.articles.first else { return out }
        store.saveFeedCache(snapshot.url, etag: snapshot.etag, lastModified: snapshot.lastModified,
                            body: snapshot.body, observedAt: snapshot.observedAt)
        out["snapshotBytes"] = snapshot.body?.count
        let second = await RSSClient.fetch(desk: .world, lookbackHours: 12, maxItems: 5, store: store, feeds: [feed]) { _, tag, _ in
            guard tag == "v1" else { throw URLError(.badServerResponse) }
            return ConditionalResponse(notModified: true, data: Data())
        }
        out["same"] = second.articles.first?.summary == news.summary && second.articles.first?.extra == news.extra
        out["summary"] = news.summary
        let journal = StoryStore(path: path.appendingPathComponent("stories.sqlite"))
        var direct = news
        direct.extra = [:]
        direct.source = "Curated"
        direct.summary = "Short original."
        _ = try journal.ingest([direct])
        _ = try journal.ingest([news])
        let item = try journal.readerPage(ReaderQuery()).items.first
        out["source"] = item?.article.source
        out["curated"] = item?.article.summary
        out["observations"] = item?.reports().first?.observations.count
        return out
    }
}
