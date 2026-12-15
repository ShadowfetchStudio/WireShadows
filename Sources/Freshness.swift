import Foundation
import SQLite3
import CryptoKit

final class FreshnessStore: @unchecked Sendable {
    private let lock = NSLock()
    private let path: URL
    private let configure: ((OpaquePointer) -> Void)?
    private var handle: OpaquePointer?
    private var attempted = false
    let health: SourceHealth

    /// The connection opens on first use, under the lock, so creating the
    /// store on the main actor never performs file or database I/O.
    private var db: OpaquePointer? {
        if !attempted {
            attempted = true
            handle = Self.open(path, configure: configure)
        }
        return handle
    }

    init(path: URL, configure: ((OpaquePointer) -> Void)? = nil) {
        self.path = path
        self.configure = configure
        health = SourceHealth(path: path.deletingLastPathComponent().appendingPathComponent("source-health.sqlite"))
    }

    private static func open(_ path: URL, configure: ((OpaquePointer) -> Void)?) -> OpaquePointer? {
        do { try AppPaths.prepareDatabase(path) } catch { return nil }
        var handle: OpaquePointer?
        guard sqlite3_open(path.path, &handle) == SQLITE_OK, let opened = handle else {
            if let handle { sqlite3_close(handle) }
            return nil
        }
        sqlite3_busy_timeout(opened, 5000)
        // A connection whose schema could not be created is useless and would
        // fail every later write silently. Close it and run without the cache.
        let schema = """
            PRAGMA trusted_schema=OFF;
            PRAGMA journal_mode=WAL;
            PRAGMA synchronous=NORMAL;
            CREATE TABLE IF NOT EXISTS seen (
                id TEXT PRIMARY KEY,
                url TEXT,
                title TEXT,
                desk TEXT,
                seen_at REAL
            );
            CREATE INDEX IF NOT EXISTS idx_seen_at ON seen(seen_at);
            CREATE TABLE IF NOT EXISTS quotes (
                symbol TEXT PRIMARY KEY,
                payload TEXT,
                updated_at REAL
            );
            CREATE TABLE IF NOT EXISTS feed_documents (url TEXT PRIMARY KEY, body TEXT NOT NULL, observed_at REAL NOT NULL);
            CREATE TABLE IF NOT EXISTS feed_cache (
                url TEXT PRIMARY KEY,
                etag TEXT,
                last_modified TEXT,
                updated_at REAL
            );
            """
        guard sqlite3_exec(opened, schema, nil, nil, nil) == SQLITE_OK else {
            sqlite3_close(opened)
            return nil
        }
        configure?(opened)
        return opened
    }

    /// True while the long-lived connection holds an open transaction. Every
    /// public method must leave this false, or later writes are silently lost.
    var isInTransaction: Bool {
        lock.lock(); defer { lock.unlock() }
        guard let db else { return false }
        return sqlite3_get_autocommit(db) == 0
    }

    /// End a transaction that failed. Never leave the connection inside one.
    private func abandonTransaction() {
        guard let db else { return }
        if sqlite3_get_autocommit(db) == 0 { sqlite3_exec(db, "ROLLBACK", nil, nil, nil) }
    }

    deinit {
        if let handle { sqlite3_close(handle) }
    }

    func hasSeen(_ id: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard db != nil else { return false }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT 1 FROM seen WHERE id = ? LIMIT 1", -1, &stmt, nil) == SQLITE_OK else {
            return false
        }
        bind(stmt, 1, id)
        return sqlite3_step(stmt) == SQLITE_ROW
    }

    func mark(id: String, url: String, title: String, desk: String) {
        lock.lock()
        defer { lock.unlock() }
        exec(
            "INSERT OR REPLACE INTO seen(id, url, title, desk, seen_at) VALUES (?,?,?,?,?)",
            bind: { stmt in
                self.bind(stmt, 1, id)
                self.bind(stmt, 2, url)
                self.bind(stmt, 3, title)
                self.bind(stmt, 4, desk)
                sqlite3_bind_double(stmt, 5, Date().timeIntervalSince1970)
            }
        )
    }

    /// Record a batch atomically. Returns false, with nothing from the batch
    /// stored and no transaction left open, if any row or the commit fails.
    @discardableResult
    func markBatch(_ items: [(id: String, url: String, title: String, desk: String)]) -> Bool {
        guard !items.isEmpty else { return true }
        lock.lock()
        defer { lock.unlock() }
        guard db != nil, exec("BEGIN IMMEDIATE") else { return false }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(
            db,
            "INSERT OR REPLACE INTO seen(id, url, title, desk, seen_at) VALUES (?,?,?,?,?)",
            -1,
            &stmt,
            nil
        ) == SQLITE_OK else {
            abandonTransaction()
            return false
        }
        let now = Date().timeIntervalSince1970
        for item in items {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            bind(stmt, 1, item.id)
            bind(stmt, 2, item.url)
            bind(stmt, 3, item.title)
            bind(stmt, 4, item.desk)
            sqlite3_bind_double(stmt, 5, now)
            guard sqlite3_step(stmt) == SQLITE_DONE else {
                sqlite3_finalize(stmt)
                abandonTransaction()
                return false
            }
        }
        sqlite3_finalize(stmt)
        guard exec("COMMIT") else {
            // A failed COMMIT (for example SQLITE_BUSY or a deferred constraint)
            // leaves the transaction open on this long-lived connection.
            abandonTransaction()
            return false
        }
        return true
    }

    func pruneSeen(olderThanDays days: Double = 30) {
        lock.lock()
        defer { lock.unlock() }
        let cutoff = Date().timeIntervalSince1970 - days * 86_400
        exec(
            "DELETE FROM seen WHERE seen_at < ?",
            bind: { stmt in
                sqlite3_bind_double(stmt, 1, cutoff)
            }
        )
    }

    func lastQuote(_ symbol: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard db != nil else { return nil }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT payload FROM quotes WHERE symbol = ?", -1, &stmt, nil) == SQLITE_OK else {
            return nil
        }
        bind(stmt, 1, symbol)
        guard sqlite3_step(stmt) == SQLITE_ROW, let c = sqlite3_column_text(stmt, 0) else { return nil }
        return String(cString: c)
    }

    func saveQuote(_ symbol: String, payload: String) {
        lock.lock()
        defer { lock.unlock() }
        exec(
            "INSERT OR REPLACE INTO quotes(symbol, payload, updated_at) VALUES (?,?,?)",
            bind: { stmt in
                self.bind(stmt, 1, symbol)
                self.bind(stmt, 2, payload)
                sqlite3_bind_double(stmt, 3, Date().timeIntervalSince1970)
            }
        )
    }

    func feedCache(_ url: String) -> (etag: String?, lastModified: String?) {
        lock.lock()
        defer { lock.unlock() }
        guard db != nil else { return (nil, nil) }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT etag, last_modified FROM feed_cache WHERE url = ?", -1, &stmt, nil) == SQLITE_OK else {
            return (nil, nil)
        }
        bind(stmt, 1, url)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return (nil, nil) }
        let etag = sqlite3_column_text(stmt, 0).map { String(cString: $0) }
        let lm = sqlite3_column_text(stmt, 1).map { String(cString: $0) }
        return (etag, lm)
    }

    func feedDocument(_ url: String) -> (data: Data, observedAt: Date)? {
        lock.lock(); defer { lock.unlock() }
        guard db != nil else { return nil }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT body,observed_at FROM feed_documents WHERE url=?", -1, &stmt, nil) == SQLITE_OK else { return nil }
        bind(stmt, 1, url)
        guard sqlite3_step(stmt) == SQLITE_ROW, let raw = sqlite3_column_text(stmt, 0),
            let data = Data(base64Encoded: String(cString: raw)) else { return nil }
        return (data, Date(timeIntervalSince1970: sqlite3_column_double(stmt, 1)))
    }

    func saveFeedCache(_ url: String, etag: String?, lastModified: String?, body: Data? = nil, observedAt: Date? = nil) {
        guard body == nil || body!.count <= 4 * 1024 * 1024 else { return }
        lock.lock(); defer { lock.unlock() }
        guard exec("BEGIN IMMEDIATE") else { return }
        let markerSaved = exec("INSERT OR REPLACE INTO feed_cache(url,etag,last_modified,updated_at) VALUES (?,?,?,?)") { stmt in
            self.bind(stmt, 1, url); self.bind(stmt, 2, etag ?? ""); self.bind(stmt, 3, lastModified ?? "")
            sqlite3_bind_double(stmt, 4, Date().timeIntervalSince1970)
        }
        let bodySaved: Bool
        if let body {
            bodySaved = exec("INSERT OR REPLACE INTO feed_documents VALUES (?,?,?)") { stmt in
                self.bind(stmt, 1, url); self.bind(stmt, 2, body.base64EncodedString())
                sqlite3_bind_double(stmt, 3, (observedAt ?? Date()).timeIntervalSince1970)
            }
        } else {
            bodySaved = exec("DELETE FROM feed_documents WHERE url=?") { self.bind($0, 1, url) }
        }
        if !(markerSaved && bodySaved && exec("COMMIT")) { abandonTransaction() }
    }

    func isWithinLookback(_ published: Date?, hours: Double) -> Bool {
        guard let published else { return true }
        return published >= Date().addingTimeInterval(-hours * 3600) && published <= Date().addingTimeInterval(300)
    }

    static func articleID(url: String, fallback: String) -> String {
        let seed = url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? fallback : url
        let canon = CanonicalURL.fingerprint(seed)
        let digest = SHA256.hash(data: Data(canon.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return hex.isEmpty ? fallback : String(hex.prefix(24))
    }

    static func titleTokens(_ title: String) -> Set<String> {
        let stop: Set<String> = [
            "the", "and", "for", "that", "with", "from", "this", "have", "will",
            "are", "was", "were", "has", "had", "into", "over", "after", "says", "said"
        ]
        let words = title.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .filter { $0.count >= 3 && !stop.contains($0) }
        return Set(words)
    }

    static func isNearDuplicateTitle(_ a: Set<String>, _ b: Set<String>, threshold: Double = 0.72) -> Bool {
        guard a.count >= 4, b.count >= 4 else { return false }
        let inter = a.intersection(b).count
        let union = a.union(b).count
        return union > 0 && (Double(inter) / Double(union)) >= threshold
    }

    struct TitleSignature: Equatable {
        private static let grammar: Set<String> = ["a", "an", "the", "not", "never", "no"]
        private static let numbersPattern = try! NSRegularExpression(pattern: "\\d+(?:[.,]\\d+)*")
        private let words: [String]
        private let numbers: [String]

        init?(_ value: String) {
            let text = value.precomposedStringWithCanonicalMapping.lowercased()
            words = text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
                .filter { !Self.grammar.contains($0) }
            guard words.count >= 4 else { return nil }
            numbers = Self.numbersPattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
                Range(match.range, in: text).map { String(text[$0]) }
            }
        }
    }

    static func canGroupTitles(_ a: String, _ b: String) -> Bool {
        guard let left = TitleSignature(a) else { return false }
        return left == TitleSignature(b)
    }

    private func bind(_ stmt: OpaquePointer?, _ idx: Int32, _ value: String) {
        // Bind the full UTF-8 length so an embedded NUL cannot truncate the value.
        sqlite3_bind_text(stmt, idx, value, Int32(value.utf8.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
    }

    @discardableResult private func exec(_ sql: String, bind: ((OpaquePointer?) -> Void)? = nil) -> Bool {
        guard db != nil else { return false }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(stmt) }
        bind?(stmt)
        return sqlite3_step(stmt) == SQLITE_DONE
    }
}
