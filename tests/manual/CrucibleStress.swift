import Foundation
import SQLite3
import Darwin

/// Crucible stress harness. Compiled with the app sources (minus App.swift) by
/// tests/manual/crucible.sh. Synthetic data only; every mode refuses to run
/// unless WIRESHADOWS_HOME points at an isolated scratch folder.
@main struct CrucibleStress {
    static func main() async throws {
        let args = CommandLine.arguments
        guard args.count >= 2 else { usage() }
        guard let home = ProcessInfo.processInfo.environment["WIRESHADOWS_HOME"], !home.isEmpty,
              AppPaths.bundleId.contains(".test."),
              !home.contains("/Library/Application Support") else {
            FileHandle.standardError.write(Data("Set WIRESHADOWS_HOME to a scratch folder.\n".utf8))
            exit(2)
        }
        switch args[1] {
        case "scale": try await Scale.run(args)
        case "concurrent": try await Concurrent.run(args)
        case "feeds": try await HostileFeeds.run(args)
        case "writer": try Writer.run(args)
        case "verify": try Verify.run(args)
        case "corrupt-open": try CorruptOpen.run(args)
        case "endurance": try await Endurance.run(args)
        default: usage()
        }
    }

    static func usage() -> Never {
        FileHandle.standardError.write(Data("""
            usage: CrucibleStress scale <db> <checkpoints,comma> [batch]
                   CrucibleStress concurrent <db> <seconds>
                   CrucibleStress feeds <dir-of-cases>
                   CrucibleStress writer <db> <seed>
                   CrucibleStress verify <db>
                   CrucibleStress corrupt-open <db>
                   CrucibleStress endurance <db> <minutes>

            """.utf8))
        exit(2)
    }
}

// MARK: - Shared helpers

func emit(_ value: [String: Any]) {
    var row = value
    row["t"] = Date().timeIntervalSince1970
    let data = try! JSONSerialization.data(withJSONObject: row, options: [.sortedKeys])
    FileHandle.standardOutput.write(data + Data("\n".utf8))
}

func memory() -> (resident: Double, footprint: Double) {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    guard result == KERN_SUCCESS else { return (0, 0) }
    return (Double(info.resident_size) / 1_048_576, Double(info.phys_footprint) / 1_048_576)
}

func fileMiB(_ path: String) -> Double {
    let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.doubleValue ?? 0
    return size / 1_048_576
}

@discardableResult
func timed<T>(_ work: () throws -> T) rethrows -> (T, Double) {
    // The app runs journal work on detached tasks, whose jobs drain autorelease
    // pools. Do the same here so the harness thread does not accumulate them.
    let start = DispatchTime.now().uptimeNanoseconds
    let value = try autoreleasepool { try work() }
    return (value, Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
}

func percentile(_ values: [Double], _ p: Double) -> Double {
    guard !values.isEmpty else { return 0 }
    let sorted = values.sorted()
    let index = min(sorted.count - 1, max(0, Int((Double(sorted.count - 1) * p).rounded())))
    return sorted[index]
}

struct Rng {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func int(_ upper: Int) -> Int { Int(next() % UInt64(max(1, upper))) }
    mutating func chance(_ p: Double) -> Bool { Double(next() % 1_000_000) / 1_000_000 < p }
}

/// Synthetic reports. Overlap creates exact URL duplicates, tracking-parameter
/// variants and identical titles from other publishers, so the journal's
/// duplicate detection runs on every batch.
enum Synthetic {
    static let desks: [Desk] = [.breaking, .politics, .world, .business, .tech, .ai, .science, .health,
                                .entertainment, .sports]
    static let words = ["harbor", "council", "satellite", "budget", "vaccine", "orbit", "tariff", "election",
                        "glacier", "reactor", "drought", "league", "verdict", "summit", "pipeline", "chip",
                        "model", "storm", "rally", "merger", "festival", "probe", "treaty", "ferry"]

    static func title(_ n: Int) -> String {
        let a = words[n % words.count], b = words[(n / 7) % words.count], c = words[(n / 49) % words.count]
        return "Officials review \(a) \(b) plan after \(c) report number \(n)"
    }

    static func article(_ n: Int, publisher: Int, rng: inout Rng, revision: Int = 0, now: Date) -> Article {
        let desk = desks[n % desks.count]
        let host = "publisher\(publisher).example.org"
        var url = "https://\(host)/news/\(n)"
        if rng.chance(0.15) { url += "?utm_source=feed&utm_medium=rss" }
        let published = now.addingTimeInterval(-Double(rng.int(30 * 86_400)))
        let summary = "Synthetic report \(n) from publisher \(publisher). Revision \(revision). "
            + String(repeating: "Context sentence for search terms. ", count: 1 + n % 4)
        return Article(id: FreshnessStore.articleID(url: url, fallback: ""), desk: desk, title: title(n), url: url,
                       source: "Publisher \(publisher)", published: published, summary: summary, tweet: "",
                       tweetChars: 0, hashtags: [], extra: ["observed_at": now.ISO8601Format()])
    }

    /// One refresh: new stories, duplicates from other publishers and revisions.
    static func batch(start: Int, count: Int, existing: Int, rng: inout Rng, now: Date) -> [Article] {
        var rows: [Article] = []
        for n in start..<(start + count) {
            rows.append(article(n, publisher: n % 40, rng: &rng, now: now))
            if rng.chance(0.2) {
                // Same story, another publisher: grouped by identical title.
                rows.append(article(n, publisher: (n + 1 + rng.int(5)) % 40, rng: &rng, now: now))
            }
        }
        if existing > 0 {
            for _ in 0..<(count / 10) {
                let n = rng.int(existing)
                rows.append(article(n, publisher: n % 40, rng: &rng, revision: 1 + rng.int(9), now: now))
            }
        }
        return rows
    }
}

func readerQuery(_ configure: (inout ReaderQuery) -> Void = { _ in }) -> ReaderQuery {
    var query = ReaderQuery()
    configure(&query)
    return query
}

// MARK: - Scale: growth, query latency, bulk marks and undo at size

enum Scale {
    static func run(_ args: [String]) async throws {
        guard args.count >= 4 else { CrucibleStress.usage() }
        let path = args[2]
        let checkpoints = args[3].split(separator: ",").compactMap { Int($0) }.sorted()
        let batchSize = args.count > 4 ? Int(args[4]) ?? 500 : 500
        let store = StoryStore(path: URL(fileURLWithPath: path))
        var rng = Rng(state: 42)
        let now = Date()
        var produced = 0
        var batchTimes: [Double] = [], batchCPU: [Double] = []
        emit(["phase": "start", "memory": memory().footprint])
        for checkpoint in checkpoints {
            while produced < checkpoint {
                let count = min(batchSize, checkpoint - produced)
                let rows = Synthetic.batch(start: produced, count: count, existing: produced, rng: &rng, now: now)
                // Ingest the way the app does: on a detached task, as NewsEngine.fetchFresh does.
                let began = DispatchTime.now().uptimeNanoseconds
                // Thread CPU time leaves out fsync waits and other processes, so it
                // compares CPU work across builds on a busy machine.
                let cpu = try await Task.detached { () throws -> Double in
                    let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                    _ = try store.ingest(rows)
                    return Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1e6
                }.value
                let ms = Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6
                batchTimes.append(ms)
                batchCPU.append(cpu)
                produced += count
                if batchTimes.count % 20 == 0 {
                    emit(["phase": "ingest", "stories": produced, "batch_ms_p50": percentile(batchTimes.suffix(20), 0.5),
                          "batch_cpu_ms_p50": percentile(batchCPU.suffix(20), 0.5),
                          "batch_ms_max": batchTimes.suffix(20).max() ?? 0, "articles_per_batch": rows.count,
                          "db_mib": fileMiB(path), "wal_mib": fileMiB(path + "-wal"), "footprint_mib": memory().footprint])
                }
            }
            try measure(store, path: path, size: produced, batchTimes: batchTimes, batchCPU: batchCPU)
        }
    }

    static func measure(_ store: StoryStore, path: String, size: Int, batchTimes: [Double], batchCPU: [Double]) throws {
        var result: [String: Any] = ["phase": "checkpoint", "stories_requested": size]
        let stored = try store.withDB(readOnly: true) { db in
            try store.run(db, "SELECT (SELECT count(*) FROM stories),(SELECT count(*) FROM events),(SELECT count(*) FROM members),(SELECT count(*) FROM reader_catalog)")[0]
        }
        result["stories"] = Int(stored[0]); result["events"] = Int(stored[1])
        result["members"] = Int(stored[2]); result["catalog"] = Int(stored[3])
        result["db_mib"] = fileMiB(path); result["wal_mib"] = fileMiB(path + "-wal")
        result["ingest_batch_ms_p50"] = percentile(batchTimes.suffix(40), 0.5)
        result["ingest_batch_ms_p95"] = percentile(batchTimes.suffix(40), 0.95)
        result["ingest_batch_cpu_ms_p50"] = percentile(batchCPU.suffix(40), 0.5)
        result["ingest_batch_cpu_ms_p95"] = percentile(batchCPU.suffix(40), 0.95)
        let cases: [(String, ReaderQuery)] = [
            ("latest", readerQuery()),
            ("unread", readerQuery { $0.unread = true }),
            ("search_rare", readerQuery { $0.text = "report number \(size - 3)" }),
            ("search_common", readerQuery { $0.text = "harbor" }),
            ("search_absent", readerQuery { $0.text = "zzqx absent phrase" }),
            ("desk", readerQuery { $0.desk = .science; $0.sort = .desk }),
            ("source", readerQuery { $0.source = "Publisher 7"; $0.sort = .source }),
            ("saved", readerQuery { $0.saved = true }),
            ("current_700", readerQuery { q in
                q.currentIDs = Set((0..<700).map { FreshnessStore.articleID(url: "https://publisher\($0 % 40).example.org/news/\(size - 1 - $0)", fallback: "") })
            }),
        ]
        var timings: [String: Any] = [:]
        for (name, query) in cases {
            var samples: [Double] = []
            var rows = 0
            for _ in 0..<12 {
                let (page, ms) = try timed { try store.readerPage(query) }
                samples.append(ms); rows = page.items.count
            }
            timings[name] = ["p50": percentile(samples, 0.5), "p95": percentile(samples, 0.95), "rows": rows]
        }
        var countSamples: [Double] = []
        for _ in 0..<12 { countSamples.append(try timed { try store.readerCounts() }.1) }
        timings["counts"] = ["p50": percentile(countSamples, 0.5), "p95": percentile(countSamples, 0.95)]
        let counts = try store.readerCounts()
        // Mark All Read over the whole retained library (the Search view), then
        // the empty Unread view, undo, redo and a final undo.
        let before = memory().footprint
        let (receipt, markMs) = try timed { try store.markRead(matching: ReaderQuery(), throughEvent: counts.latestEvent) }
        let afterMark = memory().footprint
        let (_, emptyUnreadMs) = try timed { try store.readerPage(readerQuery { $0.unread = true }) }
        let (undone, undoMs) = try timed { try store.undoRead(receipt) }
        let (redone, redoMs) = try timed { try store.redoRead(undone) }
        let (undoneAgain, undo2Ms) = try timed { try store.undoRead(redone) }
        // Next unread when the only unread story is the oldest one.
        let all = try store.markRead(matching: ReaderQuery(), throughEvent: counts.latestEvent)
        let oldest = try store.withDB(readOnly: true) { db in
            try store.run(db, "SELECT story_id,revision FROM reader_catalog ORDER BY sort_at ASC,story_id DESC LIMIT 1")[0]
        }
        try store.changeReader(oldest[0], revision: Int(oldest[1])!, .read(false))
        let (location, nextMs) = try timed { try store.nextUnread(ReaderQuery(), after: nil, excluding: nil) }
        _ = try store.undoRead(all)
        result["bulk"] = [
            "marked": receipt.entries.count, "mark_ms": markMs, "empty_unread_page_ms": emptyUnreadMs,
            "undo_restored": undone.entries.count, "undo_ms": undoMs, "redo_marked": redone.entries.count,
            "redo_ms": redoMs, "undo_again_restored": undoneAgain.entries.count, "undo_again_ms": undo2Ms,
            "next_unread_ms": nextMs, "next_unread_pages": location?.pages.count ?? -1,
            "next_unread_found": location?.id == oldest[0],
            "footprint_before_mark": before, "footprint_after_mark": afterMark,
        ]
        result["queries"] = timings
        result["footprint_mib"] = memory().footprint
        result["resident_mib"] = memory().resident
        result["wal_after_mib"] = fileMiB(path + "-wal")
        emit(result)
    }
}

// MARK: - Concurrent refresh while the reader marks, searches and navigates

enum Concurrent {
    final class Tally: @unchecked Sendable {
        private let lock = NSLock()
        private var latencies: [String: [Double]] = [:]
        private var errors: [String: Int] = [:]
        func add(_ name: String, _ ms: Double) { lock.lock(); latencies[name, default: []].append(ms); lock.unlock() }
        func fail(_ name: String) { lock.lock(); errors[name, default: 0] += 1; lock.unlock() }
        func summary() -> [String: Any] {
            lock.lock(); defer { lock.unlock() }
            var out: [String: Any] = [:]
            for (name, values) in latencies {
                out[name] = ["n": values.count, "p50": percentile(values, 0.5), "p95": percentile(values, 0.95),
                             "max": values.max() ?? 0]
            }
            return ["latency": out, "errors": errors]
        }
    }

    static func classify(_ error: Error) -> String {
        switch error {
        case LibraryFailure.conflict: return "conflict"
        case LibraryFailure.missing: return "missing"
        case is CancellationError: return "cancelled"
        default: return "failure:\(error)"
        }
    }

    static func run(_ args: [String]) async throws {
        guard args.count >= 4, let seconds = Double(args[3]) else { CrucibleStress.usage() }
        let path = args[2]
        let store = StoryStore(path: URL(fileURLWithPath: path))
        let tally = Tally()
        let deadline = Date().addingTimeInterval(seconds)
        var seed = Rng(state: 7)
        let base = try store.withDB(readOnly: true) { db in Int(try store.run(db, "SELECT count(*) FROM stories")[0][0]) ?? 0 }
        if base == 0 { _ = try store.ingest(Synthetic.batch(start: 0, count: 2000, existing: 0, rng: &seed, now: Date())) }
        let start = max(base, 2000)
        await withTaskGroup(of: Void.self) { group in
            group.addTask {  // refresh: new reports and revisions
                var rng = Rng(state: 11), next = start * 2
                while Date() < deadline {
                    let rows = Synthetic.batch(start: next, count: 300, existing: next, rng: &rng, now: Date())
                    next += 300
                    do { tally.add("ingest", try timed { try store.ingest(rows) }.1) }
                    catch { tally.fail("ingest:" + classify(error)) }
                    try? await Task.sleep(for: .milliseconds(50))
                }
            }
            group.addTask {  // single marks from the visible page
                var rng = Rng(state: 13)
                while Date() < deadline {
                    do {
                        let page = try store.readerPage(ReaderQuery())
                        guard !page.items.isEmpty else { continue }
                        let item = page.items[rng.int(page.items.count)]
                        let change: ReaderChange = rng.chance(0.2) ? .follow(rng.chance(0.5)) : .read(rng.chance(0.7))
                        tally.add("mark", try timed { try store.changeReader(item.id, revision: item.revision, change) }.1)
                    } catch { tally.fail("mark:" + classify(error)) }
                }
            }
            group.addTask {  // Mark All Read per desk, undo, redo
                var rng = Rng(state: 17)
                while Date() < deadline {
                    do {
                        let counts = try store.readerCounts()
                        let query = readerQuery { $0.desk = Synthetic.desks[rng.int(Synthetic.desks.count)] }
                        let (receipt, ms) = try timed { try store.markRead(matching: query, throughEvent: counts.latestEvent) }
                        tally.add("mark_all", ms)
                        let (undone, undoMs) = try timed { try store.undoRead(receipt) }
                        tally.add("undo", undoMs)
                        if rng.chance(0.5) { tally.add("redo", try timed { try store.redoRead(undone) }.1) }
                    } catch { tally.fail("bulk:" + classify(error)) }
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
            group.addTask {  // search, some cancelled mid-query
                var rng = Rng(state: 19)
                while Date() < deadline {
                    let text = Synthetic.words[rng.int(Synthetic.words.count)]
                    let cancel = rng.chance(0.3)
                    let work = Task.detached { try store.readerPage(readerQuery { $0.text = text; $0.unread = rng.chance(0.5) }) }
                    if cancel { work.cancel() }
                    let began = DispatchTime.now().uptimeNanoseconds
                    switch await work.result {
                    case .success: tally.add("search", Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6)
                    case .failure(let error):
                        let kind = classify(error)
                        if kind == "cancelled" { tally.add("search_cancelled", Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6) }
                        else { tally.fail("search:" + kind) }
                    }
                }
            }
            group.addTask {  // N: next unread, and counts for the sidebar
                while Date() < deadline {
                    do {
                        tally.add("next_unread", try timed { _ = try store.nextUnread(ReaderQuery(), after: nil, excluding: nil) }.1)
                        tally.add("counts", try timed { _ = try store.readerCounts() }.1)
                    } catch { tally.fail("navigate:" + classify(error)) }
                    try? await Task.sleep(for: .milliseconds(20))
                }
            }
        }
        var summary = tally.summary()
        summary["phase"] = "concurrent"
        summary["invariants"] = try Verify.check(store)
        summary["db_mib"] = fileMiB(path)
        summary["wal_mib"] = fileMiB(path + "-wal")
        summary["footprint_mib"] = memory().footprint
        emit(summary)
    }
}

// MARK: - Integrity and invariant checks (used after crashes and concurrency)

enum Verify {
    static func check(_ store: StoryStore) throws -> [String: Any] {
        try store.withDB(readOnly: true) { db in
            func scalar(_ sql: String) throws -> String { try store.run(db, sql).first?.first ?? "" }
            return [
                "integrity": try scalar("PRAGMA integrity_check"),
                "stories": Int(try scalar("SELECT count(*) FROM stories")) ?? -1,
                "catalog_missing": Int(try scalar("""
                    SELECT count(*) FROM stories s WHERE json_type(s.payload,'$.merged_into') IS NULL
                      AND NOT EXISTS (SELECT 1 FROM reader_catalog c WHERE c.story_id=s.id)
                    """)) ?? -1,
                "catalog_orphans": Int(try scalar("SELECT count(*) FROM reader_catalog c WHERE NOT EXISTS (SELECT 1 FROM stories s WHERE s.id=c.story_id)")) ?? -1,
                "catalog_revision_mismatch": Int(try scalar("""
                    SELECT count(*) FROM reader_catalog c JOIN stories s ON s.id=c.story_id
                     WHERE c.revision<>coalesce(json_extract(s.payload,'$.revision'),1)
                    """)) ?? -1,
                "event_missing": Int(try scalar("""
                    SELECT count(*) FROM stories s WHERE json_extract(s.payload,'$.event_seq') IS NOT NULL
                      AND NOT EXISTS (SELECT 1 FROM events e WHERE e.seq=json_extract(s.payload,'$.event_seq'))
                    """)) ?? -1,
                "member_orphans": Int(try scalar("SELECT count(*) FROM members m WHERE NOT EXISTS (SELECT 1 FROM stories s WHERE s.id=m.story_id)")) ?? -1,
                "read_ahead": Int(try scalar("SELECT count(*) FROM reader_story_state r JOIN reader_catalog c USING(story_id) WHERE r.read_revision>c.revision")) ?? -1,
                "empty_state_rows": Int(try scalar("SELECT count(*) FROM reader_story_state WHERE read_at IS NULL AND followed_at IS NULL")) ?? -1,
            ]
        }
    }

    static func run(_ args: [String]) throws {
        guard args.count >= 3 else { CrucibleStress.usage() }
        var result = try check(StoryStore(path: URL(fileURLWithPath: args[2])))
        result["phase"] = "verify"
        emit(result)
    }
}

// MARK: - Writer that is killed mid-transaction by the driver

enum Writer {
    static func run(_ args: [String]) throws {
        guard args.count >= 4, let seedValue = UInt64(args[3]) else { CrucibleStress.usage() }
        let store = StoryStore(path: URL(fileURLWithPath: args[2]))
        var rng = Rng(state: seedValue)
        var next = 10_000 + Int(seedValue % 1000) * 10_000
        let existing = try store.withDB(readOnly: true) { db in Int(try store.run(db, "SELECT count(*) FROM stories")[0][0]) ?? 0 }
        print("ready", existing); fflush(stdout)
        while true {
            switch rng.int(4) {
            case 0, 1:
                _ = try store.ingest(Synthetic.batch(start: next, count: 200, existing: max(1, existing), rng: &rng, now: Date()))
                next += 200
            case 2:
                let receipt = try store.markRead(matching: readerQuery { $0.desk = Synthetic.desks[rng.int(10)] })
                if rng.chance(0.5) { _ = try store.undoRead(receipt) }
            default:
                let page = try store.readerPage(ReaderQuery())
                for item in page.items.prefix(10) {
                    try? store.changeReader(item.id, revision: item.revision, .follow(rng.chance(0.5)))
                }
            }
        }
    }
}

// MARK: - Open a damaged journal through the app's own paths

enum CorruptOpen {
    static func run(_ args: [String]) throws {
        guard args.count >= 3 else { CrucibleStress.usage() }
        let store = StoryStore(path: URL(fileURLWithPath: args[2]))
        var outcome: [String: Any] = ["phase": "corrupt-open"]
        func attempt(_ name: String, _ work: () throws -> Any) {
            do { outcome[name] = "ok:\(try work())" } catch { outcome[name] = "error:\(error)" }
        }
        attempt("counts") { try store.readerCounts().latestEvent ?? -1 }
        attempt("page") { try store.readerPage(ReaderQuery()).items.count }
        attempt("search") { try store.readerPage(readerQuery { $0.text = "harbor" }).items.count }
        attempt("storage") { try store.storageStatus()["stories"] ?? -1 }
        attempt("preflight") { try store.storagePreflight(); return "ready" }
        var rng = Rng(state: 3)
        attempt("ingest") { try store.ingest(Synthetic.batch(start: 900_000, count: 20, existing: 0, rng: &rng, now: Date())).count }
        attempt("mark_all") { try store.markRead(matching: ReaderQuery()).entries.count }
        emit(outcome)
    }
}

// MARK: - Hostile feed documents through the real parser and collector

enum HostileFeeds {
    static func run(_ args: [String]) async throws {
        guard args.count >= 3 else { CrucibleStress.usage() }
        let folder = URL(fileURLWithPath: args[2])
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        let store = FreshnessStore(path: URL(fileURLWithPath: ProcessInfo.processInfo.environment["WIRESHADOWS_HOME"]!)
            .appendingPathComponent("seen.sqlite"))
        for name in names where !name.hasPrefix(".") {
            let data = try Data(contentsOf: folder.appendingPathComponent(name))
            for strict in [false, true] {
                let before = memory().footprint
                let start = DispatchTime.now().uptimeNanoseconds
                var outcome: [String: Any] = ["phase": "feed", "case": name, "strict": strict, "bytes": data.count]
                do {
                    let items = try RSSParser.parseChecked(data: data, strict: strict)
                    outcome["items"] = items.count
                    outcome["max_title"] = items.map(\.title.unicodeScalars.count).max() ?? 0
                    outcome["max_summary"] = items.map(\.summary.unicodeScalars.count).max() ?? 0
                    outcome["max_link"] = items.map(\.link.utf8.count).max() ?? 0
                    outcome["unsafe_links"] = items.filter { ArticleURL.validated($0.link) == nil && !$0.link.isEmpty }.count
                    outcome["entity_text"] = items.contains { $0.title.contains("lol") || $0.summary.contains("lol") || $0.title.contains("SECRET") || $0.summary.contains("SECRET") }
                } catch { outcome["error"] = "\(error)" }
                outcome["ms"] = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
                outcome["footprint_delta_mib"] = memory().footprint - before
                // The collector applies link, date and lookback rules before ingestion.
                let feed = FeedSource(url: "https://feeds.example.org/" + name, label: "Hostile " + name, userAdded: strict)
                let request: RSSClient.Request = { _, _, _ in ConditionalResponse(notModified: false, data: data, etag: nil, lastModified: nil) }
                let result = await RSSClient.fetch(desk: .world, lookbackHours: 24 * 365 * 30, maxItems: 50, store: store,
                                                   feeds: [feed], preview: true, request: request)
                outcome["collected"] = result.articles.count
                outcome["collected_links_safe"] = result.articles.allSatisfy { ArticleURL.validated($0.url) != nil }
                outcome["future_dated"] = result.articles.filter { ($0.published ?? .distantPast) > Date().addingTimeInterval(300) }.count
                outcome["source_state"] = result.sourceChecks.first?.state ?? ""
                emit(outcome)
            }
        }
    }
}

// MARK: - Endurance: the primary workload in a loop, sampling memory

enum Endurance {
    static func run(_ args: [String]) async throws {
        guard args.count >= 4, let minutes = Double(args[3]) else { CrucibleStress.usage() }
        let path = args[2]
        let store = StoryStore(path: URL(fileURLWithPath: path))
        let home = URL(fileURLWithPath: ProcessInfo.processInfo.environment["WIRESHADOWS_HOME"]!)
        let freshness = FreshnessStore(path: home.appendingPathComponent("seen.sqlite"))
        let deadline = Date().addingTimeInterval(minutes * 60)
        var rng = Rng(state: 99)
        var cycle = 0, produced = 0
        var lastSample = Date.distantPast
        var ingestMs: [Double] = [], pageMs: [Double] = [], searchMs: [Double] = [], markMs: [Double] = []
        let feedCount = 24
        while Date() < deadline {
            cycle += 1
            // A refresh: parse synthetic feeds (some hostile, some 304) through the collector.
            let start = produced
            let feeds = (0..<feedCount).map { FeedSource(url: "https://publisher\($0).example.org/feed.xml", label: "Publisher \($0)") }
            let request: RSSClient.Request = { feed, etag, _ in
                let index = Int(feed.url.dropFirst("https://publisher".count).prefix { $0.isNumber }) ?? 0
                if etag != nil && index % 5 == 0 { return ConditionalResponse(notModified: true, data: Data(), etag: etag, lastModified: nil) }
                if index == 13 { throw URLError(.timedOut) }
                if index == 17 { return ConditionalResponse(notModified: false, data: Data("<!DOCTYPE x [<!ENTITY a \"b\">]><rss/>".utf8), etag: nil, lastModified: nil) }
                return ConditionalResponse(notModified: false, data: FeedDocuments.rss(publisher: index, first: start + index * 3, count: 30),
                                           etag: "\"c\(start)\"", lastModified: nil)
            }
            var articles: [Article] = []
            var caches: [FeedCacheUpdate] = []
            for desk in [Desk.world, .tech, .science] {
                let result = await RSSClient.fetch(desk: desk, lookbackHours: 24 * 40, maxItems: 50, store: freshness,
                                                   feeds: feeds.filter { (Int($0.url.dropFirst("https://publisher".count).prefix { $0.isNumber }) ?? 0) % 3 == Synthetic.desks.firstIndex(of: desk)! % 3 },
                                                   request: request)
                articles += result.articles
                caches += result.cacheUpdates
            }
            produced += 120
            do {
                let (_, ms) = try timed { try store.ingest(articles) }
                ingestMs.append(ms)
                for update in caches {
                    freshness.saveFeedCache(update.url, etag: update.etag, lastModified: update.lastModified, body: update.body, observedAt: update.observedAt)
                }
                freshness.markBatch(articles.map { (id: $0.id, url: $0.url, title: $0.title, desk: $0.desk.rawValue) })
                // The reader: pages, a search, single marks, Mark All and undo.
                pageMs.append(try timed { _ = try store.readerPage(ReaderQuery()) }.1)
                searchMs.append(try timed { _ = try store.readerPage(readerQuery { $0.text = Synthetic.words[rng.int(24)] }) }.1)
                let page = try store.readerPage(readerQuery { $0.unread = true })
                for item in page.items.prefix(5) { try? store.changeReader(item.id, revision: item.revision, .read(true)) }
                let counts = try store.readerCounts()
                let (receipt, ms2) = try timed { try store.markRead(matching: readerQuery { $0.desk = .tech }, throughEvent: counts.latestEvent) }
                markMs.append(ms2)
                if cycle % 2 == 0 { _ = try store.undoRead(receipt) }
                _ = try store.nextUnread(ReaderQuery(), after: nil, excluding: nil)
            } catch { emit(["phase": "endurance-error", "cycle": cycle, "error": "\(error)"]) }
            if Date().timeIntervalSince(lastSample) >= 30 {
                lastSample = Date()
                let mem = memory()
                var usage = rusage()
                getrusage(RUSAGE_SELF, &usage)
                let cpu = Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
                emit(["phase": "endurance", "cycle": cycle, "resident_mib": mem.resident, "footprint_mib": mem.footprint,
                      "cpu_s": cpu, "db_mib": fileMiB(path), "wal_mib": fileMiB(path + "-wal"),
                      "seen_mib": fileMiB(home.appendingPathComponent("seen.sqlite").path),
                      "ingest_p50": percentile(ingestMs.suffix(50), 0.5), "page_p50": percentile(pageMs.suffix(50), 0.5),
                      "search_p50": percentile(searchMs.suffix(50), 0.5), "mark_all_p50": percentile(markMs.suffix(50), 0.5)])
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
        var final = try Verify.check(store)
        final["phase"] = "endurance-final"
        final["cycles"] = cycle
        emit(final)
    }
}

enum FeedDocuments {
    static func rss(publisher: Int, first: Int, count: Int) -> Data {
        var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><rss version=\"2.0\"><channel><title>Publisher \(publisher)</title>"
        let now = Date()
        for n in first..<(first + count) {
            let date = now.addingTimeInterval(-Double((n * 37) % 86_400))
            let stamp = date.formatted(.dateTime.locale(Locale(identifier: "en_US_POSIX")))
            _ = stamp
            let rfc = DateFormatter()
            rfc.locale = Locale(identifier: "en_US_POSIX"); rfc.timeZone = TimeZone(secondsFromGMT: 0)
            rfc.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
            xml += "<item><title>\(Synthetic.title(n))</title><link>https://publisher\(publisher).example.org/news/\(n)?utm_source=rss</link>"
            xml += "<description>&lt;p&gt;Report \(n) &amp; context&lt;/p&gt;&lt;script&gt;alert(1)&lt;/script&gt;</description>"
            xml += "<pubDate>\(rfc.string(from: date))</pubDate></item>"
        }
        return Data((xml + "</channel></rss>").utf8)
    }
}
