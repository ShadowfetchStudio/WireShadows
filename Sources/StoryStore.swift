import Foundation
import SQLite3

// This list lives for just one SQLite transaction. Maintain the exact 500
// most recent rows (including ineligible rows) as the batch updates stories.
// With a cold feed, decoding every candidate payload per article is quadratic.
private struct RecentTitles {
    struct Entry {
        let id: String
        let time: Double
        let title: FreshnessStore.TitleSignature?
    }
    static let special: Set<String> = ["weather", "markets", "polymarket"]
    var rows: [Entry] = []
    var loaded = false

    mutating func match(_ article: Article, at now: Double, store: StoryStore,
                        db: OpaquePointer) throws -> [String: Any]? {
        guard !Self.special.contains(article.desk.rawValue), let title = FreshnessStore.TitleSignature(article.title)
        else { return nil }
        if !loaded {
            rows = try store.run(db, """
                SELECT id,printf('%!.17g',updated),json_extract(payload,'$.title'),json_extract(payload,'$.desk'),
                       json_extract(payload,'$.grouping_locked'),json_type(payload,'$.merged_into')
                FROM stories WHERE updated>=? ORDER BY updated DESC, rowid DESC LIMIT 500
                """, [String(now - 48 * 3600)]).map { row in
                    let eligible = row[4] != "1" && row[5].isEmpty && !Self.special.contains(row[3])
                    return Entry(id: row[0], time: Double(row[1]) ?? 0,
                                 title: eligible ? FreshnessStore.TitleSignature(row[2]) : nil)
                }
            loaded = true
        }
        guard let hit = rows.first(where: { $0.title == title }),
              let payload = try store.run(db, "SELECT payload FROM stories WHERE id=?", [hit.id]).first?.first
        else { return nil }
        return try store.decode(payload)
    }

    mutating func replaced(_ story: [String: Any], id: String, at now: Double) {
        guard loaded else { return }
        let eligible = story["grouping_locked"] as? Bool != true && story["merged_into"] == nil
            && !Self.special.contains(story["desk"] as? String ?? "")
        let signature = eligible ? FreshnessStore.TitleSignature(story["title"] as? String ?? "") : nil
        rows.removeAll { $0.id == id }
        // INSERT OR REPLACE assigns the highest rowid for ties in this batch.
        let position = rows.firstIndex { $0.time <= now } ?? rows.endIndex
        rows.insert(Entry(id: id, time: now, title: signature), at: position)
        if rows.count > 500 { rows.removeLast() }
    }
}

/// Durable revisions. Delivery is at-least-once, with a separate acknowledgement per consumer.
final class StoryStore: @unchecked Sendable {
    let path: URL
    private let lock = NSLock()
    private var initialized = false
    init(path: URL) { self.path = path }
    /// `damaged` means SQLite found corrupt pages or a file that isn't a database.
    enum Failure: Error { case database, damaged, invalidConsumer, invalidLimit, invalidAcknowledgement }
    /// Device and inode of a journal file that reported damage.
    private var damagedFile: [UInt64]?

    static let damagedAdvice = "The library file is damaged. WireShadows stopped saving changes to it. Quit, then restore a verified backup (Help → Backups)."
    /// The reader's message for a journal error: damage gets its own advice.
    static func advice(for error: Error, otherwise fallback: String) -> String {
        (error as? Failure) == .damaged ? damagedAdvice : fallback
    }

    /// `derived` writes only rebuildable data, such as search entries. Its
    /// commit is still atomic but skips the per-commit sync, so a power loss
    /// can only undo the rebuild, never mix it with evidence.
    func withDB<T>(readOnly: Bool = false, derived: Bool = false, _ work: (OpaquePointer) throws -> T) throws -> T {
        lock.lock(); defer { lock.unlock() }
        // Once SQLite reports damage, stop writing to that file so later edits and
        // refreshes can't spread it. Reads still try. Replacing the file clears this.
        if !readOnly { try refuseDamagedWrites() }
        do { return try transaction(readOnly: readOnly, derived: derived, work) }
        catch Failure.damaged { damagedFile = fileIdentity(); throw Failure.damaged }
    }

    /// Runs `body` with one idle reader attached to the library. The last
    /// connection to close checkpoints and resets the whole write-ahead log,
    /// so a run of short transactions would otherwise sync the file after each
    /// one. SQLite's own automatic checkpoints still run while this is held.
    /// This only saves work: if the reader can't attach, `body` runs without it
    /// and `withDB` reports any problem with the file.
    func keepingLogOpen<T>(_ body: () throws -> T) rethrows -> T {
        var handle: OpaquePointer?
        let opened = sqlite3_open_v2(path.path, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOFOLLOW, nil)
        defer { if let handle { sqlite3_close(handle) } }
        if opened == SQLITE_OK, let db = handle {
            sqlite3_busy_timeout(db, 5000)
            // A completed read attaches the connection to the log.
            _ = try? run(db, "PRAGMA trusted_schema=OFF")
            _ = try? run(db, "SELECT 1 FROM sqlite_master LIMIT 1")
        }
        return try body()
    }

    /// Fails with `damaged` while writes to the current file are stopped.
    func requireWritable() throws {
        lock.lock(); defer { lock.unlock() }
        try refuseDamagedWrites()
    }

    private func refuseDamagedWrites() throws {
        guard let damagedFile else { return }
        if damagedFile == fileIdentity() { throw Failure.damaged }
        self.damagedFile = nil
    }

    private func fileIdentity() -> [UInt64]? {
        var info = stat()
        guard lstat(path.path, &info) == 0 else { return nil }
        return [UInt64(bitPattern: Int64(info.st_dev)), info.st_ino]
    }

    private static func failure(_ code: Int32) -> Failure {
        [SQLITE_CORRUPT, SQLITE_NOTADB].contains(code & 0xff) ? .damaged : .database
    }

    private func transaction<T>(readOnly: Bool, derived: Bool = false, _ work: (OpaquePointer) throws -> T) throws -> T {
        if readOnly { try Task.checkCancellation() }
        if !FileManager.default.fileExists(atPath: path.path) { initialized = false }
        do { try AppPaths.prepareDatabase(path) } catch { throw Failure.database }
        var handle: OpaquePointer?
        guard sqlite3_open(path.path, &handle) == SQLITE_OK, let db = handle else {
            if let handle { sqlite3_close(handle) }; throw Failure.database
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 5000)
        try run(db, "PRAGMA trusted_schema=OFF")
        if !initialized {
            try run(db, "PRAGMA journal_mode=WAL")
            for sql in [
                "CREATE TABLE IF NOT EXISTS stories(id TEXT PRIMARY KEY, payload TEXT NOT NULL, updated REAL NOT NULL)",
                "CREATE INDEX IF NOT EXISTS stories_updated ON stories(updated)",
                "CREATE TABLE IF NOT EXISTS members(url TEXT PRIMARY KEY, story_id TEXT NOT NULL)",
                "CREATE TABLE IF NOT EXISTS events(seq INTEGER PRIMARY KEY AUTOINCREMENT, story_id TEXT NOT NULL, payload TEXT NOT NULL)",
                "CREATE TABLE IF NOT EXISTS consumers(name TEXT PRIMARY KEY, cursor INTEGER NOT NULL DEFAULT 0, offered INTEGER NOT NULL DEFAULT 0)",
                "CREATE INDEX IF NOT EXISTS events_story_seq ON events(story_id,seq)",
                "CREATE TABLE IF NOT EXISTS identity_aliases(alias TEXT PRIMARY KEY, story_id TEXT NOT NULL)",
                "CREATE TABLE IF NOT EXISTS migrations(name TEXT PRIMARY KEY)",
                "CREATE TABLE IF NOT EXISTS editorial(story_id TEXT PRIMARY KEY,payload TEXT NOT NULL)",
                "CREATE TABLE IF NOT EXISTS library_preferences(kind TEXT NOT NULL,name TEXT NOT NULL,payload TEXT NOT NULL,PRIMARY KEY(kind,name))"
            ] { try run(db, sql) }
            try run(db, ConsumerSchema.sql)
            try run(db, RetentionSchema.sql)
            for sql in AlertSchema.sql { try run(db, sql) }
            try run(db, "CREATE TABLE IF NOT EXISTS group_repairs(id TEXT PRIMARY KEY,request TEXT NOT NULL,result TEXT NOT NULL,created REAL NOT NULL)")
            try run(db, "BEGIN IMMEDIATE")
            do {
                if try run(db, "SELECT 1 FROM migrations WHERE name='canonical-v2'").isEmpty {
                    for row in try run(db, "SELECT url,story_id FROM members ORDER BY url") {
                        let normalized = CanonicalURL.fingerprint(row[0])
                        try run(db, "INSERT OR IGNORE INTO members VALUES (?,?)", [normalized, row[1]])
                        try run(db, "INSERT OR IGNORE INTO identity_aliases VALUES (?,?)", [FreshnessStore.articleID(url: normalized, fallback: ""), row[1]])
                    }
                    try run(db, "INSERT INTO migrations VALUES ('canonical-v2')")
                }
                try migrateReader(db)
                try run(db, "COMMIT")
                initialized = true
            } catch { _ = try? run(db, "ROLLBACK"); throw error }
        }
        // An obsolete search must yield the shared store to the next reader or writer.
        // Only install this hook after migrations, and never interrupt a write.
        if readOnly {
            try Task.checkCancellation()
            sqlite3_progress_handler(db, 1000, { _ in Task.isCancelled ? 1 : 0 }, nil)
        }
        if derived { try run(db, "PRAGMA synchronous=NORMAL") }
        try run(db, readOnly ? "BEGIN DEFERRED" : "BEGIN IMMEDIATE")
        do {
            let value = try work(db)
            try run(db, "COMMIT")
            return value
        } catch { _ = try? run(db, "ROLLBACK"); throw error }
    }

    @discardableResult func run(_ db: OpaquePointer, _ sql: String, _ values: [String] = []) throws -> [[String]] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw Self.failure(sqlite3_errcode(db)) }
        defer { sqlite3_finalize(stmt) }
        for (i, value) in values.enumerated() {
            // Bind the full UTF-8 length: an embedded NUL must not truncate an ID or query.
            guard let length = Int32(exactly: value.utf8.count),
                  sqlite3_bind_text(stmt, Int32(i+1), value, length,
                                    unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK
            else { throw Failure.database }
        }
        var rows: [[String]] = []
        while true {
            let status = sqlite3_step(stmt)
            if status == SQLITE_DONE { return rows }
            if status == SQLITE_INTERRUPT && Task.isCancelled { throw CancellationError() }
            guard status == SQLITE_ROW else { throw Self.failure(status) }
            rows.append(try (0..<sqlite3_column_count(stmt)).map { index in
                if sqlite3_column_type(stmt, index) == SQLITE_NULL { return "" }
                guard let bytes = sqlite3_column_text(stmt, index) else { throw Failure.database }
                let count = Int(sqlite3_column_bytes(stmt, index))
                guard let value = String(bytes: UnsafeBufferPointer(start: bytes, count: count), encoding: .utf8)
                else { throw Failure.database }
                return value
            })
        }
    }
    func encode(_ value: Any) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
    }
    func decode(_ text: String) throws -> [String: Any] {
        guard let value = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { throw Failure.database }
        return value
    }
    private let contextFields = ["location", "locationName", "threat", "tickers", "linkVerified", "credibilityUnassessed"]

    private func editorialChanged(_ sources: [[String: Any]], _ previous: [[String: Any]]) throws -> Bool {
        let selected: ([[String: Any]]) -> [[String]] = { rows in rows.map { row in ["url", "title", "summary"].map { row[$0] as? String ?? "" } } }
        if selected(sources) != selected(previous) { return true }
        for source in sources {
            let prior = previous.first { $0["url"] as? String == source["url"] as? String }
            let before = prior?["observations"] as? [String: [String: Any]] ?? [:]
            let after = source["observations"] as? [String: [String: Any]] ?? [:]
            for provider in Set(before.keys).intersection(after.keys) {
                if ["title", "summary"].contains(where: { before[provider]?[$0] as? String != after[provider]?[$0] as? String }) { return true }
            }
        }
        return false
    }
    private func contextKey(_ story: [String: Any]) throws -> String {
        let sources = story["sources"] as? [[String: Any]] ?? []
        return try encode(["desks": story["desks"] ?? [story["desk"] ?? ""], "sources": sources.map { source -> [String: Any] in
            let metadata = source["metadata"] as? [String: Any] ?? [:]
            return ["url": source["url"] ?? "", "providers": source["providers"] ?? [],
                "context": Dictionary(uniqueKeysWithValues: contextFields.map { ($0, metadata[$0] ?? NSNull()) })]
        }])
    }
    func disagree(_ sources: [[String: Any]]) -> Bool {
        let negative: Set<String> = ["not", "never", "no", "cancel", "cancels", "cancelled", "canceled", "denies", "rejected"]
        for source in sources {
            let observations = source["observations"] as? [String: [String: Any]] ?? [:]
            let titles = Set(observations.values.map { ($0["title"] as? String ?? "").lowercased().trimmingCharacters(in: .whitespacesAndNewlines) })
            if titles.count > 1 { return true }
        }
        let titles = sources.map { $0["title"] as? String ?? "" }
        for i in titles.indices {
            for j in titles.indices where j > i {
                let a = Set(titles[i].lowercased().split(separator: " ").map(String.init))
                let b = Set(titles[j].lowercased().split(separator: " ").map(String.init))
                if a.isDisjoint(with: negative) != b.isDisjoint(with: negative) &&
                    FreshnessStore.isNearDuplicateTitle(FreshnessStore.titleTokens(titles[i]), FreshnessStore.titleTokens(titles[j]), threshold: 0.5) { return true }
            }
        }
        return false
    }

    func ingest(_ articles: [Article]) throws -> [Article] {
        guard articles.allSatisfy({ ArticleURL.validated($0.url) != nil }) else { throw URLError(.unsupportedURL) }
        var unique: [String: (article: Article, url: String, wire: [String: Any])] = [:]
        var desksByURL: [String: Set<String>] = [:]
        for article in articles {
            let url = CanonicalURL.fingerprint(article.url)
            desksByURL[url, default: []].insert(article.desk.rawValue)
            let wire = article.wire
            let provider = (wire["extra"] as? [String: Any])?["provider"] as? String ?? "direct"
            let key = provider + "\n" + url
            if let old = unique[key]?.article {
                let a = [article.title, article.summary, article.source, article.desk.rawValue]
                let b = [old.title, old.summary, old.source, old.desk.rawValue]
                if article.summary.count < old.summary.count ||
                    (article.summary.count == old.summary.count && !b.lexicographicallyPrecedes(a)) { continue }
            }
            unique[key] = (article, url, wire)
        }
        let prepared = unique.keys.sorted().map { unique[$0]! }
        return try withDB { db in
            try storageGuard(db)
            var baseline: [String: [String: Any]] = [:]
            var current: [String: [String: Any]] = [:]
            var touched = Set<String>()
            var recent = RecentTitles()
            let now = Date(), stamp = DateStamp.stamp(now)
            for item in prepared {
                let article = item.article, input = item.wire, url = item.url
                let row = try run(db, "SELECT s.payload FROM members m JOIN stories s ON s.id=m.story_id WHERE m.url=?", [url]).first
                var old = try row.map { try decode($0[0]) }
                if old == nil { old = try recent.match(article, at: now.timeIntervalSince1970, store: self, db: db) }
                let id = old?["id"] as? String ?? article.id
                if !touched.contains(id) { baseline[id] = old; touched.insert(id) }
                let original = baseline[id]
                let version = (original?["observation_version"] as? Int ?? original?["revision"] as? Int ?? 0) + 1
                var sources: [String: [String: Any]] = [:]
                for var source in old?["sources"] as? [[String: Any]] ?? [] {
                    if let u = source["url"] as? String {
                        let normalized = CanonicalURL.fingerprint(u)
                        source["url"] = normalized; sources[normalized] = source
                    }
                }
                let prior = sources[url] ?? [:]
                var observations = prior["observations"] as? [String: [String: Any]] ?? [:]
                if observations.isEmpty && !prior.isEmpty {
                    for name in prior["providers"] as? [String] ?? ["direct"] {
                        var imported = Dictionary(uniqueKeysWithValues: ["title", "summary", "source", "published"].map { ($0, prior[$0] ?? "") })
                        imported["changed_version"] = 0; imported["legacy_imported"] = true
                        observations[name] = imported
                    }
                }
                let extra = input["extra"] as? [String: Any] ?? [:]
                let provider = extra["provider"] as? String ?? "direct"
                var observation = Dictionary(uniqueKeysWithValues: ["title", "summary", "source", "published"].map { ($0, input[$0] ?? "") })
                let before = observations[provider]
                let editorialChange = before == nil || ["title", "summary"].contains { before?[$0] as? String != observation[$0] as? String }
                observation["metadata"] = extra["metadata"] ?? [:]
                observation["last_seen"] = stamp
                observation["changed_at"] = editorialChange ? stamp : before?["changed_at"] ?? stamp
                observation["changed_version"] = editorialChange ? version : before?["changed_version"] ?? 0
                observations[provider] = observation
                let winner = observations.keys.sorted { a, b in
                    // A user-added feed can repeat an existing canonical link.
                    // Preserve its evidence without replacing curated attribution.
                    if a.hasPrefix("feed.") != b.hasPrefix("feed.") { return b.hasPrefix("feed.") }
                    let av = observations[a]?["changed_version"] as? Int ?? 0, bv = observations[b]?["changed_version"] as? Int ?? 0
                    if av != bv { return av > bv }
                    if (a == "direct") != (b == "direct") { return a == "direct" }
                    return a > b
                }.first!
                let chosen = observations[winner]!
                let summary = observations.keys.sorted().compactMap { name -> String? in
                    if name != winner && name.hasPrefix("feed.") { return nil }
                    let o = observations[name]!
                    return o["title"] as? String == chosen["title"] as? String ? o["summary"] as? String : nil
                }.max { $0.count < $1.count } ?? ""
                let wmMetadata = observations["worldmonitor"]?["metadata"] as? [String: Any] ?? [:]
                let ownMetadata = chosen["metadata"] as? [String: Any] ?? [:]
                var source = chosen
                source["url"] = url; source["summary"] = summary
                source["providers"] = observations.keys.sorted(); source["selected_provider"] = winner
                source["observations"] = observations
                source["metadata"] = !wmMetadata.isEmpty ? wmMetadata : !ownMetadata.isEmpty ? ownMetadata : prior["metadata"] ?? [:]
                sources[url] = source
                var story = old ?? input
                story.removeValue(forKey: "extra")
                story["id"] = id; story["story_id"] = id
                story["url"] = CanonicalURL.fingerprint(story["url"] as? String ?? url)
                story["grouping_policy"] = story["grouping_policy"] ?? (old == nil ? "equivalent-wording-v1" : "legacy-title-overlap")
                story["sources"] = sources.keys.sorted().compactMap { sources[$0] }
                story["observation_version"] = version
                story["desks"] = Set(story["desks"] as? [String] ?? [story["desk"] as? String ?? article.desk.rawValue]).union(desksByURL[url] ?? []).sorted()
                let main = sources[story["url"] as? String ?? ""] ?? source
                for field in ["title", "summary", "source", "published"] { story[field] = main[field] ?? story[field] }
                let (tweet, chars) = Hashtagger.tweet(title: story["title"] as? String ?? "", url: story["url"] as? String ?? url, tags: story["hashtags"] as? [String] ?? [])
                story["tweet"] = tweet; story["tweet_chars"] = chars
                story["first_seen"] = old?["first_seen"] ?? extra["observed_at"] ?? stamp
                let disagreement = disagree(story["sources"] as? [[String: Any]] ?? [])
                story["disagreement"] = disagreement
                story["review_note"] = disagreement ? "Reports differ; review source observations before use." : ""
                try run(db, "INSERT OR REPLACE INTO stories VALUES (?,?,?)", [id, try encode(story), String(now.timeIntervalSince1970)])
                recent.replaced(story, id: id, at: now.timeIntervalSince1970)
                try run(db, "INSERT OR REPLACE INTO members VALUES (?,?)", [url, id])
                try run(db, "INSERT OR IGNORE INTO identity_aliases VALUES (?,?)", [article.id, id])
                current[id] = story
            }
            var changed: [Article] = []
            for id in current.keys.sorted() {
                var story = current[id]!
                let original = baseline[id]
                let editorial = try original == nil || editorialChanged(story["sources"] as? [[String: Any]] ?? [], original?["sources"] as? [[String: Any]] ?? [])
                let enrichment = try original != nil && contextKey(story) != contextKey(original!)
                if editorial || enrichment {
                    story["revision"] = (original?["revision"] as? Int ?? 0) + 1
                    story["change"] = original == nil ? "new" : editorial ? "updated" : "enriched"
                    story["updated_at"] = stamp
                    story["changed_fields"] = try ["title", "summary", "sources", "desks", "disagreement"].filter { try encode([original?[$0] ?? NSNull()]) != encode([story[$0] ?? NSNull()]) }
                    try run(db, "INSERT INTO events(story_id,payload) VALUES (?,?)", [id, try encode(story)])
                    story["event_seq"] = Int(sqlite3_last_insert_rowid(db))
                    changed.append(try Article.fromWire(story))
                }
                try run(db, "INSERT OR REPLACE INTO stories VALUES (?,?,?)", [id, try encode(story), String(now.timeIntervalSince1970)])
                try indexReader(db, story: story, fallback: now.timeIntervalSince1970)
            }
            try recordAlerts(db, storyIDs: changed.map(\.id))
            return changed
        }
    }

    func story(_ id: String) throws -> [String: Any]? {
        try withDB(readOnly: true) { db in try run(db, "SELECT payload FROM stories WHERE id=COALESCE((SELECT id FROM stories WHERE id=?),(SELECT story_id FROM identity_aliases WHERE alias=?))", [id, id]).first.map { try decode($0[0]) } }
    }
    func revisions(_ id: String, limit: Int = 50) throws -> [[String: Any]] {
        try revisionPage(id, limit: limit).rows
    }

    // One predecessor beyond the displayed page keeps the boundary diff exact.
    // A sequence cursor remains stable when another fetch appends a revision.
    func revisionPage(_ id: String, before: Int = .max, limit: Int = 25) throws
        -> (rows: [[String: Any]], earlier: Int?) {
        guard (1...100).contains(limit) else { throw Failure.invalidLimit }
        return try withDB(readOnly: true) { db in
            let rows = try run(db, """
                SELECT seq,payload FROM events WHERE story_id=COALESCE(
                  (SELECT id FROM stories WHERE id=?),(SELECT story_id FROM identity_aliases WHERE alias=?))
                  AND seq<? ORDER BY seq DESC LIMIT ?
                """, [id, id, String(before), String(limit + 1)]).reversed()
            var previous: [String: Any] = [:], result: [[String: Any]] = []
            for row in rows {
                let story = try decode(row[1])
                var diff: [String: Any] = [:]
                for field in ["title", "summary", "sources", "desks", "disagreement"] {
                    if try encode([previous[field] ?? NSNull()]) != encode([story[field] ?? NSNull()]) {
                        diff[field] = ["before": previous[field] ?? NSNull(), "after": story[field] ?? NSNull()]
                    }
                }
                let gap = (story["revision"] as? Int ?? 0) > (previous["revision"] as? Int ?? 0) + 1
                result.append(["seq": Int(row[0]) ?? 0, "story": story, "diff": gap ? [:] : diff,
                               "history_gap_before": gap])
                previous = story
            }
            let page = Array(result.suffix(limit))
            return (page, result.count > limit ? page.first?["seq"] as? Int : nil)
        }
    }
    func validate(_ consumer: String) throws {
        guard consumer.range(of: "^[A-Za-z0-9_.-]{1,64}$", options: .regularExpression) == consumer.startIndex..<consumer.endIndex else { throw Failure.invalidConsumer }
    }
    func pending(consumer: String, limit: Int = 100, lease: String? = nil) throws -> [String: Any] {
        try validate(consumer)
        guard (1...500).contains(limit) else { throw Failure.invalidLimit }
        return try withDB { db in
            try run(db, "INSERT OR IGNORE INTO consumers(name) VALUES (?)", [consumer])
            let generation = try deliveryGuard(db, consumer: consumer, lease: lease)
            let row = try run(db, "SELECT cursor,offered FROM consumers WHERE name=?", [consumer])[0]
            let cursor = Int(row[0]) ?? 0, offered = Int(row[1]) ?? 0
            let floor = try retainedGuard(db, cursor: cursor)
            let rows = try run(db, "SELECT seq,payload FROM events WHERE seq>? ORDER BY seq LIMIT ?", [String(cursor), String(limit)])
            let end = rows.last.flatMap { Int($0[0]) } ?? cursor
            try run(db, "UPDATE consumers SET offered=? WHERE name=?", [String(max(offered, end)), consumer])
            let events: [[String: Any]] = try rows.map { ["seq": Int($0[0]) ?? 0, "story": try decode($0[1])] }
            return ["consumer": consumer, "generation": generation, "cursor": cursor, "next_cursor": end, "count": events.count, "events": events, "pruned_through": floor]
        }
    }
    func acknowledge(consumer: String, through: Int, generation: Int? = nil, lease: String? = nil) throws -> [String: Any] {
        try validate(consumer)
        return try withDB { db in
            let generation = try deliveryGuard(db, consumer: consumer, generation: generation, lease: lease, ack: true)
            guard let row = try run(db, "SELECT cursor,offered FROM consumers WHERE name=?", [consumer]).first,
                  through >= 0, through <= (Int(row[1]) ?? 0) else { throw Failure.invalidAcknowledgement }
            _ = try retainedGuard(db, cursor: Int(row[0]) ?? 0)
            let cursor = max(Int(row[0]) ?? 0, through)
            try run(db, "UPDATE consumers SET cursor=? WHERE name=?", [String(cursor), consumer])
            try run(db, "UPDATE consumer_meta SET last_ack=? WHERE name=?", [String(Date().timeIntervalSince1970), consumer])
            return ["consumer": consumer, "cursor": cursor, "generation": generation]
        }
    }
}
