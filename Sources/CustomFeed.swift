import Foundation
import WireFeedTransport

/// Only validated public addresses are persisted. Re-check each record on load
/// so an edited preference cannot silently change the allowed URL vocabulary.
struct CustomFeed: Codable, Equatable, Identifiable, Sendable {
    enum Issue: LocalizedError {
        case label, address, desk, duplicate, capacity, empty, paused, changed
        var errorDescription: String? {
            switch self {
            case .label: return "Use a short source name with up to 60 characters."
            case .address: return "Enter a public HTTPS feed URL with a domain and no credentials, private tokens, fragment or custom port."
            case .desk: return "Choose a desk that accepts RSS or Atom."
            case .duplicate: return "This feed is already in Sources. Check its existing settings."
            case .capacity: return "You can add up to 50 feeds. Remove one before adding another."
            case .empty: return "The feed has no readable headlines with public web links. Check its format or try the final feed URL."
            case .paused: return "This source is in a retry delay or is already being checked."
            case .changed: return "This source changed. Reopen it and preview the feed again."
            }
        }
    }

    static let maximum = 50
    static let desks = Desk.allCases.filter { !FeedRegistry.feeds(for: $0).isEmpty }
    let label: String
    let url: String
    let desk: Desk
    var id: String { source.id }
    var source: RegisteredSource {
        let host = URL(string: url)?.host ?? ""
        let name = label.caseInsensitiveCompare(host) == .orderedSame ? host : label + " · " + host
        return RegisteredSource(desk: desk, name: name, address: url, rss: true, userAdded: true)
    }

    init(label: String, url: String, desk: Desk) throws {
        let clean = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...60).contains(clean.unicodeScalars.count), !clean.unicodeScalars.contains(where: {
            CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0)
                || $0.properties.isBidiControl
        }) else { throw Issue.label }
        guard Self.desks.contains(desk) else { throw Issue.desk }
        self.label = clean
        self.desk = desk
        self.url = try Self.address(url.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func address(_ raw: String) throws -> String {
        guard raw.utf8.count <= 2048, let url = ArticleURL.validated(raw),
              let host = url.host?.lowercased(), isDomain(host),
              url.scheme?.lowercased() == "https", url.port == nil || url.port == 443,
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.fragment == nil, !parts.path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." })
        else { throw Issue.address }
        let keys: Set<String> = ["feed", "format", "category", "topic", "section", "lang", "type",
                                 "tag", "id", "limit", "page", "output", "hl", "gl", "ceid", "q"]
        for item in parts.queryItems ?? [] {
            guard keys.contains(item.name.lowercased()), let value = item.value, value.utf8.count <= 120,
                  !value.contains("@"), !value.contains("://") else { throw Issue.address }
        }
        parts.scheme = "https"
        parts.host = host
        parts.port = nil
        if parts.path.isEmpty { parts.path = "/" }
        guard let canonical = parts.url?.absoluteString else { throw Issue.address }
        return canonical
    }

    static func isDomain(_ host: String) -> Bool {
        let labels = host.lowercased().split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, host.count <= 180, let tld = labels.last, tld.count >= 2,
              tld.allSatisfy({ $0.isASCII && $0.isLetter }) || tld.hasPrefix("xn--"),
              !["local", "localhost", "internal", "home", "lan", "invalid", "arpa", "onion",
                "example", "test", "localdomain"].contains(tld) else { return false }
        return labels.allSatisfy { label in
            (1...63).contains(label.count) && label.first != "-" && label.last != "-"
                && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
    }

    static func permittedLink(_ raw: String) -> Bool {
        guard let url = ArticleURL.validated(raw), let host = url.host, isDomain(host) else { return false }
        return url.port == nil || (url.scheme?.lowercased() == "https" ? url.port == 443 : url.port == 80)
    }

    static func validate(_ feed: Self, against saved: [Self], replacing id: String?) throws {
        if let id, !saved.contains(where: { $0.id == id }) { throw Issue.changed }
        guard id != nil || saved.count < maximum else { throw Issue.capacity }
        guard !FeedRegistry.builtIns.contains(where: { $0.address == feed.url }),
              !saved.contains(where: { $0.id != id && $0.url == feed.url }) else { throw Issue.duplicate }
    }

    static func load(_ data: Data?) -> [Self] {
        guard let data, data.count <= 256 * 1024,
              let rows = try? JSONDecoder().decode([CustomFeed].self, from: data) else { return [] }
        var saved: [Self] = []
        for row in rows.prefix(maximum) {
            guard let feed = try? Self(label: row.label, url: row.url, desk: row.desk),
                  (try? validate(feed, against: saved, replacing: nil)) != nil else { continue }
            saved.append(feed)
        }
        return saved
    }
}

/// Public feeds have a separate, bounded, credential-free client. The existing
/// connectors keep their explicit local or authenticated connection policies.
enum PublicFeedTransport {
    enum Issue: LocalizedError {
        case blocked, tooLarge, timeout, certificate, transport, status(Int)
        var errorDescription: String? {
            switch self {
            case .blocked: return "Feed connections require a public network address."
            case .tooLarge: return "The feed exceeds the 4 MiB size limit or its headers are too large."
            case .timeout: return "The feed took too long to respond."
            case .certificate: return "The feed’s server identity could not be verified."
            case .transport: return "Couldn’t connect to the public feed."
            case .status(300..<400): return "This feed redirects. Enter its final HTTPS address."
            case .status(429): return "The publisher asked us to slow down. Try again later."
            case .status(let code): return "Feed request returned HTTP \(code)."
            }
        }
    }

    private static let queue: OperationQueue = {
        let result = OperationQueue()
        result.name = "ai.shadowfetch.wireshadows.public-feeds"
        result.qualityOfService = .utility
        result.maxConcurrentOperationCount = 4
        return result
    }()

    // Only cancellation crosses threads during a transfer. The C flag is atomic.
    private final class Transfer: @unchecked Sendable {
        let ref: OpaquePointer
        init() throws {
            guard let pointer = ws_feed_create() else { throw Issue.transport }
            ref = pointer
        }
        deinit { ws_feed_destroy(ref) }
        func cancel() { ws_feed_cancel(ref) }
        func get(_ address: String, etag: String?, modified: String?, deadline: TimeInterval?) throws -> (ConditionalResponse?, Int, String?) {
            var milliseconds = 0
            if let deadline {
                let remaining = deadline - ProcessInfo.processInfo.systemUptime
                guard remaining >= 0.001 else { throw Issue.timeout }
                milliseconds = Int(min(14, remaining) * 1000)
            }
            let code = ws_feed_get(ref, address, UserAgent.current, etag ?? "", modified ?? "", milliseconds)
            switch code {
            case Int32(WS_FEED_ADDRESS.rawValue): throw Issue.blocked
            case Int32(WS_FEED_SIZE.rawValue): throw Issue.tooLarge
            case Int32(WS_FEED_TIMED_OUT.rawValue): throw Issue.timeout
            case Int32(WS_FEED_CANCELLED.rawValue): throw CancellationError()
            case Int32(WS_FEED_CERTIFICATE.rawValue): throw Issue.certificate
            case ...0: throw Issue.transport
            default: break
            }
            func field(_ value: UnsafePointer<CChar>?) -> String? {
                guard let value, value.pointee != 0 else { return nil }
                return String(validatingCString: value)
            }
            guard code == 200 || code == 304 else { return (nil, Int(code), field(ws_feed_retry_after(ref))) }
            let length = ws_feed_length(ref)
            guard let bytes = ws_feed_data(ref), length <= 4 * 1024 * 1024 else { throw Issue.tooLarge }
            return (ConditionalResponse(notModified: code == 304, data: Data(bytes: bytes, count: length),
                etag: field(ws_feed_etag(ref)), lastModified: field(ws_feed_modified(ref))), Int(code), nil)
        }
    }

    static func fetch(_ raw: String, etag: String? = nil, modified: String? = nil) async throws -> ConditionalResponse {
        try await run(CustomFeed.address(raw), etag: etag, modified: modified, deadline: nil)
    }

    static func redirected(_ target: URL, remaining: TimeInterval) async throws -> ConditionalResponse {
        guard remaining > 0 else { throw Issue.timeout }
        return try await run(target.absoluteString, etag: nil, modified: nil,
                             deadline: ProcessInfo.processInfo.systemUptime + remaining)
    }

    private static func run(_ address: String, etag: String?, modified: String?,
                            deadline: TimeInterval?) async throws -> ConditionalResponse {
        try Task.checkCancellation()
        try SourceAttempt.current?.check()
        let transfer = try Transfer()
        let result = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.addOperation {
                    continuation.resume(with: Result { try transfer.get(address, etag: etag, modified: modified, deadline: deadline) })
                }
            }
        } onCancel: { transfer.cancel() }
        try Task.checkCancellation()
        guard let response = result.0 else {
            if deadline != nil { throw HTTPTransport.Failure(status: result.1, retryAfter: result.2) }
            SourceAttempt.current?.record("http_\(result.1)", retryAfter: result.2)
            throw Issue.status(result.1)
        }
        return response
    }
}
