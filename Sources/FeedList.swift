import Foundation
import Darwin

/// A local OPML file proposes public feed addresses. It is never itself a
/// subscription, a remote include or a source of credentials.
struct FeedList: Identifiable, Sendable {
    enum Issue: LocalizedError {
        case input, malformed, limit, output, empty
        var errorDescription: String? {
            switch self {
            case .input: return "Choose a local, regular OPML file up to 1 MiB."
            case .malformed: return "Choose an OPML list with a body and UTF-8 text. DTDs and document entities are unsupported."
            case .limit: return "This list is too large or deeply nested. Split it into smaller files and try again."
            case .output: return "Couldn’t save the feed list. Choose a new name in a writable folder."
            case .empty: return "Select one or more feeds to import."
            }
        }
    }

    let id = UUID()
    let feeds: [CustomFeed]
    let duplicates: Int
    let invalid: Int
    private static let byteLimit = 1_048_576

    static func read(_ file: URL, excluding existing: [CustomFeed]) throws -> Self {
        guard file.isFileURL else { throw Issue.input }
        let fd = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw Issue.input }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_size > 0, info.st_size <= byteLimit else { throw Issue.input }
        var data = Data()
        while data.count <= byteLimit, let part = try handle.read(upToCount: 64 * 1024), !part.isEmpty {
            data.append(part)
        }
        guard data.count == info.st_size else { throw Issue.input }
        return try parse(data, excluding: existing)
    }

    static func parse(_ data: Data, excluding existing: [CustomFeed] = []) throws -> Self {
        guard data.count <= byteLimit else { throw Issue.limit }
        do { try FeedXML.check(data, strict: true) } catch { throw Issue.malformed }
        let delegate = OutlineReader(excluding: existing)
        let xml = XMLParser(data: data)
        xml.delegate = delegate
        xml.shouldResolveExternalEntities = false
        xml.externalEntityResolvingPolicy = .never
        let parsed = xml.parse()
        if let error = delegate.issue { throw error }
        guard parsed, delegate.hasBody, delegate.elements.isEmpty else { throw Issue.malformed }
        return Self(feeds: delegate.feeds, duplicates: delegate.duplicates, invalid: delegate.invalid)
    }

    static func encode(_ feeds: [CustomFeed]) -> Data {
        func escape(_ raw: String) -> String {
            raw.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "\"", with: "&quot;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
        }
        var text = [
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>", "<opml version=\"2.0\">",
            "  <head><title>WireShadows feeds</title></head>", "  <body>"
        ]
        for desk in CustomFeed.desks {
            let group = feeds.filter { $0.desk == desk }
            guard !group.isEmpty else { continue }
            text.append("    <outline text=\"\(escape(desk.title))\">")
            for feed in group {
                text.append("      <outline type=\"rss\" text=\"\(escape(feed.label))\" xmlUrl=\"\(escape(feed.url))\"/>")
            }
            text.append("    </outline>")
        }
        text += ["  </body>", "</opml>", ""]
        return Data(text.joined(separator: "\n").utf8)
    }

    static func save(_ feeds: [CustomFeed], to url: URL) throws {
        guard url.isFileURL, !feeds.isEmpty else { throw Issue.output }
        do { try PrivateExport.write(encode(feeds), to: url) }
        catch { throw Issue.output }
    }
}

private final class OutlineReader: NSObject, XMLParserDelegate {
    var issue: FeedList.Issue?
    var hasBody = false
    var elements: [String] = []
    var feeds: [CustomFeed] = []
    var duplicates = 0
    var invalid = 0
    private var desks: [Desk] = []
    private var known: Set<String>
    private var count = 0

    init(excluding existing: [CustomFeed]) {
        known = Set(existing.map(\.url)).union(FeedRegistry.builtIns.map(\.address))
    }

    private func refuse(_ parser: XMLParser) { issue = .malformed; parser.abortParsing() }
    func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) { refuse(parser) }
    func parser(_ parser: XMLParser, foundExternalEntityDeclarationWithName name: String, publicID: String?, systemID: String?) { refuse(parser) }
    func parser(_ parser: XMLParser, foundUnparsedEntityDeclarationWithName name: String, publicID: String?, systemID: String?, notationName: String?) { refuse(parser) }
    func parser(_ parser: XMLParser, foundElementDeclarationWithName elementName: String, model: String) { refuse(parser) }
    func parser(_ parser: XMLParser, foundAttributeDeclarationWithName attributeName: String, forElement elementName: String, type: String?, defaultValue: String?) { refuse(parser) }
    func parser(_ parser: XMLParser, foundNotationDeclarationWithName name: String, publicID: String?, systemID: String?) { refuse(parser) }
    func parser(_ parser: XMLParser, resolveExternalEntityName name: String, systemID: String?) -> Data? { refuse(parser); return nil }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        func stop(_ reason: FeedList.Issue) {
            issue = reason
            parser.abortParsing()
        }
        let tag = name.lowercased()
        count += 1
        guard elements.count < 32, count <= 2048 else { return stop(.limit) }
        if elements.isEmpty && tag != "opml" { return stop(.malformed) }
        if elements.count == 1 && tag == "body" {
            guard !hasBody else { return stop(.malformed) }
            hasBody = true
        }
        let parent = desks.last ?? .world
        elements.append(tag)
        desks.append(parent)
        guard tag == "outline", elements.count >= 3, elements[1] == "body",
              elements.dropFirst(2).allSatisfy({ $0 == "outline" }) else { return }
        let label = (attributes["text"] ?? attributes["title"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let urls = attributes.filter { $0.key.lowercased() == "xmlurl" }
        if urls.isEmpty {
            if let desk = CustomFeed.desks.first(where: {
                $0.title.caseInsensitiveCompare(label) == .orderedSame ||
                $0.rawValue.caseInsensitiveCompare(label) == .orderedSame
            }) { desks[desks.count - 1] = desk }
            return
        }
        guard feeds.count + duplicates + invalid < 500 else { return stop(.limit) }
        guard urls.count == 1, let address = urls.first?.value,
              let canonical = try? CustomFeed.address(address),
              let host = URL(string: canonical)?.host,
              let feed = try? CustomFeed(label: label.isEmpty ? host : label, url: canonical, desk: parent)
        else { invalid += 1; return }
        guard known.insert(feed.url).inserted else { duplicates += 1; return }
        feeds.append(feed)
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        _ = elements.popLast()
        _ = desks.popLast()
    }
}
