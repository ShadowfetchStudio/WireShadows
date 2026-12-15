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
        guard try run(db, "SELECT 1 FROM migrations WHERE name='reader-v1'").isEmpty else { return }
        var last = ""
        while true {
            let rows = try run(db, "SELECT id,payload,updated FROM stories WHERE id>? ORDER BY id LIMIT 96", [last])
            guard let final = rows.last else { break }
            for row in rows {
                try indexReader(db, story: decode(row[1]), fallback: Double(row[2]) ?? 0)
            }
            last = final[0]
        }
        try run(db, "INSERT INTO migrations VALUES ('reader-v1')")
    }

    func indexReader(_ db: OpaquePointer, story: [String: Any], fallback: Double) throws {
        guard let id = story["id"] as? String, !id.isEmpty else { throw Failure.database }
        if story["merged_into"] != nil {
            try run(db, "DELETE FROM reader_catalog WHERE story_id=?", [id])
            return
        }
        let source = story["source"] as? String ?? ""
        let desk = story["desk"] as? String ?? ""
        let revision = story["revision"] as? Int ?? 1
        let published = DateStamp.parse(story["published"] as? String)
        let observed = DateStamp.parse(story["first_seen"] as? String)
        let update = DateStamp.parse(story["updated_at"] as? String)
        let original = (published ?? observed ?? update)?.timeIntervalSince1970 ?? fallback
        let instant = revision > 1 ? max(update?.timeIntervalSince1970 ?? original, original) : original
        let reports = story["sources"] as? [[String: Any]] ?? []
        var names = [source], fields = story["hashtags"] as? [String] ?? []
        func append(_ evidence: [String: Any]) {
            fields.append(evidence["title"] as? String ?? "")
            fields.append(evidence["summary"] as? String ?? "")
            if let label = evidence["source"] as? String, !label.isEmpty { names.append(label) }
        }
        append(story)
        for report in reports {
            append(report)
            for value in (report["observations"] as? [String: [String: Any]] ?? [:]).values {
                append(value)
            }
        }
        let publishers = Set(names).sorted()
        let terms = Set(fields + publishers).sorted().joined(separator: "\n")
        let keys = "|" + (story["desks"] as? [String] ?? [desk]).joined(separator: "|") + "|"
        try run(db, "INSERT OR REPLACE INTO reader_catalog VALUES (?,?,?,?,?,?,?,?,?)",
                [id, String(instant), ReaderQuery.folded(source), desk, String(revision),
                 String(story["event_seq"] as? Int ?? 0), try encode(publishers), keys,
                 ReaderQuery.folded(terms).replacingOccurrences(of: "\0", with: " ")])
    }

    func readerPage(_ query: ReaderQuery) throws -> ReaderPage {
        guard [query.text, query.source].allSatisfy({ $0.unicodeScalars.count <= 300 && !$0.contains("\0") }),
              (query.currentIDs?.count ?? 0) <= 1000 else { throw LibraryFailure.invalid("Filter is too long.") }
        let limit = max(1, min(100, query.limit))
        return try withDB(readOnly: true) { db in
            try Task.checkCancellation()
            var clauses: [String] = [], args: [String] = []
            if let ids = query.currentIDs {
                guard !ids.isEmpty else { return ReaderPage(items: [], next: nil) }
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
            if query.unread { clauses.append("(r.read_revision IS NULL OR c.revision>r.read_revision)") }
            if query.saved { clauses.append("json_extract(e.payload,'$.bookmarked')=1") }
            if query.following || query.updatesOnly { clauses.append("r.followed_at IS NOT NULL") }
            if query.updatesOnly { clauses.append("c.event_seq>r.follow_seen_seq") }
            let group: String
            switch query.sort {
            case .latest: group = "''"
            case .source: group = "c.source"
            case .desk: group = "c.desk"
            }
            if let cursor = query.cursor {
                clauses.append("(\(group)>? OR (\(group)=? AND (c.sort_at<? OR (c.sort_at=? AND c.story_id>?))))")
                args += [cursor.group, cursor.group, String(cursor.time), String(cursor.time), cursor.id]
            }
            let filter = clauses.isEmpty ? "1" : clauses.joined(separator: " AND ")
            let ordering = query.sort == .latest ? "" : group + ","
            let rows = try run(db, """
                SELECT s.payload,json_extract(e.payload,'$.version'),json_extract(e.payload,'$.bookmarked'),
                       r.read_revision,r.read_at,r.followed_at,r.follow_seen_seq,printf('%!.17g',c.sort_at),\(group),c.story_id
                  FROM reader_catalog c JOIN stories s ON s.id=c.story_id
                  LEFT JOIN editorial e ON e.story_id=c.story_id
                  LEFT JOIN reader_story_state r ON r.story_id=c.story_id
                 WHERE \(filter) ORDER BY \(ordering)c.sort_at DESC,c.story_id LIMIT ?
                """, args + [String(limit + 1)])
            let items = try rows.prefix(limit).map { row in
                try Task.checkCancellation()
                return try ReaderItem(row: row, store: self)
            }
            return ReaderPage(items: items, next: rows.count > limit ? items.last?.cursor : nil)
        }
    }

    func readerCounts(currentIDs: Set<String> = []) throws -> ReaderCounts {
        try withDB(readOnly: true) { db in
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
                            AND json_extract(e.payload,'$.bookmarked')=1)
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
                                updates: values[2], alerts: values[3], hidden: hidden)
        }
    }

    /// The confirmation sheet pins the visible IDs and revisions. Abort the
    /// entire page if a refresh or repair changed any of the selected stories.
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
