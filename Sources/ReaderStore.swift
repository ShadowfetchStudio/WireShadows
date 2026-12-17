import Foundation
import SQLite3

enum ReaderSort: String, CaseIterable, Identifiable, Codable, Sendable {
    case latest = "Latest", source = "Source", desk = "Desk"
    var id: String { rawValue }
}

struct ReaderCursor: Codable, Equatable, Sendable {
    let group: String
    let time: Double
    let id: String
}

struct ReaderQuery: Equatable, Sendable {
    var text = ""
    var source = ""
    var desk: Desk?
    var since: Date?
    var until: Date?
    var unread = false
    var saved = false
    var following = false
    var updatesOnly = false
    var includeMuted = false
    var sort: ReaderSort = .latest
    // nil selects retained research. An empty set means an empty current feed.
    var currentIDs: Set<String>?
    var cursor: ReaderCursor?
    var limit = 50
    /// Under the Unread filter, a story that was just marked read on selection
    /// stays listed until the selection moves on.
    var keep: String?

    static func folded(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "en_US_POSIX"))
    }
}

struct ReaderReport: Identifiable, Sendable {
    struct Observation: Identifiable, Sendable {
        let id: String
        let title: String
        let excerpt: String
        let source: String
        let published: Date?
        let seen: Date?
    }
    let id: Int
    let source: String
    let title: String
    let excerpt: String
    let url: String
    let published: Date?
    let provider: String
    let location: String?
    let observations: [Observation]

    init(index: Int, row: [String: Any]) {
        id = index
        source = row["source"] as? String ?? "Unknown source"
        title = row["title"] as? String ?? ""
        excerpt = row["summary"] as? String ?? ""
        url = row["url"] as? String ?? ""
        published = DateStamp.parse(row["published"] as? String)
        provider = row["selected_provider"] as? String ?? ""
        location = (row["metadata"] as? [String: Any])?["locationName"] as? String
        let providers = row["observations"] as? [String: [String: Any]] ?? [:]
        observations = providers.keys.sorted().compactMap { name in
            guard let value = providers[name] else { return nil }
            return Observation(id: name, title: value["title"] as? String ?? "",
                               excerpt: value["summary"] as? String ?? "",
                               source: value["source"] as? String ?? "",
                               published: DateStamp.parse(value["published"] as? String),
                               seen: DateStamp.parse(value["last_seen"] as? String))
        }
    }
}

struct ReaderItem: Identifiable, Sendable {
    let article: Article
    let revision: Int
    let event: Int
    let editorialVersion: Int
    let saved: Bool
    let readRevision: Int?
    let readAt: Date?
    let followedAt: Date?
    let followSeen: Int?
    let time: Date
    let firstSeen: Date?
    let changedAt: Date?
    let change: String
    let grouping: String
    let note: String
    let reportCount: Int
    let safeLinks: Bool
    let cursor: ReaderCursor

    var id: String { article.id }
    var unread: Bool { readRevision != revision }
    var updatedSinceRead: Bool { (readRevision ?? revision) < revision }
    var following: Bool { followedAt != nil }
    var followUpdate: Bool { following && event > (followSeen ?? 0) }
    var link: URL? { ArticleURL.validated(article.url) }

    init(row: [String], store: StoryStore) throws {
        let story = try store.decode(row[0])
        guard let sid = story["id"] as? String, !sid.isEmpty, sid == row[9],
              let instant = Double(row[7]), instant.isFinite else {
            throw StoryStore.Failure.database
        }
        // Decode even unsafe historical URLs as plain evidence. All actions revalidate.
        article = Article(id: sid, desk: Desk(rawValue: story["desk"] as? String ?? "") ?? .world,
            title: story["title"] as? String ?? "Untitled report", url: story["url"] as? String ?? "",
            source: story["source"] as? String ?? "Unknown source", published: DateStamp.parse(story["published"] as? String),
            summary: story["summary"] as? String ?? "", tweet: story["tweet"] as? String ?? "",
            tweetChars: story["tweet_chars"] as? Int ?? 0, hashtags: story["hashtags"] as? [String] ?? [],
            extra: [:], storyJSON: row[0])
        revision = story["revision"] as? Int ?? 1
        event = story["event_seq"] as? Int ?? 0
        editorialVersion = Int(row[1]) ?? 0
        saved = row[2] == "1"
        readRevision = Int(row[3])
        readAt = Double(row[4]).map(Date.init(timeIntervalSince1970:))
        followedAt = Double(row[5]).map(Date.init(timeIntervalSince1970:))
        followSeen = Int(row[6])
        time = Date(timeIntervalSince1970: instant)
        cursor = ReaderCursor(group: row[8], time: instant, id: sid)
        firstSeen = DateStamp.parse(story["first_seen"] as? String)
        changedAt = DateStamp.parse(story["updated_at"] as? String)
        change = story["change"] as? String ?? ""
        grouping = story["grouping_policy"] as? String ?? "legacy-title-overlap"
        let review = story["review_note"] as? String ?? ""
        note = review.isEmpty && story["disagreement"] as? Bool == true
            ? "Reports differ. Check the source observations before use." : review
        reportCount = max(1, (story["sources"] as? [Any])?.count ?? 0)
        safeLinks = (try? ArticleURL.requireSafeStory(story)) != nil
    }

    func reports() -> [ReaderReport] {
        let story = article.wire
        let rows = story["sources"] as? [[String: Any]] ?? []
        return (rows.isEmpty ? [story] : rows).enumerated().map { ReaderReport(index: $0, row: $1) }
    }
}

struct ReaderPage: Sendable {
    let items: [ReaderItem]
    let next: ReaderCursor?
}

struct ReaderCounts: Sendable, Equatable {
    var saved = 0
    var historicalSaved = 0
    var followed = 0
    var updates = 0
    var alerts = 0
    var hidden = Set<String>()
    /// The journal's event high-water mark when the list was read. Bulk
    /// marking stops here, so a revision that arrives afterwards stays unread.
    var latestEvent: Int?
}

/// The read marks a bulk action replaced, so it can be undone exactly.
struct ReadReceipt: Sendable, Equatable {
    struct Entry: Sendable, Equatable {
        let id: String
        /// The revision this action marked read.
        let revision: Int
        /// The previous mark, or nil for a story that had none.
        let readAt: String?
        let readRevision: Int?
    }
    let markedAt: String
    let entries: [Entry]
}

/// Where the next unread story is, and the page cursors that lead to it.
struct ReaderLocation: Sendable, Equatable {
    let id: String
    let pages: [ReaderCursor]
}

enum ReaderChange: Sendable {
    case read(Bool)
    case follow(Bool)
    case seen(Int)
}

extension StoryStore {
    // Made in the same transaction as the legacy alias migration. This is a
    // rebuildable search index. Only stories/events contain authoritative evidence.
    func migrateReader(_ db: OpaquePointer) throws {
        try run(db, """
            CREATE TABLE IF NOT EXISTS reader_story_state(
              story_id TEXT PRIMARY KEY,read_at REAL,read_revision INTEGER,followed_at REAL,follow_seen_seq INTEGER,
              CHECK((read_at IS NULL)=(read_revision IS NULL)),
              CHECK((followed_at IS NULL)=(follow_seen_seq IS NULL)))
            """)
        try run(db, """
            CREATE TABLE IF NOT EXISTS reader_catalog(
              story_id TEXT PRIMARY KEY,sort_at REAL NOT NULL,source TEXT NOT NULL,desk TEXT NOT NULL,
              revision INTEGER NOT NULL,event_seq INTEGER NOT NULL,names TEXT NOT NULL,desks TEXT NOT NULL,terms TEXT NOT NULL)
            """)
        for (label, columns) in [("latest", ""), ("publisher", "source,"), ("desk", "desk,")] {
            try run(db, "CREATE INDEX IF NOT EXISTS reader_\(label) ON reader_catalog(\(columns)sort_at DESC,story_id)")
        }
        // Other local writers can update evidence without knowing about the
        // native search index. Invalidate only changed IDs, inside their write.
        // Keep the active page intact for error recovery. Rebuild dirty
        // entries on reopen in the same transaction as the missing-ID scan.
        try run(db, "CREATE TABLE IF NOT EXISTS reader_dirty(story_id TEXT PRIMARY KEY)")
        // Dirty marks are only complete if these exact triggers were present
        // for every earlier write. Builds 15 and older had none, and a changed
        // trigger may miss writes. Either way, rebuild the whole catalog.
        let installed = try run(db, """
            SELECT name,sql FROM sqlite_master WHERE type='trigger' AND name IN (\(Self.readerTriggers.map { "'\($0.name)'" }.joined(separator: ",")))
            ORDER BY name
            """)
        let guarded = installed.map { [$0[0], $0[1]] }
            == Self.readerTriggers.sorted { $0.name < $1.name }.map { [$0.name, $0.sql] }
        if !guarded {
            for trigger in Self.readerTriggers {
                try run(db, "DROP TRIGGER IF EXISTS \(trigger.name)")
                try run(db, trigger.sql)
            }
        }
        let indexed = try !run(db, "SELECT 1 FROM migrations WHERE name='reader-v1'").isEmpty
        if indexed && guarded {
            try run(db, "DELETE FROM reader_catalog WHERE story_id IN (SELECT story_id FROM reader_dirty)")
            try run(db, "DELETE FROM reader_dirty")
            // Look up absent keys from the two covering indexes first. Only
            // decode evidence for gaps, never rewrite a story to repair search.
            var cursor = ""
            while true {
                let missing = try run(db, """
                    SELECT s.id FROM stories s WHERE s.id > ?
                      AND NOT EXISTS (SELECT 1 FROM reader_catalog c WHERE c.story_id=s.id)
                    ORDER BY s.id LIMIT 96
                    """, [cursor])
                guard let last = missing.last else { return }
                for key in missing {
                    guard let row = try run(db, "SELECT payload,updated FROM stories WHERE id=?", [key[0]]).first else {
                        throw Failure.database
                    }
                    let story = try decode(row[0])
                    guard story["id"] as? String == key[0] else { throw Failure.database }
                    if story["merged_into"] == nil {
                        try indexReader(db, story: story, fallback: Double(row[1]) ?? 0)
                    }
                }
                cursor = last[0]
            }
        }
        // Search entries are derived data. Clear them and index every story
        // from its stored evidence, in the caller's transaction.
        try run(db, "DELETE FROM reader_catalog")
        try run(db, "DELETE FROM reader_dirty")
        var last = ""
        while true {
            let rows = try run(db, "SELECT id,payload,updated FROM stories WHERE id>? ORDER BY id LIMIT 96", [last])
            guard let final = rows.last else { break }
            for row in rows {
                let story = try decode(row[1])
                guard story["id"] as? String == row[0] else { throw Failure.database }
                try indexReader(db, story: story, fallback: Double(row[2]) ?? 0)
            }
            last = final[0]
        }
        if !indexed { try run(db, "INSERT INTO migrations VALUES ('reader-v1')") }
    }

    /// The literal SQL SQLite stores for each trigger. The recovery verifier
    /// accepts exactly this set; keep both in step.
    static let readerTriggers: [(name: String, sql: String)] = [
        ("reader_insert", """
            CREATE TRIGGER reader_insert AFTER INSERT ON stories BEGIN
              INSERT OR IGNORE INTO reader_dirty VALUES(NEW.id);
            END
            """),
        ("reader_update", """
            CREATE TRIGGER reader_update AFTER UPDATE OF id,payload,updated ON stories BEGIN
              INSERT OR IGNORE INTO reader_dirty VALUES(OLD.id);
              INSERT OR IGNORE INTO reader_dirty VALUES(NEW.id);
            END
            """),
        ("reader_delete", """
            CREATE TRIGGER reader_delete AFTER DELETE ON stories BEGIN
              DELETE FROM reader_dirty WHERE story_id=OLD.id;
              DELETE FROM reader_catalog WHERE story_id=OLD.id;
            END
            """),
    ]

    func indexReader(_ db: OpaquePointer, story: [String: Any], fallback: Double) throws {
        guard let id = story["id"] as? String, !id.isEmpty else { throw Failure.database }
        try run(db, "DELETE FROM reader_dirty WHERE story_id=?", [id])
        if story["merged_into"] != nil {
            try run(db, "DELETE FROM reader_catalog WHERE story_id=?", [id])
            return
        }
        let source = story["source"] as? String ?? ""
        let desk = story["desk"] as? String ?? ""
        let revision = story["revision"] as? Int ?? 1
        // Most stories have a publication date and a single revision.
        let first = DateStamp.parse(story["published"] as? String)
            ?? DateStamp.parse(story["first_seen"] as? String)
        let update = (revision > 1 || first == nil) ? DateStamp.parse(story["updated_at"] as? String) : nil
        let original = (first ?? update)?.timeIntervalSince1970 ?? fallback
        let instant = revision > 1 ? max(update?.timeIntervalSince1970 ?? original, original) : original
        // Read reports as Foundation objects. Converting each nested report
        // and observation to a Swift dictionary cost more than the indexing.
        // An array or map with any non-object entry counts as empty, as before.
        func objects(_ value: Any?) -> [NSDictionary] {
            let all = (value as? NSArray).map { $0.compactMap { $0 as? NSDictionary } } ?? []
            return all.count == (value as? NSArray)?.count ? all : []
        }
        func values(_ value: Any?) -> [NSDictionary] {
            guard let map = value as? NSDictionary else { return [] }
            let all = map.allValues.compactMap { $0 as? NSDictionary }
            return all.count == map.count ? all : []
        }
        var names = [source], fields = story["hashtags"] as? [String] ?? []
        func append(title: Any?, summary: Any?, source: Any?) {
            fields.append(title as? String ?? "")
            fields.append(summary as? String ?? "")
            if let label = source as? String, !label.isEmpty { names.append(label) }
        }
        func append(_ evidence: NSDictionary) {
            append(title: evidence["title"], summary: evidence["summary"], source: evidence["source"])
        }
        append(title: story["title"], summary: story["summary"], source: story["source"])
        for report in objects(story["sources"]) {
            append(report)
            for value in values(report["observations"]) { append(value) }
        }
        let publishers = Set(names).sorted()
        let terms = Set(fields + publishers).sorted().joined(separator: "\n")
        let keys = "|" + (story["desks"] as? [String] ?? [desk]).joined(separator: "|") + "|"
        try run(db, "INSERT OR REPLACE INTO reader_catalog VALUES (?,?,?,?,?,?,?,?,?)",
                [id, String(instant), ReaderQuery.folded(source), desk, String(revision),
                 String(story["event_seq"] as? Int ?? 0), try encode(publishers), keys,
                 ReaderQuery.folded(terms).replacingOccurrences(of: "\0", with: " ")])
    }

    private static let readerJoins = """
        FROM reader_catalog c JOIN stories s ON s.id=c.story_id
          LEFT JOIN editorial e ON e.story_id=c.story_id
          LEFT JOIN reader_story_state r ON r.story_id=c.story_id
        """
    private static let unreadClause = "(r.read_revision IS NULL OR c.revision>r.read_revision)"

    private struct ReaderFilter {
        var clauses: [String]
        var args: [String]
        let group: String
        let ordering: String
        var sql: String { clauses.isEmpty ? "1" : clauses.joined(separator: " AND ") }

        /// Rows after `cursor` in list order, or from it onwards when inclusive.
        mutating func after(_ cursor: ReaderCursor, inclusive: Bool = false) {
            let last = inclusive ? ">=" : ">"
            clauses.append("(\(group)>? OR (\(group)=? AND (c.sort_at<? OR (c.sort_at=? AND c.story_id\(last)?))))")
            args += [cursor.group, cursor.group, String(cursor.time), String(cursor.time), cursor.id]
        }
    }

    private func validate(_ query: ReaderQuery) throws {
        guard [query.text, query.source].allSatisfy({ $0.unicodeScalars.count <= 300 && !$0.contains("\0") }),
              (query.currentIDs?.count ?? 0) <= 1000 else { throw LibraryFailure.invalid("Filter is too long.") }
    }

    /// The view's filter, shared by paging, bulk marking and unread navigation.
    /// Nil means the view is empty by definition (an empty current feed).
    private func readerFilter(_ db: OpaquePointer, _ query: ReaderQuery) throws -> ReaderFilter? {
        var clauses: [String] = [], args: [String] = []
        if let ids = query.currentIDs {
            guard !ids.isEmpty else { return nil }
            clauses.append("c.story_id IN (SELECT value FROM json_each(?))")
            args.append(try encode(ids.sorted()))
        }
        let text = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            clauses.append("instr(c.terms,?)>0")
            args.append(ReaderQuery.folded(text))
        }
        if let desk = query.desk {
            clauses.append("instr(c.desks,?)>0")
            args.append("|\(desk.rawValue)|")
        }
        let source = query.source.trimmingCharacters(in: .whitespacesAndNewlines)
        if !source.isEmpty {
            clauses.append("EXISTS (SELECT 1 FROM json_each(c.names) n WHERE instr(lower(n.value),lower(?))>0)")
            args.append(source)
        }
        if !query.includeMuted, !(try run(db, "SELECT 1 FROM library_preferences WHERE kind='mute' LIMIT 1")).isEmpty {
            clauses.append("""
                EXISTS (SELECT 1 FROM json_each(c.names) n WHERE NOT EXISTS (
                    SELECT 1 FROM library_preferences p WHERE p.kind='mute' AND p.name=n.value COLLATE NOCASE))
                """)
        }
        if let since = query.since { clauses.append("c.sort_at>=?"); args.append(String(since.timeIntervalSince1970)) }
        if let until = query.until { clauses.append("c.sort_at<?"); args.append(String(until.timeIntervalSince1970)) }
        if query.unread {
            if let keep = query.keep {
                clauses.append("(\(Self.unreadClause) OR c.story_id=?)")
                args.append(keep)
            } else { clauses.append(Self.unreadClause) }
        }
        if query.saved { clauses.append("json_extract(e.payload,'$.bookmarked')=1") }
        if query.following || query.updatesOnly { clauses.append("r.followed_at IS NOT NULL") }
        if query.updatesOnly { clauses.append("c.event_seq>r.follow_seen_seq") }
        let group: String
        switch query.sort {
        case .latest: group = "''"
        case .source: group = "c.source"
        case .desk: group = "c.desk"
        }
        let ordering = "ORDER BY \(query.sort == .latest ? "" : group + ",")c.sort_at DESC,c.story_id"
        return ReaderFilter(clauses: clauses, args: args, group: group, ordering: ordering)
    }

    private enum ReaderRefresh: Error { case needed }
    /// Work per write transaction while rebuilding changed entries. Other
    /// writers and cancellation wait at most about this long.
    static let readerRefreshSlice: TimeInterval = 0.05

    // Test freshness and read the page in the same SQLite snapshot. Only
    // acquire a write transaction if another writer invalidated an entry.
    // Commit rebuilt entries in short slices: an interrupted read keeps the
    // finished slices, and another process can write between them. The last
    // slice and the read share one transaction, so the page is current.
    private func withCurrentReader<T>(_ read: (OpaquePointer) throws -> T) throws -> T {
        do {
            return try withDB(readOnly: true) { db in
                guard try run(db, "SELECT 1 FROM reader_dirty LIMIT 1").isEmpty else {
                    throw ReaderRefresh.needed
                }
                return try read(db)
            }
        } catch ReaderRefresh.needed {
            return try keepingLogOpen {
                while true {
                    let value: T? = try withDB(derived: true) { db in
                        guard try refreshChangedStories(db, for: Self.readerRefreshSlice) else { return nil }
                        return try read(db)
                    }
                    if let value { return value }
                }
            }
        }
    }

    /// Rebuilds invalidated entries in batches of 96 until none remain (true)
    /// or `budget` seconds have passed (false).
    @discardableResult
    private func refreshChangedStories(_ db: OpaquePointer, for budget: TimeInterval = .infinity) throws -> Bool {
        let deadline = Date().addingTimeInterval(budget)
        while true {
            try Task.checkCancellation()
            // One query reads each batch with its evidence.
            let rows = try run(db, """
                SELECT d.story_id,s.id IS NULL,s.payload,s.updated
                FROM reader_dirty d LEFT JOIN stories s ON s.id=d.story_id LIMIT 96
                """)
            if rows.isEmpty { return true }
            if Date() >= deadline { return false }
            for row in rows {
                guard row[1] == "0" else {
                    try run(db, "DELETE FROM reader_catalog WHERE story_id=?", [row[0]])
                    try run(db, "DELETE FROM reader_dirty WHERE story_id=?", [row[0]])
                    continue
                }
                let story = try decode(row[2])
                guard story["id"] as? String == row[0] else { throw Failure.database }
                try indexReader(db, story: story, fallback: Double(row[3]) ?? 0)
            }
        }
    }

    func readerPage(_ query: ReaderQuery) throws -> ReaderPage {
        try validate(query)
        let limit = max(1, min(100, query.limit))
        return try withCurrentReader { db in
            try Task.checkCancellation()
            guard var filter = try readerFilter(db, query) else { return ReaderPage(items: [], next: nil) }
            if let cursor = query.cursor { filter.after(cursor) }
            let rows = try run(db, """
                SELECT s.payload,json_extract(e.payload,'$.version'),json_extract(e.payload,'$.bookmarked'),
                       r.read_revision,r.read_at,r.followed_at,r.follow_seen_seq,printf('%!.17g',c.sort_at),\(filter.group),c.story_id
                  \(Self.readerJoins)
                 WHERE \(filter.sql) \(filter.ordering) LIMIT ?
                """, filter.args + [String(limit + 1)])
            let items = try rows.prefix(limit).map { row in
                try Task.checkCancellation()
                return try ReaderItem(row: row, store: self)
            }
            return ReaderPage(items: items, next: rows.count > limit ? items.last?.cursor : nil)
        }
    }

    /// Mark every unread story in the view as read, or only the stories from
    /// `start` down. Stories changed after `throughEvent` stay unread. The
    /// receipt records each previous mark so `undoRead` can restore it.
    func markRead(matching query: ReaderQuery, from start: ReaderCursor? = nil,
                  throughEvent: Int? = nil) throws -> ReadReceipt {
        try validate(query)
        var view = query
        view.cursor = nil
        view.keep = nil
        // Rebuild most changed entries in short transactions first, then
        // finish any written since inside the marking transaction.
        try keepingLogOpen {
            while try !withDB(derived: true, { db in try refreshChangedStories(db, for: Self.readerRefreshSlice) }) {}
        }
        return try withDB { db in
            let now = String(Date().timeIntervalSince1970)
            try refreshChangedStories(db)
            guard var filter = try readerFilter(db, view) else { return ReadReceipt(markedAt: now, entries: []) }
            if !view.unread { filter.clauses.append(Self.unreadClause) }
            if let start { filter.after(start, inclusive: true) }
            if let throughEvent { filter.clauses.append("c.event_seq<=?"); filter.args.append(String(throughEvent)) }
            let rows = try run(db, """
                SELECT c.story_id,c.revision,CASE WHEN r.read_at IS NULL THEN NULL ELSE printf('%!.17g',r.read_at) END,
                       r.read_revision
                  \(Self.readerJoins)
                 WHERE \(filter.sql) \(filter.ordering)
                """, filter.args)
            let entries = try rows.map { row -> ReadReceipt.Entry in
                guard let revision = Int(row[1]) else { throw Failure.database }
                return ReadReceipt.Entry(id: row[0], revision: revision, readAt: row[2].isEmpty ? nil : row[2],
                                         readRevision: Int(row[3]))
            }
            try setRead(db, entries, at: now)
            return ReadReceipt(markedAt: now, entries: entries)
        }
    }

    /// Restore the marks a bulk action replaced. A story the reader marked
    /// again since then keeps the newer mark. Returns what was restored.
    func undoRead(_ receipt: ReadReceipt) throws -> ReadReceipt {
        guard !receipt.entries.isEmpty else { return receipt }
        return try withDB { db in
            let list = try encode(receipt.entries.map { entry -> [Any] in
                [entry.id, entry.revision, entry.readAt ?? NSNull(), entry.readRevision ?? NSNull()]
            })
            let match = """
                FROM json_each(?) j WHERE r.story_id=json_extract(j.value,'$[0]')
                 AND r.read_revision=json_extract(j.value,'$[1]') AND r.read_at=?
                """
            let ids = Set(try run(db, "SELECT r.story_id FROM reader_story_state r, json_each(?) j WHERE " +
                                  "r.story_id=json_extract(j.value,'$[0]') AND r.read_revision=json_extract(j.value,'$[1]') " +
                                  "AND r.read_at=?", [list, receipt.markedAt]).map { $0[0] })
            try run(db, """
                UPDATE reader_story_state AS r SET read_at=CAST(json_extract(j.value,'$[2]') AS REAL),
                       read_revision=json_extract(j.value,'$[3]') \(match)
                """, [list, receipt.markedAt])
            try run(db, """
                DELETE FROM reader_story_state WHERE read_at IS NULL AND followed_at IS NULL
                   AND story_id IN (SELECT json_extract(value,'$[0]') FROM json_each(?))
                """, [list])
            return ReadReceipt(markedAt: receipt.markedAt, entries: receipt.entries.filter { ids.contains($0.id) })
        }
    }

    /// Redo a bulk mark for stories that still have the restored mark and the
    /// same revision. Returns a new receipt for the next undo.
    func redoRead(_ receipt: ReadReceipt) throws -> ReadReceipt {
        guard !receipt.entries.isEmpty else { return ReadReceipt(markedAt: String(Date().timeIntervalSince1970), entries: []) }
        return try withDB { db in
            let now = String(Date().timeIntervalSince1970)
            let list = try encode(receipt.entries.map { entry -> [Any] in
                [entry.id, entry.revision, entry.readAt ?? NSNull(), entry.readRevision ?? NSNull()]
            })
            let matching = Set(try run(db, """
                SELECT c.story_id
                  FROM json_each(?) j
                  JOIN reader_catalog c ON c.story_id=json_extract(j.value,'$[0]')
                  LEFT JOIN reader_story_state r ON r.story_id=c.story_id
                 WHERE c.revision=json_extract(j.value,'$[1]')
                   AND r.read_revision IS json_extract(j.value,'$[3]')
                   AND (CASE WHEN r.read_at IS NULL THEN NULL ELSE printf('%!.17g',r.read_at) END) IS json_extract(j.value,'$[2]')
                """, [list]).map { $0[0] })
            let entries = receipt.entries.filter { matching.contains($0.id) }
            try setRead(db, entries, at: now)
            return ReadReceipt(markedAt: now, entries: entries)
        }
    }

    private func setRead(_ db: OpaquePointer, _ entries: [ReadReceipt.Entry], at now: String) throws {
        guard !entries.isEmpty else { return }
        try run(db, """
            INSERT INTO reader_story_state(story_id,read_at,read_revision)
                SELECT json_extract(value,'$[0]'),?,json_extract(value,'$[1]') FROM json_each(?) WHERE true
            ON CONFLICT(story_id) DO UPDATE SET read_at=excluded.read_at, read_revision=excluded.read_revision
            """, [now, try encode(entries.map { [$0.id, $0.revision] as [Any] })])
    }

    /// The first unread story after `cursor` in list order (or from the top),
    /// skipping `excluding`, with the cursors of the pages before it.
    func nextUnread(_ query: ReaderQuery, after cursor: ReaderCursor?, excluding: String?) throws -> ReaderLocation? {
        try validate(query)
        let limit = max(1, min(100, query.limit))
        var view = query
        view.cursor = nil
        return try withCurrentReader { db in
            guard let base = try readerFilter(db, view) else { return nil }
            var search = base
            search.clauses.append(Self.unreadClause)
            if let cursor { search.after(cursor) }
            if let excluding { search.clauses.append("c.story_id<>?"); search.args.append(excluding) }
            let columns = "SELECT \(base.group),printf('%!.17g',c.sort_at),c.story_id \(Self.readerJoins)"
            guard let row = try run(db, "\(columns) WHERE \(search.sql) \(search.ordering) LIMIT 1", search.args).first,
                  let time = Double(row[1]) else { return nil }
            let target = ReaderCursor(group: row[0], time: time, id: row[2])
            // Count the view's rows before the target to find its page.
            var probe = ReaderFilter(clauses: [], args: [], group: base.group, ordering: base.ordering)
            probe.after(target, inclusive: true)
            var before = base
            before.clauses.append("NOT " + probe.sql)
            before.args += probe.args
            let count = Int(try run(db, "SELECT count(*) \(Self.readerJoins) WHERE \(before.sql)", before.args)[0][0]) ?? 0
            let pages = count / limit
            guard pages > 0 else { return ReaderLocation(id: target.id, pages: []) }
            let rows = try run(db, "\(columns) WHERE \(base.sql) \(base.ordering) LIMIT ?", base.args + [String(pages * limit)])
            let cursors = try stride(from: limit - 1, to: rows.count, by: limit).map { index -> ReaderCursor in
                guard let time = Double(rows[index][1]) else { throw Failure.database }
                return ReaderCursor(group: rows[index][0], time: time, id: rows[index][2])
            }
            return ReaderLocation(id: target.id, pages: cursors)
        }
    }

    func readerCounts(currentIDs: Set<String> = []) throws -> ReaderCounts {
        try withCurrentReader { db in
            let values = try run(db, """
                SELECT (SELECT count(*) FROM editorial e JOIN reader_catalog c ON c.story_id=e.story_id
                          WHERE json_extract(e.payload,'$.bookmarked')=1),
                       (SELECT count(*) FROM reader_story_state r JOIN reader_catalog c USING(story_id)
                          WHERE r.followed_at IS NOT NULL),
                       (SELECT count(*) FROM reader_story_state r JOIN reader_catalog c USING(story_id)
                          WHERE r.followed_at IS NOT NULL AND r.follow_seen_seq<c.event_seq),
                       (SELECT count(*) FROM watch_matches WHERE seen_seq<seq),
                       (SELECT count(*) FROM editorial e
                          WHERE NOT EXISTS (SELECT 1 FROM reader_catalog c WHERE c.story_id=e.story_id)
                            AND json_extract(e.payload,'$.bookmarked')=1),
                       coalesce((SELECT seq FROM sqlite_sequence WHERE name='events'),(SELECT max(seq) FROM events),0)
                """)[0].map { Int($0) ?? 0 }
            var hidden = Set<String>()
            if !currentIDs.isEmpty, !(try run(db, "SELECT 1 FROM library_preferences WHERE kind='mute' LIMIT 1")).isEmpty {
                let rows = try run(db, """
                    SELECT c.story_id FROM reader_catalog c
                    WHERE c.story_id IN (SELECT value FROM json_each(?))
                      AND NOT EXISTS (SELECT 1 FROM json_each(c.names) n WHERE NOT EXISTS (
                           SELECT 1 FROM library_preferences p WHERE p.kind='mute' AND p.name=n.value COLLATE NOCASE))
                    """, [try encode(currentIDs.sorted())])
                hidden = Set(rows.map { $0[0] })
            }
            return ReaderCounts(saved: values[0], historicalSaved: values[4], followed: values[1],
                                updates: values[2], alerts: values[3], hidden: hidden, latestEvent: values[5])
        }
    }

    /// Mark an exact set of story revisions. Abort the whole set if a refresh
    /// or repair changed any of them. The reader now uses `markRead(matching:)`.
    func markPageRead(_ stories: [(id: String, revision: Int)]) throws {
        guard (1...100).contains(stories.count), Set(stories.map(\.id)).count == stories.count
        else { throw LibraryFailure.invalid("Select a single page of stories.") }
        try withDB { db in
            let now = String(Date().timeIntervalSince1970)
            for item in stories {
                guard let row = try run(db, "SELECT revision FROM reader_catalog WHERE story_id=?", [item.id]).first,
                      Int(row[0]) == item.revision else {
                    throw LibraryFailure.conflict("A selected story changed. Nothing was marked read. Review this page and try again.")
                }
                try run(db, """
                    INSERT INTO reader_story_state(story_id,read_at,read_revision) VALUES (?,?,?)
                    ON CONFLICT(story_id) DO UPDATE SET read_at=excluded.read_at, read_revision=excluded.read_revision
                    """, [item.id, now, row[0]])
            }
        }
    }

    func changeReader(_ id: String, revision: Int, _ change: ReaderChange) throws {
        try withDB { db in
            guard let row = try run(db, """
                SELECT s.id,s.payload FROM stories s WHERE s.id=coalesce(
                  (SELECT id FROM stories WHERE id=?),(SELECT story_id FROM identity_aliases WHERE alias=?))
                """, [id, id]).first else { throw LibraryFailure.missing }
            let story = try decode(row[1]), sid = row[0]
            guard story["merged_into"] == nil, (story["revision"] as? Int ?? 1) == revision else {
                throw LibraryFailure.conflict("The story changed. Review the latest revision and try again.")
            }
            let event = story["event_seq"] as? Int ?? 0
            let now = String(Date().timeIntervalSince1970)
            try run(db, "INSERT OR IGNORE INTO reader_story_state(story_id) VALUES (?)", [sid])
            switch change {
            case .read(true):
                try run(db, "UPDATE reader_story_state SET read_at=?,read_revision=? WHERE story_id=?", [now, String(revision), sid])
            case .read(false):
                try run(db, "UPDATE reader_story_state SET read_at=NULL,read_revision=NULL WHERE story_id=?", [sid])
            case .follow(true):
                try run(db, "UPDATE reader_story_state SET followed_at=?,follow_seen_seq=? WHERE story_id=? AND followed_at IS NULL", [now, String(event), sid])
            case .follow(false):
                try run(db, "UPDATE reader_story_state SET followed_at=NULL,follow_seen_seq=NULL WHERE story_id=?", [sid])
            case .seen(let expected):
                guard expected == event,
                      !(try run(db, "SELECT 1 FROM reader_story_state WHERE story_id=? AND followed_at IS NOT NULL", [sid])).isEmpty else {
                    throw LibraryFailure.conflict("The followed story changed. Reload its updates.")
                }
                try run(db, "UPDATE reader_story_state SET follow_seen_seq=? WHERE story_id=?", [String(event), sid])
            }
            try run(db, "DELETE FROM reader_story_state WHERE story_id=? AND read_at IS NULL AND followed_at IS NULL", [sid])
        }
    }

    func clearReadingHistory() throws {
        try withDB { db in
            try run(db, "UPDATE reader_story_state SET read_at=NULL,read_revision=NULL WHERE read_at IS NOT NULL")
            try run(db, "DELETE FROM reader_story_state WHERE followed_at IS NULL")
        }
    }

    // A merge is a new revision. Preserve either follow and keep the destination
    // unread. Splits deliberately leave new identities unread and unfollowed.
    func mergeReader(_ db: OpaquePointer, from: String, into: String) throws {
        try run(db, """
            INSERT INTO reader_story_state(story_id,followed_at,follow_seen_seq)
                SELECT ?,followed_at,0 FROM reader_story_state WHERE story_id=? AND followed_at IS NOT NULL
            ON CONFLICT(story_id) DO UPDATE SET followed_at=coalesce(followed_at,excluded.followed_at),
                follow_seen_seq=coalesce(follow_seen_seq,0)
            """, [into, from])
    }
}
