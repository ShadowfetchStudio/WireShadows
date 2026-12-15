import Foundation

/// Manual connectivity smoke test. No profiles, article text, requests to
/// user-entered addresses or credentials. Run separately from the offline suite.
@main
struct SmokeFeed {
    static func main() async throws {
        for label in ["Federal Reserve releases", "NASA"] {
            guard let feed = FeedRegistry.builtIns.first(where: { $0.name == label }),
                  let url = URL(string: feed.address) else { continue }
            do {
                let raw = try await Net.dataConditional(from: url, etag: nil, lastModified: nil)
                let items = try RSSParser.parseChecked(data: raw.data)
                print("\(label) • built-in • \(items.count) parsed entries")
            } catch { print("\(label) • built-in • \(error.localizedDescription)") }
            do {
                let raw = try await PublicFeedTransport.fetch(feed.address)
                let items = try RSSParser.parseChecked(data: raw.data, strict: true)
                let valid = items.filter { CustomFeed.permittedLink($0.link) }
                print("\(label) • public HTTPS • \(valid.count) valid entries")
            } catch { print("\(label) • public HTTPS • \(error.localizedDescription)") }
        }
    }
}
