import Foundation
import Combine
import AppKit
import CryptoKit

private final class LockedSnapshot: @unchecked Sendable {
    private let lock = NSLock()
    private var articles: [Article] = []
    private var desks: [DeskResult] = []
    private var fetchedAt: String?
    private var fetching = false
    private var persistenceError: String?

    func setPersistenceError(_ value: String?) {
        lock.lock(); defer { lock.unlock() }
        persistenceError = value
    }

    func update(articles: [Article], desks: [DeskResult], fetchedAt: String?) {
        lock.lock()
        self.articles = articles
        self.desks = desks
        self.fetchedAt = fetchedAt
        lock.unlock()
    }

    func setFetching(_ value: Bool) {
        lock.lock()
        self.fetching = value
        lock.unlock()
    }

    func readArticles() -> [Article] {
        lock.lock()
        defer { lock.unlock() }
        return articles
    }

    func readDesks() -> [DeskResult] {
        lock.lock()
        defer { lock.unlock() }
        return desks
    }

    func readStatus() -> BridgeStatusSnapshot {
        lock.lock()
        defer { lock.unlock() }
        return BridgeStatusSnapshot(fresh: articles.filter { $0.wire["carried"] as? Bool != true }.count, fetchedAt: fetchedAt, fetching: fetching, persistenceError: persistenceError)
    }
}

@MainActor
final class NewsEngine: ObservableObject {
    static let shared = NewsEngine()

    @Published var articles: [Article] = [] { didSet { recomputeCaches() } }
    @Published var desks: [DeskResult] = []
    @Published private(set) var libraryRevision = 0
    @Published private(set) var isRestoring = false
    @Published private(set) var lastChecked: Date?
    @Published private(set) var lastUsable: Date?
    private(set) var displayIDs: [Desk: Set<String>] = [:]
    private(set) var currentIDs: Set<String> = []
    private(set) var carriedIDs: Set<String> = []
    @Published private(set) var deskCounts: [Desk: Int] = [:]
    @Published private(set) var menuHeadlines: [MenuHeadline] = []
    private var headlineTask: Task<Void, Never>?
    @Published var isFetching = false
    /// Desks checked so far during a refresh, for a determinate progress bar.
    @Published private(set) var fetchProgress: FetchProgress?
    @Published var status = "Ready to refresh."
    @Published var report: FetchReport?
    @Published var coverageState = "unknown"
    @Published private(set) var snapshotError = ""
    @Published private(set) var snapshotBusy = false
    private var pendingExport: SnapshotExport?
    private var repairPending = false
    private var retryRepair = false
    var working: Bool { isFetching || isRestoring || snapshotBusy }
    @Published var hermes = AgentStatus(kind: .hermes, label: "Hermes", detail: "Connection not checked.", ready: false)
    @Published var openclaw = AgentStatus(kind: .openclaw, label: "OpenClaw", detail: "Connection not checked.", ready: false)
    @Published var bridgeReady = false
    @Published var lastAgentReply = ""
    @Published private(set) var agentTestRunning = false
    @Published private(set) var sending = false
    private var verifiedAgents: [AgentKind: (String, Date)] = [:]

    let settings = SettingsStore.shared
    let store = FreshnessStore(path: AppPaths.seenDB)
    let bridge = AgentBridge()
    let stories = StoryStore(path: AppPaths.support.appendingPathComponent("stories.sqlite"))

    private let snapshot = LockedSnapshot()
    private var completedFetches = 0
    private var started = false
    private var autoRefreshTask: Task<Void, Never>?
    private var lastAutoRefreshConfig: (enabled: Bool, minutes: Int)?
    @Published var skillInstallMessage = ""

    lazy var notices = ReaderNotices(settings: settings, journal: stories, destination: MacNoticeDelivery())

    func libraryChanged() {
        libraryRevision &+= 1
        if settings.notices.enabled && !isRestoring { notices.changed() }
        refreshHeadlines()
    }

    func enabledIDs(in desk: Desk? = nil) -> Set<String> {
        if let desk { return settings.enabledDesks.contains(desk) ? displayIDs[desk, default: []] : [] }
        return settings.enabledDesks.reduce(into: Set<String>()) { $0.formUnion(displayIDs[$1, default: []]) }
    }

    /// The reader may be closed. Use the same current story IDs, sort and
    /// publisher mute predicate, without retaining the active reader query.
    func refreshHeadlines() {
        headlineTask?.cancel()
        if !menuHeadlines.isEmpty { menuHeadlines = [] }
        guard settings.showMenuExtra, settings.menuHeadlines, !isRestoring else { return }
        let query = ReaderQuery(sort: settings.readerSort, currentIDs: enabledIDs(), limit: 5)
        let journal = stories
        headlineTask = Task { [weak self] in
            let headlines = await Task.detached(priority: .utility) {
                (try? journal.readerPage(query).items.map(MenuHeadline.init)) ?? []
            }.value
            guard let self, !Task.isCancelled, self.settings.showMenuExtra, self.settings.menuHeadlines else { return }
            self.menuHeadlines = headlines
        }
    }

    private func recomputeCaches() {
        var ids: [Desk: Set<String>] = [:]
        var carried: Set<String> = []
        for article in articles {
            let wire = article.wire
            let keys = wire["display_desks"] as? [String] ?? wire["desks"] as? [String] ?? [article.desk.rawValue]
            for desk in keys.compactMap(Desk.init(rawValue:)) {
                ids[desk, default: []].insert(article.id)
            }
            if wire["carried"] as? Bool == true { carried.insert(article.id) }
        }
        currentIDs = Set(articles.map(\.id))
        carriedIDs = carried
        displayIDs = ids
        deskCounts = ids.mapValues(\.count)
        libraryChanged()
    }

    @Published private(set) var bridgeToken = ""
    @Published private(set) var bridgeCredentialError = ""

    /// - Parameter refreshNow: a brand-new library checks its sources at once,
    ///   so the first launch ends on a populated feed instead of an empty list.
    func start(refreshNow: Bool = false) {
        guard !started else { return }
        guard !AppPaths.recoveryIncomplete(in: AppPaths.support) else {
            status = "This recovery folder is incomplete. Restore into a new folder before opening it."
            return
        }
        started = true
        settings.save()
        let snap = snapshot
        bridge.stories = stories
        bridge.sourceHealth = store.health
        bridge.libraryChangeHandler = { [weak self] in
            Task { @MainActor in self?.libraryChanged() }
        }
        bridge.groupRepairHandler = { [weak self] in
            await self?.refreshRepairedSnapshot()
        }
        bridge.articlesProvider = { snap.readArticles() }
        bridge.desksProvider = { snap.readDesks() }
        bridge.statusProvider = { snap.readStatus() }
        bridge.fetchHandler = { [weak self] in
            guard let self else { throw BridgeFetchFailure.unavailable }
            return try await self.fetchForBridge()
        }
        isRestoring = true
        Task {
            await restoreSnapshot()
            isRestoring = false
            if settings.notices.enabled { notices.changed() }
            refreshHeadlines()
            applyBridgeSettings()
            configureAutomaticRefresh()
            if refreshNow { Task { await self.fetchFresh() } }
            if settings.agentsEnabled { await refreshAgents() }
        }
    }

    private func restoreSnapshot() async {
        let url = AppPaths.exports.appendingPathComponent("latest.json")
        let db = stories, lookback = settings.lookbackHours, enabled = settings.enabledDesks, limit = settings.maxPerDesk
        do {
            let restored = try await Task.detached(priority: .userInitiated) {
                try db.withDB(readOnly: true) { _ in () }
                guard FileManager.default.fileExists(atPath: url.path) else {
                    return (articles: [Article](), desks: [DeskResult](), fetchedAt: Optional<String>.none)
                }
                let info = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
                guard info.isRegularFile == true, info.isSymbolicLink != true,
                      let size = info.fileSize, size <= 16 * 1024 * 1024 else { throw StoryStore.Failure.database }
                let data = try Data(contentsOf: url)
                guard data.count <= 16 * 1024 * 1024,
                      var payload = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let rows = payload["articles"] as? [[String: Any]] else { throw StoryStore.Failure.database }
                payload["articles"] = try db.reconcileGroups(rows)
                return SnapshotPolicy.restore(payload, lookback: lookback, enabled: enabled, limit: limit)
            }.value
            articles = restored.articles
            desks = restored.desks
            lastChecked = DateStamp.parse(restored.fetchedAt)
            coverageState = Coverage.summary(desks.flatMap(\.coverageChecks))["state"] as? String ?? "unknown"
            if coverageState == "stale" { lastUsable = lastChecked }
            snapshot.update(articles: articles, desks: desks, fetchedAt: restored.fetchedAt)
            if lastChecked != nil { status = "Restored the previous snapshot. Refresh to check for changes." }
        } catch {
            status = StoryStore.advice(for: error, otherwise: "Could not restore the snapshot. Check Operations or search your retained library.")
        }
    }

    @discardableResult func refreshRepairedSnapshot() async -> String? {
        guard !isFetching && !isRestoring && !snapshotBusy else {
            repairPending = true
            return "Repair recorded. The visible stories will update after the current operation."
        }
        snapshotBusy = true
        snapshot.setFetching(true)
        defer { snapshotBusy = false; finishOperation() }
        let db = stories, previous = articles, priorDesks = desks
        let lookback = settings.lookbackHours, enabled = settings.enabledDesks, limit = settings.maxPerDesk
        let fetchedAt = snapshot.readStatus().fetchedAt
        do {
            let updated = try await Task.detached(priority: .userInitiated) {
                let current = try db.reconcileGroups(previous.map(\.wire)).map { try Article.fromWire($0) }
                let merged = SnapshotPolicy.merge(previous: current, fresh: [],
                    previousFetchedAt: fetchedAt.flatMap(DateStamp.parse), lookback: lookback, enabled: enabled, limit: limit)
                return (merged, SnapshotExport.distributing(merged, among: priorDesks))
            }.value
            (articles, desks) = updated
            snapshot.update(articles: articles, desks: desks, fetchedAt: fetchedAt)
            if let fetchedAt {
                let batch = SnapshotExport(articles: articles, desks: desks, scanned: report?.scanned ?? articles.count,
                                           fetchedAt: fetchedAt, lookback: lookback)
                if !(await persistSnapshot(batch)) { return snapshotError }
            }
            status = "Story groups repaired. Review affected drafts before approval."
            return nil
        } catch {
            let message = "Repair saved in the journal. Retry to update the visible stories."
            status = message
            retryRepair = true
            snapshotError = message
            snapshot.setPersistenceError(message)
            return message
        }
    }

    private func finishOperation() {
        snapshot.setFetching(false)
        if repairPending {
            repairPending = false
            Task { await refreshRepairedSnapshot() }
        }
    }

    func configureAutomaticRefresh() {
        let enabled = settings.setupCompleted && settings.autoRefresh
        let minutes = min(120, max(5, settings.refreshMinutes))
        if let last = lastAutoRefreshConfig, last.enabled == enabled, last.minutes == minutes,
           (!enabled || autoRefreshTask != nil) {
            return
        }
        lastAutoRefreshConfig = (enabled, minutes)
        autoRefreshTask?.cancel()
        autoRefreshTask = nil
        guard enabled else { return }
        let delay = UInt64(minutes) * 60 * 1_000_000_000
        autoRefreshTask = Task { [weak self] in
            // Opening/reopening windows must not create overlapping refresh loops.
            // First check starts after a short grace period; subsequent checks use the selected interval.
            do { try await Task.sleep(nanoseconds: 2_000_000_000) } catch { return }
            while !Task.isCancelled {
                guard let self else { return }
                await self.fetchFresh()
                do { try await Task.sleep(nanoseconds: delay) } catch { return }
            }
        }
    }

    enum BridgeFetchFailure: Error { case unavailable, busy, failed }

    func applyBridgeSettings() {
        guard settings.bridgeEnabled else {
            bridge.stop()
            bridgeReady = false
            bridgeToken = ""
            bridgeCredentialError = ""
            return
        }
        guard !bridgeToken.isEmpty else { reloadBridgeCredential(); return }
        let requested = settings.bridgePort
        let applied = bridge.start(port: requested, token: bridgeToken)
        bridgeReady = bridge.isListening
        if !applied {
            if bridgeReady { settings.bridgePort = Int(bridge.port); settings.save() }
            bridgeCredentialError = "Cannot use port \(requested). " + (bridgeReady ? "Bridge remains on \(bridge.port)." : "Choose another port or stop the old listener.")
            status = bridgeCredentialError
        } else { bridgeCredentialError = "" }
    }

    private func fetchForBridge() async throws -> Int {
        guard !working else { throw BridgeFetchFailure.busy }
        let previous = completedFetches
        await fetchFresh()
        guard completedFetches != previous else { throw BridgeFetchFailure.failed }
        return snapshot.readArticles().count
    }

    typealias DeskLoader = @Sendable (Desk, [RegisteredSource], FreshnessStore) async -> DeskResult

    func fetchFresh(using loader: DeskLoader? = nil) async {
        guard !AppPaths.recoveryIncomplete(in: AppPaths.support) else {
            status = "Fetching is disabled for an incomplete recovery folder. Restore into a new folder."
            return
        }
        guard settings.setupCompleted else { status = "Complete setup before fetching."; return }
        guard !working else { return }
        isFetching = true
        snapshot.setFetching(true)
        defer { isFetching = false; finishOperation() }
        do {
            let journal = stories
            try await Task.detached { try journal.storagePreflight() }.value
        } catch {
            status = StoryStore.advice(for: error, otherwise: "Research ingestion paused. Open Operations to inspect storage limits and available disk space.")
            return
        }
        status = "Scanning desks for new stories and updates…"
        let started = Date()
        let lookback = settings.lookbackHours
        let maxItems = settings.maxPerDesk
        let city = settings.weatherCity
        let symbols = settings.marketSymbols
        let enabled = settings.enabledDesks
        let sources = FeedRegistry.active(settings.sources, desks: enabled, disabled: settings.disabledSourceIDs)
        let wmEnabled = settings.worldMonitorEnabled
        guard !sources.isEmpty || wmEnabled else {
            status = "No sources enabled. Choose a desk and enable sources to refresh."
            coverageState = "unknown"
            return
        }
        let wmURL = settings.worldMonitorURL
        let wmKey = wmEnabled ? settings.worldMonitorKey : ""
        let wmVariant = settings.worldMonitorVariant

        async let agentsRefresh: Void = refreshAgents()
        async let wmTask = WorldMonitorClient.fetch(
            enabled: wmEnabled,
            base: wmURL,
            key: wmKey,
            variant: wmVariant,
            lookback: lookback,
            limit: maxItems
        )

        var results: [DeskResult] = []
        fetchProgress = FetchProgress(done: 0, total: Desk.allCases.filter { !(sources[$0] ?? []).isEmpty }.count)
        defer { fetchProgress = nil }
        await withTaskGroup(of: DeskResult.self) { group in
            for desk in Desk.allCases {
                guard let active = sources[desk], !active.isEmpty else { continue }
                group.addTask {
                    if let loader { return await loader(desk, active, self.store) }
                    switch desk {
                    case .hackerNews:
                        return await HNClient.fetch(lookbackHours: lookback, maxItems: maxItems, store: self.store)
                    case .polymarket:
                        return await PolymarketClient.fetch(lookbackHours: lookback, maxItems: maxItems, store: self.store)
                    case .markets:
                        return await MarketsClient.fetch(symbols: symbols, maxItems: maxItems, store: self.store)
                    case .weather:
                        return await WeatherClient.fetch(city: city, store: self.store)
                    default:
                        return await RSSClient.fetch(desk: desk, lookbackHours: lookback, maxItems: maxItems,
                                                     store: self.store, feeds: active.compactMap(\.feed))
                    }
                }
            }
            for await result in group {
                results.append(result)
                fetchProgress?.done += 1
            }
        }

        _ = await agentsRefresh
        let wm = await wmTask
        for original in wm {
            var result = original
            if !enabled.contains(result.desk) { result.articles = [] }
            if result.articles.isEmpty && result.sourceErrors.isEmpty && result.sourceChecks.isEmpty { continue }
            if let i = results.firstIndex(where: { $0.desk == result.desk }) {
                results[i].articles += result.articles
                results[i].skippedOld += result.skippedOld
                results[i].sourceErrors += result.sourceErrors
                results[i].sourceChecks += result.coverageChecks
            } else { results.append(result) }
        }
        results.sort { $0.desk.title < $1.desk.title }
        lastChecked = Date()
        let state = Coverage.summary(results.flatMap(\.coverageChecks))["state"] as? String ?? "unknown"
        if results.allSatisfy({ $0.articles.isEmpty }) && ["unavailable", "unknown"].contains(state) {
            coverageState = state
            desks = results
            status = state == "unavailable" ? "Sources are unavailable. Showing the last saved stories." : "No enabled source returned coverage."
            // Do not replace the last good file or give old articles a new fetch date.
            snapshot.update(articles: articles, desks: results, fetchedAt: snapshot.readStatus().fetchedAt)
            return
        }
        let scanned = results.reduce(0) { $0 + $1.articles.count + $1.skippedOld + $1.skippedDup }
        let candidates = results.flatMap(\.articles)
        let journal = stories
        let freshness = store
        let previous = articles
        let previousFetchedAt = snapshot.readStatus().fetchedAt.flatMap(DateStamp.parse)
        let resultsCopy = results
        let persisted: (merged: [Article], changedCount: Int, desks: [DeskResult])
        do {
            persisted = try await Task.detached { () throws -> ([Article], Int, [DeskResult]) in
                let ingested = try journal.ingest(candidates)
                for result in resultsCopy {
                    for update in result.cacheUpdates {
                        freshness.saveFeedCache(update.url, etag: update.etag, lastModified: update.lastModified, body: update.body, observedAt: update.observedAt)
                    }
                    for (symbol, payload) in result.quoteUpdates { freshness.saveQuote(symbol, payload: payload) }
                }
                freshness.markBatch(candidates.map { (id: $0.id, url: $0.url, title: $0.title, desk: $0.desk.rawValue) })
                let current = try journal.reconcileGroups(previous.map(\.wire)).map { try Article.fromWire($0) }
                let combined = SnapshotPolicy.merge(previous: current, fresh: ingested,
                    previousFetchedAt: previousFetchedAt, lookback: lookback,
                    enabled: enabled, limit: maxItems)
                freshness.pruneSeen(olderThanDays: 30)
                return (combined, ingested.count, SnapshotExport.distributing(combined, among: resultsCopy))
            }.value
        } catch {
            status = StoryStore.advice(for: error, otherwise: "Story storage failed. Open Operations to inspect storage limits before retrying. No deliveries acknowledged.")
            return
        }
        let merged = persisted.merged
        let changedCount = persisted.changedCount
        results = persisted.desks

        let finished = Date()
        let fetchedAtISO = ISO8601DateFormatter().string(from: finished)
        desks = results
        coverageState = state
        if state == "success" || state == "partial" { lastUsable = finished }
        articles = merged
        snapshot.update(articles: merged, desks: results, fetchedAt: fetchedAtISO)

        report = FetchReport(started: started, finished: finished, freshCount: changedCount, scanned: scanned, desks: results)
        let saved = await persistSnapshot(SnapshotExport(articles: merged, desks: results, scanned: scanned,
                                                         fetchedAt: fetchedAtISO, lookback: lookback))
        if saved { completedFetches += 1 }
        let errors = results.flatMap(\.sourceErrors).count
        let coverageLabel = "Coverage: " + coverageState + " · "
        if changedCount == 0 {
            status = errors > 0
                ? "No new stories returned · \(ReaderText.quantity(errors, "source warning")). Full coverage could not be confirmed."
                : "No new or updated stories in the last \(Int(lookback))h."
        } else {
            let changes = ReaderText.quantity(changedCount, "new or updated story", "new or updated stories")
            status = "\(changes) · \(ReaderText.quantity(errors, "source warning"))"
        }
        status = coverageLabel + status
        if !saved { status += " · Snapshot not saved; see storage warning." }
    }

    func copyTweet(_ article: Article) {
        guard !article.tweet.isEmpty, article.tweetChars <= 280 else { status = "Draft is unavailable or over the X limit."; return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(article.tweet, forType: .string)
        status = "Copied tweet for \(article.source)"
    }

    func openStory(_ article: Article) {
        if let url = ArticleURL.validated(article.url) {
            NSWorkspace.shared.open(url)
        } else { status = "Cannot open a non-web or invalid article link." }
    }

    func canHandoff(_ kind: AgentKind) -> Bool {
        settings.agentsEnabled && !agentTestRunning && !sending &&
            (kind == .hermes ? hermes.canSend : openclaw.canSend)
    }

    /// Use the exact reviewed prompt and transport. A changed setting, missing
    /// executable or newly installed CLI must never reroute an approved message.
    func deliver(_ review: ReaderHandoff, selected: Set<String>) async -> Bool {
        let kind = review.agent
        guard canHandoff(kind), review.identity == agentIdentity(kind),
              let prompt = review.prompt(selected) else {
            status = "Handoff changed. Review the selection and connection again."
            return false
        }
        sending = true
        defer { sending = false }
        status = "Sending \(selected.count) item(s) to \(review.name)…"
        do {
            let reply: String
            if let path = review.cli {
                if kind == .hermes { reply = try await HermesClient.runCLI(path: path, prompt: prompt) }
                else { reply = try await OpenClawClient.runCLI(path: path, prompt: prompt) }
            } else {
                guard kind == .hermes else { throw URLError(.badURL) }
                reply = try await HermesClient.runAPI(prompt: prompt, settings: settings)
            }
            lastAgentReply = reply
            if settings.agentsEnabled, review.identity == agentIdentity(kind) { recordAgentReply(kind) }
            status = "\(review.name) replied to \(selected.count) item(s)"
            return true
        } catch {
            if review.identity == agentIdentity(kind) {
                verifiedAgents[kind] = nil
                var value = kind == .hermes ? hermes : openclaw
                value.ready = false
                value.detail = "Reply failed: \(error.localizedDescription)"
                if kind == .hermes { hermes = value } else { openclaw = value }
            }
            status = "\(review.name) send failed: \(error.localizedDescription)"
            return false
        }
    }

    func refreshAgents() async {
        guard settings.agentsEnabled else { return }
        let hermesIdentity = agentIdentity(.hermes), clawIdentity = agentIdentity(.openclaw)
        async let hermesTask = HermesClient.probe(settings: settings)
        async let clawTask = OpenClawClient.probe(settings: settings)
        let (hermesResult, clawResult) = await (hermesTask, clawTask)
        guard settings.agentsEnabled else { return }
        if hermesIdentity == agentIdentity(.hermes) { hermes = hermesResult }
        if clawIdentity == agentIdentity(.openclaw) { openclaw = clawResult }
        applyVerifiedReply(.hermes); applyVerifiedReply(.openclaw)
    }

    func agentIdentity(_ kind: AgentKind) -> String {
        let values = kind == .hermes
            ? [settings.hermesAPIURL, settings.hermesModel, settings.hermesToken, String(settings.hermesUseCLI), HermesClient.which("hermes") ?? ""]
            : [settings.openClawURL, settings.openClawToken, HermesClient.which("openclaw") ?? ""]
        return SHA256.hash(data: Data(values.joined(separator: "\u{0}").utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func invalidateAgent(_ kind: AgentKind) {
        verifiedAgents[kind] = nil
        var value = kind == .hermes ? hermes : openclaw
        value.ready = false; value.canSend = false
        value.detail = "Settings changed or test in progress. Check the connection or test a reply."
        if kind == .hermes { hermes = value } else { openclaw = value }
    }

    private func recordAgentReply(_ kind: AgentKind) {
        verifiedAgents[kind] = (agentIdentity(kind), Date())
        if kind == .hermes { hermes.canSend = true } else { openclaw.canSend = true }
        applyVerifiedReply(kind)
    }

    private func applyVerifiedReply(_ kind: AgentKind) {
        guard let (identity, date) = verifiedAgents[kind], identity == agentIdentity(kind) else { return }
        var value = kind == .hermes ? hermes : openclaw
        guard value.canSend else { return }
        value.ready = true
        value.detail = "Reply verified at \(date.formatted(date: .omitted, time: .standard)). Re-test after changing agent configuration."
        if kind == .hermes { hermes = value } else { openclaw = value }
    }

    func testAgent(_ kind: AgentKind) async {
        guard settings.agentsEnabled, !agentTestRunning, !sending else { return }
        agentTestRunning = true
        defer { agentTestRunning = false }
        let identity = agentIdentity(kind)
        invalidateAgent(kind)
        do {
            if kind == .hermes { try await HermesClient.test(settings: settings) }
            else { try await OpenClawClient.test(settings: settings) }
            guard identity == agentIdentity(kind) else { status = "Agent settings changed during the test. Run it again."; return }
            await refreshAgents()
            guard identity == agentIdentity(kind) else { status = "Agent settings changed during the test. Run it again."; return }
            recordAgentReply(kind)
            status = "\(kind.rawValue) connection test passed. No story material was sent."
        } catch {
            var value = kind == .hermes ? hermes : openclaw
            value.ready = false; value.detail = "Test failed: \(error.localizedDescription)"
            if kind == .hermes { hermes = value } else { openclaw = value }
            status = value.detail
        }
    }

    func revealExports() {
        NSWorkspace.shared.open(AppPaths.exports)
    }

    func retrySnapshotSave() async {
        guard !isFetching, !isRestoring, !snapshotBusy else { return }
        if retryRepair {
            await refreshRepairedSnapshot()
            return
        }
        guard let batch = pendingExport else { return }
        snapshotBusy = true
        snapshot.setFetching(true)
        defer { snapshotBusy = false; finishOperation() }
        if await persistSnapshot(batch) { status = "Snapshot saved. No sources were fetched again." }
    }

    private func persistSnapshot(_ batch: SnapshotExport) async -> Bool {
        let directory = AppPaths.exports
        retryRepair = false
        do {
            try await Task.detached(priority: .utility) { try batch.write(in: directory) }.value
            pendingExport = nil
            snapshotError = ""
            snapshot.setPersistenceError(nil)
            return true
        } catch {
            pendingExport = batch
            snapshotError = "Snapshot not saved. \(error.localizedDescription) The preceding snapshot and story journal are preserved. Check \(directory.path), then retry."
            snapshot.setPersistenceError(snapshotError)
            return false
        }
    }

    func reloadBridgeCredential() {
        guard settings.bridgeEnabled else { return }
        do {
            let token = try BridgeCredential.loadOrCreate(at: AppPaths.tokenFile)
            bridgeToken = token; bridgeCredentialError = ""
            applyBridgeSettings()
        } catch {
            bridge.stop(); bridgeReady = false; bridgeToken = ""
            bridgeCredentialError = "Bridge disabled: \(error.localizedDescription) Repair \(AppPaths.tokenFile.path), then Reload credential."
            status = bridgeCredentialError
        }
    }

    func rotateBridgeCredential() {
        do {
            let token = try BridgeCredential.rotate(at: AppPaths.tokenFile, expected: bridgeToken)
            bridge.replaceToken(token)
            bridgeToken = token; bridgeCredentialError = ""
            status = "Bridge credential rotated. Connected clients must reload the token file."
        } catch {
            bridgeCredentialError = "Credential rotation failed: \(error.localizedDescription)"
        }
    }

    private func renderedAgentSkill() -> String {
        let tokenPath = AppPaths.tokenFile.path
        if let url = Bundle.main.resourceURL?.appendingPathComponent("SKILL.md"),
           let template = try? String(contentsOf: url, encoding: .utf8) {
            return template
                .replacingOccurrences(of: "http://127.0.0.1:18765", with: bridge.endpoint)
                .replacingOccurrences(of: "~/Library/Application Support/WireShadows/bridge.token", with: tokenPath)
                .replacingOccurrences(of: "~/Library/Application\\ Support/WireShadows/bridge.token", with: tokenPath.replacingOccurrences(of: " ", with: "\\ "))
        }
        return """
        ---
        name: wireshadows
        description: Pull new and updated news from the local WireShadows Mac app (RSS, AI, HN, Polymarket, markets, weather) over localhost HTTP.
        version: \(APIContract.appVersion)
        ---

        # WireShadows

        WireShadows is a native macOS newsroom. Base URL: \(bridge.endpoint)
        Token file (0600): `\(tokenPath)`
        Auth: `Authorization: Bearer $(cat "\(tokenPath)")` (or `X-Agent-Token`).

        See `GET /v1/capabilities` for full routes, limits, features (`platform_approval`, `editorial_brief`, `retained_history`, `saved_search_alerts`, `operator_storage`), and error codes.
        """
    }

    func installAgentSkills(overwrite: Bool = false) {
        let skill = renderedAgentSkill()
        var installed = 0, preserved = 0, failed = 0
        for rel in [".hermes/skills/wireshadows", ".agents/skills/wireshadows"] {
            let dest = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(rel, isDirectory: true)
            let file = dest.appendingPathComponent("SKILL.md")
            do {
                if try SkillInstaller.install(skill, at: file, overwrite: overwrite) { installed += 1 }
                else { preserved += 1 }
            } catch { failed += 1 }
        }
        let action = overwrite ? "updated" : "installed"
        let summary = "Agent skills: \(installed) \(action), \(preserved) existing files preserved, \(failed) failed."
        skillInstallMessage = summary
        status = summary
    }
}

struct FetchProgress: Equatable, Sendable {
    var done: Int
    var total: Int
    var fraction: Double { total > 0 ? min(1, Double(done) / Double(total)) : 0 }
}
