import Foundation

struct FeedSource: Sendable {
    var url: String
    var label: String
    var userAdded = false

    func key(for desk: Desk) -> String {
        (userAdded ? "custom:rss:" : "direct:rss:") + desk.rawValue + ":" + url
    }
}

struct RegisteredSource: Identifiable, Hashable, Sendable {
    let desk: Desk
    let name: String
    let address: String
    let rss: Bool
    var userAdded = false

    var key: String { feed?.key(for: desk) ?? "direct:" + desk.rawValue }
    var id: String { SourceHealth.identity(key) }
    var host: String { URL(string: address)?.host ?? "" }
    var supportsSourceMute: Bool { rss || desk == .weather || desk == .polymarket }
    func healthID(city: String, symbols: String) -> String {
        switch desk {
        case .weather: return SourceHealth.identity(key + ":" + city)
        case .markets: return SourceHealth.identity(key + ":" + symbols)
        default: return id
        }
    }
    var feed: FeedSource? { rss ? FeedSource(url: address, label: name, userAdded: userAdded) : nil }
}

enum FeedRegistry {
    static let builtIns: [RegisteredSource] = Desk.allCases.flatMap { desk -> [RegisteredSource] in
        let special: (String, String)
        switch desk {
        case .hackerNews: special = ("Hacker News", "https://hacker-news.firebaseio.com/v0/")
        case .markets: special = ("Yahoo Finance", "https://query1.finance.yahoo.com/v8/finance/chart/")
        case .weather: special = ("Open-Meteo", "https://api.open-meteo.com/v1/forecast")
        case .polymarket: special = ("Polymarket", "https://gamma-api.polymarket.com/")
        default: return feeds(for: desk).map { RegisteredSource(desk: desk, name: $0.label, address: $0.url, rss: true) }
        }
        return [RegisteredSource(desk: desk, name: special.0, address: special.1, rss: false)]
    }

    static func active(_ sources: [RegisteredSource], desks: Set<Desk>, disabled: Set<String>) -> [Desk: [RegisteredSource]] {
        Dictionary(grouping: sources.filter { desks.contains($0.desk) && !disabled.contains($0.id) }, by: \.desk)
    }

    static func feeds(for desk: Desk) -> [FeedSource] {
        switch desk {
        case .breaking:
            return [
                .init(url: "https://feeds.npr.org/1001/rss.xml", label: "NPR"),
                .init(url: "https://feeds.bbci.co.uk/news/rss.xml", label: "BBC"),
                .init(url: "https://rss.nytimes.com/services/xml/rss/nyt/HomePage.xml", label: "NY Times")
            ]
        case .politics:
            return [
                .init(url: "https://feeds.npr.org/1014/rss.xml", label: "NPR Politics"),
                .init(url: "https://feeds.bbci.co.uk/news/politics/rss.xml", label: "BBC Politics"),
                .init(url: "https://rss.nytimes.com/services/xml/rss/nyt/Politics.xml", label: "NY Times"),
                .init(url: "https://rss.politico.com/politics-news.xml", label: "Politico"),
                .init(url: "https://thehill.com/feed/", label: "The Hill")
            ]
        case .world:
            return [
                .init(url: "https://feeds.bbci.co.uk/news/world/rss.xml", label: "BBC World"),
                .init(url: "https://feeds.npr.org/1004/rss.xml", label: "NPR World"),
                .init(url: "https://rss.nytimes.com/services/xml/rss/nyt/World.xml", label: "NY Times World"),
                .init(url: "https://www.aljazeera.com/xml/rss/all.xml", label: "Al Jazeera"),
                .init(url: "https://rss.dw.com/rdf/rss-en-all", label: "Deutsche Welle")
            ]
        case .business:
            return [
                .init(url: "https://feeds.npr.org/1006/rss.xml", label: "NPR Business"),
                .init(url: "https://feeds.bbci.co.uk/news/business/rss.xml", label: "BBC Business"),
                .init(url: "https://search.cnbc.com/rs/search/combinedcms/view.xml?partnerId=wrss01&id=10000664", label: "CNBC"),
                .init(url: "https://www.federalreserve.gov/feeds/press_all.xml", label: "Federal Reserve releases"),
                .init(url: "https://feeds.content.dowjones.io/public/rss/mw_realtimeheadlines", label: "MarketWatch")
            ]
        case .tech:
            return [
                .init(url: "https://feeds.arstechnica.com/arstechnica/index", label: "Ars Technica"),
                .init(url: "https://www.theverge.com/rss/index.xml", label: "The Verge"),
                .init(url: "https://feeds.feedburner.com/TechCrunch", label: "TechCrunch"),
                .init(url: "https://www.wired.com/feed/rss", label: "Wired"),
                .init(url: "https://feeds.bbci.co.uk/news/technology/rss.xml", label: "BBC Technology"),
                .init(url: "https://www.theregister.com/headlines.atom", label: "The Register")
            ]
        case .ai:
            return [
                .init(url: "https://techcrunch.com/category/artificial-intelligence/feed/", label: "TechCrunch AI"),
                .init(url: "https://www.theverge.com/rss/ai-artificial-intelligence/index.xml", label: "Verge AI"),
                .init(url: "https://www.technologyreview.com/feed/", label: "MIT Tech Review"),
                .init(url: "https://simonwillison.net/atom/everything/", label: "Simon Willison"),
                .init(url: "https://huggingface.co/blog/feed.xml", label: "Hugging Face"),
                .init(url: "https://blog.google/technology/ai/rss/", label: "Google AI"),
                .init(url: "https://blogs.nvidia.com/blog/category/generative-ai/feed/", label: "NVIDIA AI"),
                .init(url: "https://venturebeat.com/category/ai/feed/", label: "VentureBeat AI"),
                .init(url: "https://rss.arxiv.org/rss/cs.AI", label: "arXiv cs.AI"),
                .init(url: "https://rss.arxiv.org/rss/cs.LG", label: "arXiv cs.LG"),
                .init(url: "https://www.wired.com/feed/tag/ai/latest/rss", label: "Wired AI")
            ]
        case .science:
            return [
                .init(url: "https://feeds.npr.org/1007/rss.xml", label: "NPR Science"),
                .init(url: "https://feeds.bbci.co.uk/news/science_and_environment/rss.xml", label: "BBC Science"),
                .init(url: "https://rss.nytimes.com/services/xml/rss/nyt/Science.xml", label: "NY Times Science"),
                .init(url: "https://www.sciencedaily.com/rss/all.xml", label: "ScienceDaily"),
                .init(url: "https://www.nasa.gov/rss/dyn/breaking_news.rss", label: "NASA")
            ]
        case .health:
            return [
                .init(url: "https://feeds.npr.org/1128/rss.xml", label: "NPR Health"),
                .init(url: "https://feeds.bbci.co.uk/news/health/rss.xml", label: "BBC Health"),
                .init(url: "https://rss.nytimes.com/services/xml/rss/nyt/Health.xml", label: "NY Times Health"),
                .init(url: "https://www.cancer.gov/publishedcontent/rss/syndication/rss/ncinewsreleases.rss", label: "National Cancer Institute releases")
            ]
        case .entertainment:
            return [
                .init(url: "https://feeds.bbci.co.uk/news/entertainment_and_arts/rss.xml", label: "BBC Entertainment"),
                .init(url: "https://variety.com/feed/", label: "Variety"),
                .init(url: "https://deadline.com/feed/", label: "Deadline"),
                .init(url: "https://www.hollywoodreporter.com/feed/", label: "Hollywood Reporter")
            ]
        case .sports:
            return [
                .init(url: "https://feeds.npr.org/1055/rss.xml", label: "NPR Sports"),
                .init(url: "https://feeds.bbci.co.uk/sport/rss.xml", label: "BBC Sport"),
                .init(url: "https://www.espn.com/espn/rss/news", label: "ESPN"),
                .init(url: "https://sports.yahoo.com/rss/", label: "Yahoo Sports")
            ]
        case .markets, .hackerNews, .polymarket, .weather:
            return []
        }
    }
}
