import AppKit
import Foundation
import Security
import SQLite3
import WireFeedTransport

@main struct IntegrationHarness {
    static func main() async throws {
        let args = CommandLine.arguments
        if args[1] == "pause-note-write" {
            // The test driver waits for this byte before killing the isolated process.
            func pauseWriter() {
                FileHandle.standardOutput.write(Data([1]))
                _ = readLine()
            }
            let journal = StoryStore(path: URL(fileURLWithPath: args[2]))
            let sid = args[3]
            if args[4] == "before" {
                try journal.withDB { db in
                    let rows = try journal.run(db, "SELECT payload FROM editorial WHERE story_id=?", [sid])
                    var payload = try journal.decode(rows[0][0])
                    payload["notes"] = "replacement"
                    payload["version"] = 2
                    try journal.run(db, "UPDATE editorial SET payload=? WHERE story_id=?", [try journal.encode(payload), sid])
                    pauseWriter()
                }
            } else {
                _ = try journal.saveEditorial(sid, change: [
                    "expected_revision": 1, "expected_editorial_version": 1, "notes": "replacement"
                ])
                pauseWriter()
            }
            return
        }
        if args[1] == "reader-storage" {
            let store = StoryStore(path: URL(fileURLWithPath: args[2]))
            let original = "left\0right"
            let echoed = try store.withDB { db in try store.run(db, "SELECT ?", [original]) }
            let interrupted = try await Task.detached {
                do {
                    try store.withDB(readOnly: true) { db in
                        withUnsafeCurrentTask { $0?.cancel() }
                        _ = try store.run(db, """
                            WITH RECURSIVE seq(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM seq WHERE x<1000000)
                            SELECT sum(x) FROM seq
                            """)
                    }
                    return false
                } catch is CancellationError { return true }
            }.value
            let usable = try store.withDB { db in try store.run(db, "SELECT 1") }
            try output(["nul": echoed == [[original]], "cancelled": interrupted, "reopened": usable == [["1"]]])
            return
        }
        if args[1] == "source-inventory" {
            let rows = FeedRegistry.builtIns.map { [$0.desk.title, $0.rss ? "RSS" : "Data", $0.name, $0.address] }
            try output(["sources": rows])
            return
        }
        if args[1] == "private-export-failure" {
            // A write that fails partway must not leave a truncated file at the chosen path.
            let url = URL(fileURLWithPath: args[2])
            var original = rlimit()
            getrlimit(RLIMIT_FSIZE, &original)
            signal(SIGXFSZ, SIG_IGN)
            var small = original
            small.rlim_cur = 16
            setrlimit(RLIMIT_FSIZE, &small)
            var failed = false
            do { try PrivateExport.write(Data(repeating: 65, count: 1024), to: url) } catch { failed = true }
            setrlimit(RLIMIT_FSIZE, &original)
            let leftover = FileManager.default.fileExists(atPath: url.path)
            var retried = false
            if !leftover {
                try PrivateExport.write(Data("complete".utf8), to: url)
                retried = (try? String(contentsOf: url, encoding: .utf8)) == "complete"
            }
            try output(["failed": failed, "leftover": leftover, "retried": retried])
            return
        }
        if args[1] == "freshness-batch" {
            // Force a failing row and a failing COMMIT on the long-lived seen connection.
            let url = URL(fileURLWithPath: args[2])
            let store = FreshnessStore(path: url) { sqlite3_exec($0, "PRAGMA foreign_keys=ON", nil, nil, nil) }
            let lazy = !FileManager.default.fileExists(atPath: url.path)
            _ = store.hasSeen("open")  // The connection and schema are created on first use.
            var side: OpaquePointer?
            guard sqlite3_open(url.path, &side) == SQLITE_OK, let side else { throw CocoaError(.fileReadUnknown) }
            defer { sqlite3_close(side) }
            sqlite3_busy_timeout(side, 2000)
            guard sqlite3_exec(side, """
                CREATE TABLE parent(id TEXT PRIMARY KEY);
                CREATE TABLE child(ref TEXT REFERENCES parent(id) DEFERRABLE INITIALLY DEFERRED);
                CREATE TRIGGER seen_abort BEFORE INSERT ON seen WHEN NEW.id='abort' BEGIN SELECT RAISE(ABORT,'forced'); END;
                CREATE TRIGGER seen_dangling AFTER INSERT ON seen WHEN NEW.id='dangling' BEGIN INSERT INTO child VALUES('missing'); END;
                """, nil, nil, nil) == SQLITE_OK else { throw CocoaError(.fileWriteUnknown) }
            func stored(_ id: String) -> Bool {
                var stmt: OpaquePointer?
                defer { sqlite3_finalize(stmt) }
                sqlite3_prepare_v2(side, "SELECT 1 FROM seen WHERE id=?", -1, &stmt, nil)
                sqlite3_bind_text(stmt, 1, id, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
                return sqlite3_step(stmt) == SQLITE_ROW
            }
            let stepOK = store.markBatch([("first", "https://example.org/1", "One", "world"),
                                          ("abort", "https://example.org/2", "Two", "world")])
            let stepOpen = store.isInTransaction
            let commitOK = store.markBatch([("second", "https://example.org/3", "Three", "world"),
                                            ("dangling", "https://example.org/4", "Four", "world")])
            let commitOpen = store.isInTransaction
            store.mark(id: "later", url: "https://example.org/5", title: "Five", desk: "world")
            let goodOK = store.markBatch([("good", "https://example.org/6", "Six", "world")])
            try output(["step_ok": stepOK, "step_open": stepOpen, "partial_stored": stored("first"),
                        "commit_ok": commitOK, "commit_open": commitOpen, "commit_stored": stored("second"),
                        "later_visible": stored("later"), "good_ok": goodOK, "good_visible": stored("good"),
                        "open_at_end": store.isInTransaction, "opened_lazily": lazy])
            return
        }
        if args[1] == "reader-ui-logic" {
            try output(try await MainActor.run { try ReaderUILogic.run() })
            return
        }
        if args[1] == "public-hosts" {
            let hosts = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[2]))) as! [String]
            let allowed = hosts.map { host -> Bool in
                var bytes = [UInt8](repeating: 0, count: 16)
                let ipv6 = host.contains(":")
                guard inet_pton(ipv6 ? AF_INET6 : AF_INET, host, &bytes) == 1 else { return false }
                return ws_feed_public_address(bytes, ipv6 ? 16 : 4)
            }
            try output(["public": allowed])
            return
        }
        if args[1] == "refresh-workflow" {
            try output(try await RefreshWorkflow.run())
            return
        }
        if args[1] == "notice-workflow" {
            try output(try await NotificationWorkflow.run())
            return
        }
        if ["feed-fixture", "feed-settings", "feed-urls", "feed-list"].contains(args[1]) {
            try output(try await FeedWorkflow.run(args))
            return
        }
        if args[1] == "paging-workflow" {
            try output(try await ReaderWorkflow.paging())
            return
        }
        if args[1] == "triage-workflow" {
            try output(try await ReaderWorkflow.triage())
            return
        }
        if args[1] == "reader-workflow" {
            try output(try await ReaderWorkflow.run(visit: args[2] == "visit", stub: args[2] == "handoff" ? args[3] : nil))
            return
        }
        if args[1] == "migration" {
            let coordinator = MigrationCoordinator(destination: URL(fileURLWithPath: args[2], isDirectory: true),
                helper: URL(fileURLWithPath: args[3]), python: args[4])
            do {
                if args[6] == "new" {
                    try coordinator.startFresh()
                    try output(["fresh":true]); return
                }
                if args[6] == "profile-isolation" {
                    try output(try await MainActor.run {
                        try ReaderWorkflow.isolation(coordinator, old: URL(fileURLWithPath: args[5], isDirectory: true))
                    })
                    return
                }
                let source = URL(fileURLWithPath: args[5], isDirectory: true)
                if args[6] == "backup-research" {
                    let info = try await coordinator.backupResearch(to: source)
                    try output(["kind":info.kind, "counts":info.counts, "roots":info.roots])
                    return
                }
                if args[6] == "backup-application" || args[6] == "backup-running" {
                    let config = try Data(contentsOf: URL(fileURLWithPath: args[8]))
                    let info = try await coordinator.backupApplication(home: URL(fileURLWithPath: args[7]),
                        preferences: config, archive: source, writersStopped: args[6] == "backup-application")
                    try output(["kind":info.kind, "counts":info.counts, "roots":info.roots, "theme":info.values?.appearance ?? ""])
                    return
                }
                let info = try await coordinator.review(source)
                if args[6] == "preferences" {
                    let defaults = UserDefaults(suiteName: AppPaths.bundleId + "." + UUID().uuidString)!
                    let settings = SettingsStore(defaults: defaults)
                    let feeds = info.reviewedFeeds
                    settings.beginProfile(importing: info.values, recovered: true, importedFeeds: feeds)
                    let loaded = SettingsStore(defaults: defaults)
                    let paused = loaded.customFeeds.allSatisfy { loaded.disabledSourceIDs.contains($0.id) }
                    let disabled = FeedRegistry.builtIns.filter { loaded.disabledSourceIDs.contains($0.id) }
                    try output(["feeds":loaded.customFeeds.count, "paused":paused,
                                "disabled":disabled.map(\.name), "menu":loaded.showMenuExtra,
                                "agents":loaded.agentsEnabled || loaded.bridgeEnabled || loaded.worldMonitorEnabled])
                    return
                }
                if args[6] == "race" { try coordinator.startFresh() }
                if args[6] != "review" {
                    try await coordinator.activate(source, reviewed: info, snapshots: args[7], importSettings: false)
                }
                try output(["kind":info.kind,"counts":info.counts,"roots":info.roots,"size":info.bytes])
            } catch { try output(["error":error.localizedDescription]) }
            return
        }
        if args[1] == "health-network" {
            let health = SourceHealth(path: URL(fileURLWithPath:args[2]))
            let results = await health.run(key:"network-fixture",source:"Fixture",desk:.science) {
                var errors: [String] = []
                for _ in 0..<10 {
                    do { _ = try await Net.data(from:URL(string:args[3])!) }
                    catch { errors.append("request failed") }
                }
                return [DeskResult(desk:.science,articles:[],skippedOld:0,skippedDup:0,sourceErrors:errors)]
            }
            try output(["coverage":Coverage.summary(results.flatMap(\.coverageChecks)),"history":try health.list()]); return
        }
        if args[1] == "health" {
            let health = SourceHealth(path:URL(fileURLWithPath:args[2])), now = Double(args[4])!
            do {
                switch args[3] {
                case "begin":
                    let (lease,row) = try health.begin(key:args[5],source:"Fixture",now:now)
                    try output(["lease":lease as Any? ?? NSNull(),"row":row])
                case "finish":
                    try output(try health.finish(key:args[5],lease:args[6],state:args[7],code:args.count>8 ? args[8] : "",retryAt:args.count>9 ? Double(args[9])! : 0,now:now))
                case "retry": try output(["retry_at":SourceHealth.retryTime(args[5],now:now)])
                default: try output(["sources":try health.list(now:now)])
                }
            } catch { try output(["error":"health storage or request failure"]) }
            return
        }
        if args[1] == "setup-policy" {
            let values = await MainActor.run { () -> [String: Any] in
                let name = "ai.shadowfetch.wireshadows.setup-test." + UUID().uuidString
                let defaults = UserDefaults(suiteName: name)!
                defer { defaults.removePersistentDomain(forName: name) }
                let fresh = SettingsStore(defaults: defaults)
                let first = fresh.setupCompleted
                fresh.save()
                let pending = SettingsStore(defaults: defaults).setupCompleted
                fresh.setupCompleted = true; fresh.save()
                let completed = SettingsStore(defaults: defaults).setupCompleted
                defaults.removePersistentDomain(forName: name)
                defaults.set(false, forKey: "autoRefresh")
                defaults.set([String](), forKey: "enabledDesks")
                defaults.set("https://existing.example", forKey: "worldMonitorURL")
                let legacy = SettingsStore(defaults: defaults)
                return ["fresh": first, "pending": pending, "completed": completed,
                        "legacy": legacy.setupCompleted, "auto_refresh": legacy.autoRefresh,
                        "desks": legacy.enabledDesks.count, "origin": legacy.worldMonitorURL]
            }
            try output(values); return
        }
        if args[1] == "wm-test" {
            let result = await WorldMonitorClient.test(base: args[2], key: args.count > 4 ? args[4] : "fixture-secret", variant: args.count > 3 ? args[3] : "full")
            try output(["code": result.code, "message": result.message, "succeeded": result.succeeded]); return
        }
        if args[1] == "snapshot-save" {
            do {
                let directory = URL(fileURLWithPath: args[2])
                let mode = args.count > 3 ? args[3] : "ok"
                let value: [String: Any] = mode == "large" ? ["data": String(repeating: "x", count: 16 * 1024 * 1024)] : ["value": mode]
                let archive = try SnapshotWriter.save(value, in: directory, commit: { source, destination in
                    if mode == "full" { throw SnapshotWriter.Failure.io(ENOSPC) }
                    try SnapshotWriter.replace(source, destination)
                })
                try output(["archive": archive.path])
            } catch { try output(["error": error.localizedDescription]) }
            return
        }
        if args[1] == "redirect-policy" {
            let origin = URL(string: "https://news.example.org/path/feed")!
            let locations = ["/new", "https://cdn.example.org/feed", "http://news.example.org",
                             "https://localhost/feed", "https://user@example.org/", "https://example.org:8443/"]
            let destinations = locations.map { value in
                let response = HTTPURLResponse(url: origin, statusCode: 302, httpVersion: nil,
                                               headerFields: ["Location": value])!
                return HTTPTransport.redirectTarget(response)?.absoluteString ?? ""
            }
            try output(["urls": destinations])
            return
        }
        if args[1] == "http-cancel" {
            let url = URL(string: args[2])!
            let work = Task { try await Net.data(from: url) }
            try await Task.sleep(for: .milliseconds(150))
            work.cancel()
            do { _ = try await work.value; try output(["cancelled": false]) }
            catch { try output(["cancelled": error is CancellationError]) }
            return
        }
        if args[1] == "http-get" {
            do { try output(["bytes": try await Net.data(from: URL(string: args[2])!, timeout: Double(args[3])!).count]) }
            catch { try output(["error": error.localizedDescription]) }
            return
        }
        if args[1] == "safe-urls" {
            let rows = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[2]))) as! [String]
            try output(["safe": rows.map { ArticleURL.validated($0) != nil }]); return
        }
        if args[1] == "credential" {
            do {
                let path = URL(fileURLWithPath: args[2])
                let token = args.count > 3 ? try BridgeCredential.rotate(at: path, expected: args[3]) : try BridgeCredential.loadOrCreate(at: path)
                try output(["token": token])
            } catch { try output(["error": error.localizedDescription]) }
            return
        }
        if args[1] == "credential-server" {
            let path = URL(fileURLWithPath: args[2]), bridge = AgentBridge()
            let old = try BridgeCredential.loadOrCreate(at: path)
            guard bridge.start(port: Int(args[3])!, token: old) else { throw StoryStore.Failure.database }
            print("ready"); fflush(stdout)
            _ = readLine()
            let updated = try BridgeCredential.rotate(at: path, expected: old)
            bridge.replaceToken(updated)
            print("rotated"); fflush(stdout)
            try await Task.sleep(nanoseconds: 30_000_000_000)
            return
        }
        if args[1] == "port-probe" { try output(["ready": await OpenClawClient.portOpen(args[2])]); return }
        if ["hermes-api", "hermes-probe", "hermes-test"].contains(args[1]) {
            let settings = await MainActor.run { () -> SettingsStore in
                let settings = SettingsStore.shared
                settings.hermesUseCLI = false
                settings.hermesAPIURL = args[2]
                if args.count > 3 { settings.hermesModel = args[3] }
                return settings
            }
            if args[1] == "hermes-probe" {
                let status = await HermesClient.probe(settings: settings)
                try output(["ready": status.ready, "can_send": status.canSend, "detail": status.detail]); return
            }
            if args[1] == "hermes-test" {
                do { try await HermesClient.test(settings: settings); try output(["tested": true]) }
                catch { try output(["error": error.localizedDescription]) }
                return
            }
            do { try output(["output": try await HermesClient.send(articles: [], settings: settings)]) }
            catch { try output(["error": "handoff failed"]) }
            return
        }
        if args[1] == "process" {
            let task = Task { try await AgentProcess.run(path: args[2], arguments: Array(args.dropFirst(5)), timeout: Double(args[3])!, maxOutput: Int(args[4])!) }
            if ProcessInfo.processInfo.environment["ANB_CANCEL_PROCESS"] == "1" {
                try await Task.sleep(nanoseconds: 100_000_000); task.cancel()
            }
            do { try output(["output": try await task.value]) }
            catch { try output(["error": error.localizedDescription, "cancelled": error is CancellationError]) }
            return
        }
        if args[1] == "snapshot" {
            let value = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[2]))) as! [String: Any]
            let restored = SnapshotPolicy.restore(value, lookback: 12, enabled: [.science, .tech], limit: 20,
                now: Date(timeIntervalSince1970: 1795780800))
            try output(["articles": restored.articles.map(\.wire), "desks": restored.desks.map(\.wire), "fetched_at": restored.fetchedAt ?? ""]); return
        }
        if args[1] == "snapshot-merge" {
            let value = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[2]))) as! [String: Any]
            let old = try (value["previous"] as! [[String: Any]]).map { try Article.fromWire($0) }
            let fresh = try (value["fresh"] as! [[String: Any]]).map { try Article.fromWire($0) }
            try output(["articles": SnapshotPolicy.merge(previous: old, fresh: fresh, previousFetchedAt: nil, lookback: 12,
                enabled: [.science, .tech], limit: value["limit"] as? Int ?? 20, now: Date(timeIntervalSince1970: 1795780800)).map(\.wire)]); return
        }
        if args[1] == "paths" {
            try output(["support": AppPaths.support.path, "bundle": AppPaths.bundleId]); return
        }
        if args[1] == "desk-counts" {
            let rows = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[2]))) as! [[String: Any]]
            let result = DeskResult(desk: .science, articles: try rows.map { try Article.fromWire($0) }, skippedOld: 0, skippedDup: 0, sourceErrors: [])
            try output(result.wire); return
        }
        if args[1] == "coverage" {
            let rows = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[2]))) as! [[String: String]]
            let checks = rows.map { SourceCheck(source: $0["source"]!, provider: $0["provider"] ?? "direct", state: $0["state"]!, checkedAt: "fixture") }
            try output(Coverage.summary(checks)); return
        }
        if args[1] == "xtext" {
            let rows = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[2]))) as! [[String: Any]]
            try output(["items": try rows.map { try XText.request($0) }]); return
        }
        if args[1] == "keychain-failure" {
            var deletes = 0, adds = 0
            let ops = Keychain.Operations(update: { _, _ in errSecAuthFailed },
                add: { _ in adds += 1; return errSecSuccess },
                delete: { _ in deletes += 1; return errSecSuccess },
                read: { _ in (errSecAuthFailed, nil) })
            var writeFailed = false, readFailed = false
            do { try Keychain.set("new secret", account: "fixture", using: ops) } catch { writeFailed = true }
            do { _ = try Keychain.get("fixture", using: ops) } catch { readFailed = true }
            try output(["write_failed": writeFailed, "read_failed": readFailed, "deletes": deletes, "adds": adds])
            return
        }
        if args[1] == "canonical-fixtures" {
            let rows = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[2]))) as! [[String: String]]
            try output(["items": rows.map { ["canonical": CanonicalURL.fingerprint($0["raw"]!), "id": FreshnessStore.articleID(url: $0["raw"]!, fallback: "")] }]); return
        }
        if args[1] == "rss-parse" {
            do {
                let items = try RSSParser.parseChecked(data: Data(contentsOf: URL(fileURLWithPath: args[2])))
                try output(["items": items.map { ["title": $0.title, "url": $0.link, "summary": HTMLText.strip($0.summary)] }])
            } catch { try output(["error": "invalid feed"]) }
            return
        }
        if args[1] == "stamp-parity" {
            // The shared formatter must match a fresh one exactly, including the
            // millisecond rounding near whole seconds, from several threads at once.
            var times: [Double] = [0, -1, 0.9999999, 59.9999, -0.5, 1797432021.999999, -48463720473.00048, 253402300799.9999]
            var seed: UInt64 = 0x5EED
            for index in 0..<4000 {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                let time = Double(seed >> 11) / Double(1 << 53) * 9e9 - 2e9
                // Half land within a millisecond of a whole second.
                times.append(index % 2 == 0 ? time : time.rounded(.down) + 0.9995 + Double(index % 5) * 0.0001)
            }
            let all = times
            let mismatches = await withTaskGroup(of: Int.self) { group in
                for part in 0..<8 {
                    group.addTask {
                        all.enumerated().filter { $0.offset % 8 == part }.reduce(0) { count, item in
                            let date = Date(timeIntervalSince1970: item.element)
                            return count + (DateStamp.stamp(date) == ISO8601DateFormatter().string(from: date) ? 0 : 1)
                        }
                    }
                }
                return await group.reduce(0, +)
            }
            try output(["checked": all.count, "mismatches": mismatches]); return
        }
        if args[1] == "rss-parse-ungated" {
            // Skips FeedXML.check to prove the parser itself refuses DTD declarations.
            let xml = XMLParser(data: try Data(contentsOf: URL(fileURLWithPath: args[2]))), delegate = RSSParser()
            xml.delegate = delegate
            xml.shouldResolveExternalEntities = false
            xml.externalEntityResolvingPolicy = .never
            try output(["parsed": xml.parse()]); return
        }
        if args[1] == "rss" {
            let store = FreshnessStore(path: URL(fileURLWithPath: args[3]))
            let result = await RSSClient.fetch(desk: .science, lookbackHours: Double(args[4])!, maxItems: Int(args[5])!, store: store, feeds: [FeedSource(url: args[2], label: "Fixture")])
            for update in result.cacheUpdates { store.saveFeedCache(update.url, etag: update.etag, lastModified: update.lastModified, body: update.body, observedAt: update.observedAt) }
            try output(["articles": result.articles.map(\.wire), "errors": result.sourceErrors, "coverage": Coverage.summary(result.coverageChecks)]); return
        }
        if args[1] == "fetch" {
            let results = await WorldMonitorClient.fetch(enabled: true, base: args[2], key: "test-fixture-key", variant: "tech", lookback: 100000, limit: 20)
            try output(["articles": results.flatMap(\.articles).map(\.wire), "errors": results.flatMap(\.sourceErrors), "coverage": Coverage.summary(results.flatMap(\.coverageChecks))])
            return
        }
        if args[1] == "digest" {
            let data = try Data(contentsOf: URL(fileURLWithPath: args[2]))
            let results = try WorldMonitorClient.parse(data: data, lookback: 12, limit: 20, now: Date(timeIntervalSince1970: 1795780800))
            try output(["articles": results.flatMap(\.articles).map(\.wire), "errors": results.flatMap(\.sourceErrors), "coverage": Coverage.summary(results.flatMap(\.coverageChecks))])
            return
        }
        if args[1] == "skill-install" {
            try output(["installed": SkillInstaller.install(args[3], at: URL(fileURLWithPath: args[2]))])
            return
        }
        if args[1] == "market-checkpoints" {
            let rows = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[2]))) as! [[String: Any]]
            let articles = try rows.map { try Article.fromWire($0) }
            try output(["symbols": MarketsClient.checkpoints(for: articles, observations: [("AAA", "101"), ("BBB", "150")]).map { $0.0 }])
            return
        }
        let store = StoryStore(path: URL(fileURLWithPath: args[2]))
        if args[1] == "damaged-journal" {
            // One process, so the store's stop on writes after damage is observable.
            func attempt(_ work: () throws -> Void) -> String {
                do { try work(); return "ok" }
                catch StoryStore.Failure.damaged { return "damaged" }
                catch { return "storage" }
            }
            let query = ReaderQuery()
            let page = attempt { _ = try store.readerPage(query) }
            let mark = attempt { _ = try store.markRead(matching: query, from: nil, throughEvent: nil) }
            let preflight = attempt { try store.storagePreflight() }
            let alertsRead = attempt { _ = try store.alerts() }
            let receiptRead = attempt { _ = try store.repairReceipt("missing-op") }
            let report = OperatorReport.read(stories: store, health: SourceHealth(path: URL(fileURLWithPath: args[3])))
            try output(["page": page, "mark": mark, "preflight": preflight,
                        "alerts_read": alertsRead, "receipt_read": receiptRead,
                        "operations": (report["errors"] as? [String: String])?["storage"] ?? "",
                        "advice": StoryStore.advice(for: StoryStore.Failure.damaged, otherwise: "other"),
                        "other": StoryStore.advice(for: StoryStore.Failure.database, otherwise: "other")])
            return
        }
        if args[1] == "stale-next-unread" {
            let result = try await Task { @MainActor () async throws -> [String: Any] in
                let engine = NewsEngine()
                let reader = ReaderModel(engine: engine)
                reader.navigate(.search)
                for _ in 0..<200 where reader.loading { try await Task.sleep(for: .milliseconds(10)) }
                guard let first = reader.items.first, let last = reader.items.last else { return ["error": "no items"] }
                // Save one story, then mark all stories read except none in Search so nextUnread returns nil.
                reader.bookmark(first)
                for _ in 0..<200 where reader.writing || reader.loading { try await Task.sleep(for: .milliseconds(10)) }
                _ = try engine.stories.markRead(matching: ReaderQuery(), from: nil, throughEvent: nil)
                reader.reload()
                for _ in 0..<200 where reader.loading { try await Task.sleep(for: .milliseconds(10)) }
                reader.select(last.id)
                // Trigger async nextUnread (will return nil and toast "No unread stories here."),
                // then immediately navigate to Saved before the detached search returns.
                reader.selectNextUnread()
                reader.navigate(.saved)
                for _ in 0..<200 {
                    try await Task.sleep(for: .milliseconds(10))
                    if !reader.loading && reader.section == .saved {
                        try await Task.sleep(for: .milliseconds(150))
                        break
                    }
                }
                for _ in 0..<200 where reader.loading { try await Task.sleep(for: .milliseconds(10)) }
                return [
                    "section": reader.section.storageKey,
                    "page": reader.page,
                    "count": reader.items.count,
                    "message": reader.message
                ]
            }.value
            try output(result)
            return
        }
        if args[1] == "reader" {
            let raw = try Data(contentsOf: URL(fileURLWithPath: args[3]))
            let request = try JSONSerialization.jsonObject(with: raw) as! [String: Any]
            do {
                let id = request["id"] as? String ?? ""
                let rev = request["revision"] as? Int ?? 1
                var query = ReaderQuery()
                query.text = request["q"] as? String ?? ""
                query.source = request["source"] as? String ?? ""
                query.desk = (request["desk"] as? String).flatMap(Desk.init(rawValue:))
                query.since = (request["since"] as? Double).map(Date.init(timeIntervalSince1970:))
                query.until = (request["until"] as? Double).map(Date.init(timeIntervalSince1970:))
                query.limit = request["limit"] as? Int ?? 50
                query.currentIDs = (request["ids"] as? [String]).map(Set.init)
                query.unread = request["unread"] as? Bool ?? false
                query.keep = request["keep"] as? String
                query.following = request["following"] as? Bool ?? false
                query.updatesOnly = request["updates"] as? Bool ?? false
                query.saved = request["saved"] as? Bool ?? false
                query.includeMuted = request["include_muted"] as? Bool ?? false
                query.sort = ReaderSort(rawValue: request["sort"] as? String ?? "") ?? .latest
                func cursorArg(_ key: String) throws -> ReaderCursor? {
                    guard let value = request[key] as? [String: Any] else { return nil }
                    return try JSONDecoder().decode(ReaderCursor.self, from: JSONSerialization.data(withJSONObject: value))
                }
                func receiptArg() -> ReadReceipt {
                    let value = request["receipt"] as! [String: Any]
                    return ReadReceipt(markedAt: value["marked_at"] as! String, entries: (value["entries"] as! [[Any]]).map {
                        ReadReceipt.Entry(id: $0[0] as! String, revision: $0[1] as! Int,
                                          readAt: $0[2] as? String, readRevision: $0[3] as? Int)
                    })
                }
                var extra: [String: Any] = [:]
                func record(_ value: ReadReceipt) {
                    extra["receipt"] = ["marked_at": value.markedAt, "entries": value.entries.map {
                        [$0.id, $0.revision, $0.readAt ?? NSNull(), $0.readRevision ?? NSNull()] as [Any]
                    }]
                }
                switch request["action"] as? String {
                case "live-title":
                    _ = try store.readerPage(query)
                    _ = try store.withDB { db in
                        try store.run(db, "UPDATE stories SET payload=json_set(payload,'$.title',?) WHERE id=?",
                                      ["Glacier bulletin", "story-00000"])
                    }
                case "bulk-edit-refresh":
                    // Time the first read after another writer changed every story.
                    _ = try store.readerPage(query)
                    _ = try store.withDB { db in
                        try store.run(db, "UPDATE stories SET payload=json_set(payload,'$.title','Glacier bulletin '||id)")
                    }
                    FileHandle.standardError.write(Data("refreshing\n".utf8))
                    let cpu = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
                    let began = Date()
                    _ = try store.readerPage(query)
                    extra["refresh_ms"] = -began.timeIntervalSinceNow * 1000
                    extra["refresh_cpu_ms"] = Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - cpu) / 1e6
                case "interrupted-refresh":
                    // The driver edits and merges stories from another process at each step.
                    func handshake(_ step: String) {
                        FileHandle.standardError.write(Data("\(step)\n".utf8))
                        _ = readLine()
                    }
                    _ = try store.readerPage(query)
                    handshake("opened")
                    let began = Date()
                    let refresh = Task.detached { try store.readerPage(query) }
                    FileHandle.standardError.write(Data("refreshing\n".utf8))
                    try await Task.sleep(for: .milliseconds(request["cancel_ms"] as? Int ?? 200))
                    refresh.cancel()
                    if case .failure(let error) = await refresh.result { extra["cancelled"] = error is CancellationError }
                    else { extra["cancelled"] = false }
                    extra["interrupted_ms"] = -began.timeIntervalSinceNow * 1000
                    handshake("cancelled")
                    let retried = Date()
                    _ = try store.readerPage(query)
                    extra["retry_ms"] = -retried.timeIntervalSinceNow * 1000
                case "page-read":
                    let page = request["page"] as! [[String: Any]]
                    try store.markPageRead(page.map { (id: $0["id"] as! String, revision: $0["revision"] as! Int) })
                case "read": try store.changeReader(id, revision: rev, .read(request["value"] as! Bool))
                case "follow": try store.changeReader(id, revision: rev, .follow(request["value"] as! Bool))
                case "seen": try store.changeReader(id, revision: rev, .seen(request["event"] as! Int))
                case "clear": try store.clearReadingHistory()
                case "mark-read":
                    record(try store.markRead(matching: query, from: try cursorArg("from"), throughEvent: request["through"] as? Int))
                case "undo-read": record(try store.undoRead(receiptArg()))
                case "redo-read": record(try store.redoRead(receiptArg()))
                case "next-unread":
                    let found = try store.nextUnread(query, after: try cursorArg("after"), excluding: request["excluding"] as? String)
                    extra["location"] = try found.map { [
                        "id": $0.id, "pages": try JSONSerialization.jsonObject(with: JSONEncoder().encode($0.pages))
                    ] as [String: Any] } ?? NSNull()
                default: break
                }
                query.cursor = try cursorArg("cursor")
                var times: [Double] = []
                let start = Date()
                let counts = try store.readerCounts()
                let setup = -start.timeIntervalSinceNow * 1000
                var page: ReaderPage!
                for _ in 0..<max(1,min(request["repeat"] as? Int ?? 1,100)) {
                    let began = Date()
                    page = try store.readerPage(query)
                    times.append(-began.timeIntervalSinceNow * 1000)
                }
                let rows: [[String: Any]] = page.items.map { item in
                    ["id":item.id,"revision":item.revision,"unread":item.unread,"updated":item.updatedSinceRead,
                     "follow":item.following,"saved":item.saved,"changed":item.followUpdate,"event":item.event,
                     "reports":item.reports().count,"safe":item.safeLinks,"can_open":item.link != nil]
                }
                let cursor: Any = try page.next.map { try JSONSerialization.jsonObject(with: JSONEncoder().encode($0)) } ?? NSNull()
                try output(["items":rows,"next":cursor,"times":times,"setup":setup,"saved":counts.saved,
                            "followed":counts.followed,"updates":counts.updates,"alerts":counts.alerts,
                            "historicalSaved":counts.historicalSaved,"latest_event":counts.latestEvent ?? 0]
                            .merging(extra) { $1 })
            } catch LibraryFailure.conflict { try output(["error":"conflict"]) }
              catch LibraryFailure.missing { try output(["error":"missing"]) }
              catch LibraryFailure.invalid { try output(["error":"invalid"]) }
              catch { try output(["error":"storage"]) }
            return
        }
        if args[1] == "library-op" {
            let value = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[3]))) as! [String: Any]
            switch value["op"] as? String {
            case "storage": try output(try store.storageStatus())
            case "storage-change":
                do { try output(try store.storageChange(value["change"] as! [String: Any])) }
                catch LibraryFailure.conflict(let message) { try output(["error":"conflict","message":message]) }
                catch LibraryFailure.invalid(let message) { try output(["error":"invalid","message":message]) }
            case "alerts": try output(try store.alerts(value["query"] as? [String: String] ?? [:]))
            case "alert-change":
                do { try output(try store.alertChange(value["change"] as! [String: Any])) }
                catch LibraryFailure.conflict(let message) { try output(["error":"conflict","message":message]) }
                catch LibraryFailure.invalid(let message) { try output(["error":"invalid","message":message]) }
                catch LibraryFailure.missing { try output(["error":"missing"]) }
            case "repair":
                do { try output(try store.repairGroup(value["change"] as! [String: Any])) }
                catch LibraryFailure.conflict(let message) { try output(["error": "conflict", "message": message]) }
                catch LibraryFailure.invalid(let message) { try output(["error": "invalid", "message": message]) }
                catch LibraryFailure.missing { try output(["error": "missing"]) }
                catch { try output(["error": "storage"]) }
            case "repair-receipt": try output(try store.repairReceipt(value["id"] as! String) ?? [:])
            case "reconcile-groups": try output(["stories": store.reconcileGroups(value["stories"] as! [[String: Any]])])
            case "search": try output(try store.library(value["query"] as? [String: String] ?? [:]))
            case "save": try output(try store.saveEditorial(value["id"] as! String, change: value["change"] as! [String: Any]))
            case "settings": try output(try store.librarySettings(kind: value["kind"] as? String, name: value["name"] as? String, value: value["value"], write: value["write"] as? Bool ?? false))
            case "brief": try output(try store.researchBrief(value["id"] as! String))
            case "build-brief": try output(EditorialBrief.build(value["story"] as! [String: Any], previous: value["previous"] as? [String: Any]))
            case "export": try output(try store.researchExport(value["id"] as! String))
            case "export-files": try output(["folder": ResearchPackage.write(store.researchExport(value["id"] as! String), in: URL(fileURLWithPath: value["destination"] as! String)).path])
            default: try output(try store.editorial(value["id"] as! String) ?? [:])
            }
            return
        }
        if args[1] == "ingest" || args[1] == "ingest-error" {
            let rows = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[3]))) as! [[String: Any]]
            let articles = try rows.map { try Article.fromWire($0) }
            if args[1] == "ingest-error" {
                do { _ = try store.ingest(articles); try output(["failed": false]) }
                catch { try output(["failed": true]) }
            } else { try output(["articles": try store.ingest(articles).map(\.wire)]) }
            return
        }
        if args[1] == "lifecycle" {
            let bridge = AgentBridge()
            let occupied = AgentBridge()
            let port = Int(args[3])!, other = Int(args[4])!
            guard occupied.start(port: other, token: "occupied") else { throw StoryStore.Failure.database }
            var failures = 0
            for _ in 0..<300 {
                if !bridge.start(port: port, token: "integration-test-token") { failures += 1 }
            }
            let rejected = !bridge.start(port: other, token: "new-token")
            let preserved = bridge.isListening && Int(bridge.port) == port
            for _ in 0..<100 {
                bridge.stop()
                if !bridge.start(port: port, token: "integration-test-token") { failures += 1 }
            }
            bridge.stop(); occupied.stop()
            try output(["failures": failures, "occupied_rejected": rejected, "old_listener_preserved": preserved])
            return
        }
        if args[1].hasPrefix("serve") {
            let bridge = AgentBridge()
            bridge.stories = store
            bridge.sourceHealth = SourceHealth(path: URL(fileURLWithPath: args[2]).deletingLastPathComponent().appendingPathComponent("source-health.sqlite"))
            if args[1] == "serve-slow" || args[1] == "serve-fail" {
                bridge.fetchHandler = {
                    try await Task.sleep(nanoseconds: 2_000_000_000)
                    if args[1] == "serve-fail" { throw StoryStore.Failure.database }
                    return 7
                }
            }
            guard bridge.start(port: Int(args[3])!, token: "integration-test-token") else { throw StoryStore.Failure.database }
            FileHandle.standardOutput.write(Data("ready\n".utf8))
            while !Task.isCancelled { try await Task.sleep(nanoseconds: 1_000_000_000) }
            return
        }
        if args[1] == "story" { try output(["story": store.story(args[3]) ?? [:]]); return }
        if args[1] == "revisions" { try output(["revisions": store.revisions(args[3])]); return }
        if args[1] == "revision-page" {
            let page = try store.revisionPage(args[3], before: Int(args[4]) ?? .max, limit: Int(args[5]) ?? 25)
            try output(["revisions": page.rows, "earlier": page.earlier as Any? ?? NSNull()])
            return
        }
        if args[1] == "pending" { try output(store.pending(consumer: args[3])); return }
        if args[1] == "ack" { try output(store.acknowledge(consumer: args[3], through: Int(args[4])!)); return }
    }
    static func output(_ value: Any) throws {
        FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]))
        FileHandle.standardOutput.write(Data("\n".utf8))
    }
}

/// Pure reader logic behind the 1.6 keyboard, inspector and restoration work.
@MainActor
enum ReaderUILogic {
    static func run() throws -> [String: Any] {
        typealias K = ReaderKeys
        let keys: [String: Any] = [
            "j": "\(K.action(characters: "j", modifiers: [], typing: false, sheet: false).map { "\($0)" } ?? "nil")",
            "k": "\(K.action(characters: "k", modifiers: [], typing: false, sheet: false).map { "\($0)" } ?? "nil")",
            "space": "\(K.action(characters: " ", modifiers: [], typing: false, sheet: false).map { "\($0)" } ?? "nil")",
            "shift_space": "\(K.action(characters: " ", modifiers: .shift, typing: false, sheet: false).map { "\($0)" } ?? "nil")",
            "typing_j": "\(K.action(characters: "j", modifiers: [], typing: true, sheet: false).map { "\($0)" } ?? "nil")",
            "sheet_j": "\(K.action(characters: "j", modifiers: [], typing: false, sheet: true).map { "\($0)" } ?? "nil")",
            "command_j": "\(K.action(characters: "j", modifiers: .command, typing: false, sheet: false).map { "\($0)" } ?? "nil")",
            "button_space": "\(K.action(characters: " ", modifiers: [], typing: false, sheet: false, buttonFocused: true).map { "\($0)" } ?? "nil")",
            "command_equals": "\(K.action(characters: "=", modifiers: .command, typing: true, sheet: false).map { "\($0)" } ?? "nil")",
            "field_editor_typing": K.isTyping(NSTextView()),
        ]
        func act(_ key: String, _ modifiers: NSEvent.ModifierFlags = [], typing: Bool = false, sheet: Bool = false,
                 button: Bool = false) -> String {
            K.action(characters: key, modifiers: modifiers, typing: typing, sheet: sheet, buttonFocused: button)
                .map { "\($0)" } ?? "nil"
        }
        // Triage letters, and every way they must stay out of the way.
        let search = NSSearchField()
        let editor = NSTextView()
        editor.isFieldEditor = true
        let triage: [String: Any] = [
            "n": act("n"), "m": act("m"), "s": act("s"), "o": act("o"), "caps_m": act("M"),
            "button_m": act("m", button: true),
            "typing_n": act("n", typing: true), "typing_m": act("m", typing: true),
            "typing_s": act("s", typing: true), "typing_o": act("o", typing: true),
            "search_field_typing": K.isTyping(search), "search_editor_typing": K.isTyping(editor),
            "sheet_m": act("m", sheet: true), "sheet_n": act("n", sheet: true),
            "shift_m": act("m", .shift), "shift_n": act("n", .shift), "option_s": act("s", .option),
            "control_o": act("o", .control), "command_k": act("k", .command), "command_m": act("m", .command),
            "button_not_typing": !K.isTyping(NSButton()),
        ]
        // New libraries mark on selection. Existing preferences never change.
        let domain = "ai.shadowfetch.wireshadows.test.ui-logic-defaults"
        let store = UserDefaults(suiteName: domain)!
        store.removePersistentDomain(forName: domain)
        let fresh = SettingsStore(defaults: store, values: [:])
        let before = fresh.markOnSelection
        fresh.beginProfile(libraryID: UUID())
        let reopened = SettingsStore(defaults: store, values: store.persistentDomain(forName: domain) ?? [:])
        let recovered = SettingsStore(defaults: store, values: [:])
        recovered.beginProfile(recovered: true)
        let defaultsResult: [String: Bool] = [
            "welcome_off": !before, "fresh_on": fresh.markOnSelection, "fresh_persisted": reopened.markOnSelection,
            "saved_off_kept": !SettingsStore(defaults: store, values: ["setupCompleted": true, "markOnSelection": false])
                .markOnSelection,
            "saved_on_kept": SettingsStore(defaults: store, values: ["setupCompleted": true, "markOnSelection": true])
                .markOnSelection,
            "upgrade_without_key_off": !SettingsStore(defaults: store, values: ["setupCompleted": true, "autoRefresh": true])
                .markOnSelection,
            "recovered_off": !recovered.markOnSelection,
        ]
        store.removePersistentDomain(forName: domain)
        // Page a flipped 1000-pt document in a 300-pt viewport.
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 300))
        final class Flipped: NSView { override var isFlipped: Bool { true } }
        scroll.documentView = Flipped(frame: NSRect(x: 0, y: 0, width: 200, height: 1000))
        var offsets: [Double] = []
        var moved: [Bool] = []
        for up in [false, false, false, false, true] {
            moved.append(K.page(scroll, up: up))
            offsets.append(Double(scroll.contentView.bounds.origin.y))
        }
        let sections: [ReaderSection] = [.today, .following, .saved, .search] + Desk.allCases.map { .desk($0) }
        let roundTrip = sections.allSatisfy { ReaderSection(storageKey: $0.storageKey) == $0 }
        let health = SourceHealthSummary.find("The Dispatch", in: [
            ["source": "Other", "last_state": "success"],
            ["source": "the dispatch", "last_state": "unavailable", "circuit": "open", "failure_streak": 3,
             "last_success": 1_700_000_000, "last_error": "http_503"]
        ])
        let defaults = UserDefaults(suiteName: "ai.shadowfetch.wireshadows.test.ui-logic")!
        defaults.removePersistentDomain(forName: "ai.shadowfetch.wireshadows.test.ui-logic")
        let settings = SettingsStore(defaults: defaults, values: [:])
        var sizes: [Int] = []
        for step in [1, 1, 1, 1, 1, 1, 1, 1, 1, 1, nil, -1, -1, -1, -1, -1, -1, -1] as [Int?] {
            settings.adjustReaderSize(by: step); sizes.append(settings.readerSize)
        }
        let persisted = defaults.integer(forKey: "readerSize")
        defaults.removePersistentDomain(forName: "ai.shadowfetch.wireshadows.test.ui-logic")
        return ["keys": keys, "page_moved": moved, "page_offsets": offsets, "sections_round_trip": roundTrip,
                "unknown_section": ReaderSection(storageKey: "desk.unknown") == nil,
                "health_title": health?.title ?? "", "health_failures": health?.failures ?? -1,
                "health_missing": SourceHealthSummary.find("Nobody", in: [["source": "Somebody"]]) == nil,
                "starter_desks": Desk.starter.map(\.rawValue).sorted(),
                "fresh_default_desks": settings.enabledDesks.map(\.rawValue).sorted(),
                "sizes": sizes, "persisted_size": persisted, "triage_keys": triage, "mark_defaults": defaultsResult]
    }
}
