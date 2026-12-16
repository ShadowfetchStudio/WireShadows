import Foundation

enum RSSClient {
    typealias Request = @Sendable (FeedSource, String?, String?) async throws -> ConditionalResponse

    private static func response(for feed: FeedSource, etag: String?, modified: String?) async throws -> ConditionalResponse {
        if feed.userAdded {
            return try await PublicFeedTransport.fetch(feed.url, etag: etag, modified: modified)
        }
        guard let url = URL(string: feed.url) else { throw URLError(.badURL) }
        return try await Net.dataConditional(
            from: url, etag: etag, lastModified: modified,
            accept: "application/rss+xml, application/atom+xml, application/xml, text/xml, */*")
    }

    static func fetch(desk: Desk, lookbackHours: Double, maxItems: Int, store: FreshnessStore,
                      feeds: [FeedSource]? = nil, preview: Bool = false, request: Request? = nil) async -> DeskResult {
        let sources = feeds ?? FeedRegistry.feeds(for: desk)
        var combined = DeskResult(desk: desk, articles: [], skippedOld: 0, skippedDup: 0, sourceErrors: [])
        var batches = [[DeskResult]](repeating: [], count: sources.count)
        // The engine executes desks concurrently. Bound additional work inside
        // each desk and restore registry order before deciding which ties win.
        await withTaskGroup(of: (Int, [DeskResult]).self) { group in
            for (index, feed) in sources.enumerated() {
                if Task.isCancelled { group.cancelAll(); break }
                if index >= 2, let (slot, result) = await group.next() { batches[slot] = result }
                group.addTask {
                    let result = await store.health.run(key: feed.key(for: desk), source: feed.label + " · " + desk.title, desk: desk) {
                        [await collect(feed: feed, desk: desk, lookbackHours: lookbackHours, maxItems: maxItems,
                                       store: store, preview: preview, request: request)]
                    }
                    return (index, result)
                }
            }
            for await (slot, result) in group { batches[slot] = result }
        }
        var seen = Set<String>()
        for result in batches.joined() {
            combined.skippedOld += result.skippedOld
            combined.skippedDup += result.skippedDup
            combined.sourceErrors += result.sourceErrors
            combined.sourceChecks += result.sourceChecks
            combined.cacheUpdates += result.cacheUpdates
            for article in result.articles {
                let key = (article.extra["provider"] ?? "direct") + "\n" + article.url
                if seen.insert(key).inserted { combined.articles.append(article) }
                else { combined.skippedDup += 1 }
            }
        }
        combined.articles.sort { ($0.published ?? .distantPast) > ($1.published ?? .distantPast) }
        combined.articles = Array(combined.articles.prefix(maxItems))
        return combined
    }

    private static func collect(feed: FeedSource, desk: Desk, lookbackHours: Double, maxItems: Int,
                                store: FreshnessStore, preview: Bool, request: Request?) async -> DeskResult {
        var result = DeskResult(desk: desk, articles: [], skippedOld: 0, skippedDup: 0, sourceErrors: [])
        do {
            try Task.checkCancellation()
            let key = feed.userAdded ? "feed:" + SourceHealth.identity(feed.url) : feed.url
            let cached = store.feedCache(key)
            let document = preview ? nil : store.feedDocument(key)
            let etag = document == nil ? nil : cached.etag
            let modified = document == nil ? nil : cached.lastModified
            let res: ConditionalResponse
            if let request {
                res = try await request(feed, etag, modified)
            } else {
                res = try await response(for: feed, etag: etag, modified: modified)
            }
            try Task.checkCancellation()
            let items: [RSSItem], observedAt: Date
            if res.notModified {
                guard let document else { throw URLError(.cannotParseResponse) }
                items = try RSSItem.restore(document.data)
                observedAt = document.observedAt
            } else {
                items = try RSSParser.parseChecked(data: res.data, strict: feed.userAdded)
                let snapshot = try RSSItem.snapshot(items)
                if let document, document.data == snapshot || document.data == res.data {
                    observedAt = document.observedAt
                } else { observedAt = Date() }
                if !preview && snapshot.count <= RSSParser.byteLimit {
                    result.cacheUpdates = [FeedCacheUpdate(url: key, etag: res.etag, lastModified: res.lastModified,
                                                           body: snapshot, observedAt: observedAt)]
                }
            }
            var urls = Set<String>(), rejected = 0
            var candidates: [(RSSItem, String, Date?)] = []
            for item in items {
                try Task.checkCancellation()
                guard ArticleURL.validated(item.link) != nil,
                      !feed.userAdded || CustomFeed.permittedLink(item.link) else { rejected += 1; continue }
                let link = CanonicalURL.fingerprint(item.link)
                guard !link.isEmpty, !link.contains("news.google.com"), !item.title.isEmpty else { continue }
                guard urls.insert(link).inserted else { result.skippedDup += 1; continue }
                let published = DateStamp.parse(item.date)
                if !preview && !store.isWithinLookback(published ?? observedAt, hours: lookbackHours) {
                    result.skippedOld += 1
                    continue
                }
                candidates.append((item, link, published))
            }
            if feed.userAdded && urls.isEmpty { throw CustomFeed.Issue.empty }
            candidates.sort { ($0.2 ?? .distantPast) > ($1.2 ?? .distantPast) }
            let stamp = observedAt.ISO8601Format()
            var extra = ["observed_at": stamp]
            if feed.userAdded { extra["provider"] = "feed." + SourceHealth.identity(feed.url) }
            for (item, link, published) in candidates.prefix(maxItems) {
                let tags = Hashtagger.tags(desk: desk, title: item.title)
                let (tweet, chars) = Hashtagger.tweet(title: item.title, url: link, tags: tags)
                let id = FreshnessStore.articleID(url: link, fallback: item.title)
                result.articles.append(Article(id: id, desk: desk, title: item.title, url: link,
                    source: feed.label, published: published, summary: item.summary, tweet: tweet,
                    tweetChars: chars, hashtags: tags, extra: extra))
            }
            if rejected > 0 {
                result.sourceErrors.append("\(feed.label) · \(rejected) invalid article links skipped")
                result.sourceChecks = [SourceCheck(source: feed.label, state: "partial", detail: "Invalid article URL skipped")]
            } else {
                result.sourceChecks = [SourceCheck(source: feed.label)]
            }
        } catch {
            let detail: String
            switch error {
            case is PublicFeedTransport.Issue, is CustomFeed.Issue: detail = error.localizedDescription
            case URLError.cannotParseResponse: detail = "Not a supported RSS or Atom document."
            case URLError.dataLengthExceedsMaximum: detail = "Feed size limit exceeded."
            case is CancellationError: detail = "Check cancelled."
            default: detail = "Feed request or parsing failed."
            }
            result.cacheUpdates = []
            result.sourceErrors = ["\(feed.label) · \(detail)"]
            result.sourceChecks = [SourceCheck(source: feed.label, state: "unavailable", detail: detail)]
        }
        return result
    }
}

struct RSSItem: Codable, Sendable {
    var title = ""
    var link = ""
    var summary = ""
    var date = ""

    mutating func clean() {
        func plain(_ text: String, limit: Int) -> String {
            let safe = HTMLText.strip(text).unicodeScalars.filter {
                !CharacterSet.controlCharacters.contains($0) && !$0.properties.isBidiControl
            }
            return String(safe.prefix(limit))
        }
        title = plain(title, limit: 480)
        summary = plain(summary, limit: 600)
        if date.utf8.count > 128 { date = "" }
        if link.utf8.count > 8192 { link = "" }
    }

    // Conditional requests need the last list of reports on HTTP 304. New
    // records store only normalized fields, never the original embedded HTML.
    private static let prefix = Data("WireShadows RSS 1\n".utf8)
    static func snapshot(_ items: [RSSItem]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return prefix + (try encoder.encode(items))
    }

    static func restore(_ data: Data) throws -> [RSSItem] {
        guard data.count <= RSSParser.byteLimit else { throw URLError(.dataLengthExceedsMaximum) }
        guard data.starts(with: prefix) else { return try RSSParser.parseChecked(data: data) }
        let items = try JSONDecoder().decode([Self].self, from: data.dropFirst(prefix.count))
        guard items.count <= 2000, items.allSatisfy({
            $0.title.unicodeScalars.count <= 480 && $0.summary.unicodeScalars.count <= 600 &&
            $0.date.utf8.count <= 128 && $0.link.utf8.count <= 8192
        }) else { throw URLError(.cannotParseResponse) }
        return items
    }
}

final class RSSParser: NSObject, XMLParserDelegate {
    static let byteLimit = 4 * 1024 * 1024
    private var items: [RSSItem] = []
    private var current = RSSItem()
    private var inItem = false
    private var depth = 0
    private var itemDepth = 0
    private var field: String?
    private var fieldDepth = 0
    private var text = ""
    private var validRoot = false
    private var rejected = false
    private var nodes = 0
    private var hasSummary = false
    private var clipped = false

    static func parse(data: Data) -> [RSSItem] { (try? parseChecked(data: data)) ?? [] }

    static func parseChecked(data: Data, strict: Bool = false) throws -> [RSSItem] {
        guard data.count <= byteLimit else { throw URLError(.dataLengthExceedsMaximum) }
        try FeedXML.check(data, strict: strict)
        let parser = RSSParser(), xml = XMLParser(data: data)
        xml.delegate = parser
        xml.shouldResolveExternalEntities = false
        xml.externalEntityResolvingPolicy = .never
        guard xml.parse(), parser.validRoot, !parser.rejected, parser.depth == 0 else { throw URLError(.cannotParseResponse) }
        return parser.items
    }

    // Feeds never need a DTD. If a declaration gets past FeedXML.check, stop
    // before the parser can define or load anything.
    private func refuse(_ parser: XMLParser) { rejected = true; parser.abortParsing() }
    func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) { refuse(parser) }
    func parser(_ parser: XMLParser, foundExternalEntityDeclarationWithName name: String, publicID: String?, systemID: String?) { refuse(parser) }
    func parser(_ parser: XMLParser, foundUnparsedEntityDeclarationWithName name: String, publicID: String?, systemID: String?, notationName: String?) { refuse(parser) }
    func parser(_ parser: XMLParser, foundElementDeclarationWithName elementName: String, model: String) { refuse(parser) }
    func parser(_ parser: XMLParser, foundAttributeDeclarationWithName attributeName: String, forElement elementName: String, type: String?, defaultValue: String?) { refuse(parser) }
    func parser(_ parser: XMLParser, foundNotationDeclarationWithName name: String, publicID: String?, systemID: String?) { refuse(parser) }
    func parser(_ parser: XMLParser, resolveExternalEntityName name: String, systemID: String?) -> Data? { refuse(parser); return nil }

    private func name(_ value: String) -> String { value.lowercased().split(separator: ":").last.map(String.init) ?? "" }
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let tag = name(elementName)
        if depth == 0 { validRoot = ["rss", "feed", "rdf"].contains(tag) }
        depth += 1
        nodes += 1
        if depth > 64 || nodes > 100_000 || !validRoot || Task.isCancelled {
            rejected = true; parser.abortParsing(); return
        }
        if !inItem && (tag == "item" || tag == "entry") {
            guard items.count < 2000 else { rejected = true; parser.abortParsing(); return }
            inItem = true; itemDepth = depth; current = RSSItem(); field = nil
            hasSummary = false
        }
        guard inItem else { return }
        if depth == itemDepth + 1, tag == "link", let href = attributeDict["href"],
            ["", "alternate"].contains(attributeDict["rel"] ?? ""),
            ["", "text/html", "application/xhtml+xml"].contains(attributeDict["type"] ?? "") {
            current.link = href
        }
        if field == nil && depth == itemDepth + 1 && ["title", "link", "guid", "id", "description", "summary", "content", "encoded", "pubdate", "published", "updated", "date"].contains(tag) {
            field = tag; fieldDepth = depth; text = ""; clipped = false
        }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard field != nil, !clipped else { return }
        let remaining = 16_384 - text.utf8.count
        if string.utf8.count <= remaining {
            text += string
        } else {
            text += String(decoding: string.utf8.prefix(remaining), as: UTF8.self)
            clipped = true
        }
    }
    func parser(_ parser: XMLParser, foundCDATA data: Data) {
        if let string = String(data: data, encoding: .utf8) { self.parser(parser, foundCharacters: string) }
    }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let tag = name(elementName)
        if let field, depth == fieldDepth {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch field {
            case "title": current.title = value
            case "link": if !clipped && !value.isEmpty { current.link = value }
            case "guid", "id": if !clipped && current.link.isEmpty && value.hasPrefix("http") { current.link = value }
            case "description", "summary":
                if !value.isEmpty { current.summary = value; hasSummary = true }
            case "content", "encoded": if !hasSummary && current.summary.isEmpty { current.summary = value }
            case "pubdate", "published", "updated", "date": if current.date.isEmpty { current.date = value }
            default: break
            }
            self.field = nil; text = ""
        } else if field != nil && ["p", "div", "br"].contains(tag) { self.parser(parser, foundCharacters: " ") }
        if depth == itemDepth && (tag == "item" || tag == "entry") {
            current.clean()
            if !current.title.isEmpty { items.append(current) }
            inItem = false; field = nil
        }
        depth -= 1
    }
}

enum FeedXML {
    /// Built-in feeds may use any of these. Each keeps ASCII markup as single
    /// ASCII bytes, so the byte gate below sees every "<!DOCTYPE" or "<!ENTITY".
    /// Encodings such as UTF-7 and EBCDIC spell markup with other bytes.
    private static let asciiCompatible: Set<String> = [
        "utf-8", "utf8", "us-ascii", "ascii", "iso-8859-1", "iso-8859-2", "iso-8859-3", "iso-8859-4",
        "iso-8859-5", "iso-8859-6", "iso-8859-7", "iso-8859-8", "iso-8859-9", "iso-8859-10",
        "iso-8859-13", "iso-8859-14", "iso-8859-15", "iso-8859-16", "latin1", "latin-1",
        "windows-1250", "windows-1251", "windows-1252", "windows-1253", "windows-1254",
        "windows-1255", "windows-1256", "windows-1257", "windows-1258", "koi8-r", "koi8-u",
        "shift_jis", "euc-jp", "euc-kr", "gb2312", "gbk", "gb18030", "big5"
    ]

    /// OPML and custom feeds use UTF-8. Reject declarations before the
    /// parser has an opportunity to process entities or read external files.
    static func check(_ data: Data, strict: Bool) throws {
        guard !data.contains(0), data.range(of: Data("<!DOCTYPE".utf8)) == nil,
              data.range(of: Data("<!ENTITY".utf8)) == nil else { throw URLError(.cannotParseResponse) }
        // The byte gate only holds when markup is ASCII, so the document must
        // open with an ASCII "<" and declare an ASCII-compatible encoding.
        var body = data[...]
        if body.starts(with: [0xEF, 0xBB, 0xBF]) { body = body.dropFirst(3) }
        body = body.drop(while: { [0x20, 0x09, 0x0D, 0x0A].contains($0) })
        guard body.first == UInt8(ascii: "<") else { throw URLError(.cannotParseResponse) }
        if strict { guard String(data: data, encoding: .utf8) != nil else { throw URLError(.cannotParseResponse) } }
        guard String(decoding: body.prefix(5), as: UTF8.self).lowercased() == "<?xml" else { return }
        let declaration = String(decoding: body.prefix(512), as: UTF8.self).lowercased()
        guard let end = declaration.range(of: "?>") else { throw URLError(.cannotParseResponse) }
        let header = String(declaration[..<end.lowerBound])
        guard header.contains("encoding") else { return }
        guard let match = header.range(of: #"encoding\s*=\s*["'][a-z0-9._:-]+["']"#, options: .regularExpression)
        else { throw URLError(.cannotParseResponse) }
        let name = header[match].split(whereSeparator: { $0 == "\"" || $0 == "'" }).dropFirst().first.map(String.init) ?? ""
        guard strict ? ["utf-8", "utf8", "us-ascii"].contains(name) : asciiCompatible.contains(name)
        else { throw URLError(.cannotParseResponse) }
    }
}
