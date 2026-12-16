import Foundation
import Security
import Combine

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

@MainActor
final class SettingsStore: ObservableObject {
    static let shared = open(for: MigrationCoordinator(), domain: AppPaths.bundleId)

    /// Only use the persisted settings of the current library. In particular,
    /// the welcome screen must not revive a moved library's active sources.
    static func open(for coordinator: MigrationCoordinator, domain: String) -> SettingsStore {
        let defaults = UserDefaults(suiteName: domain) ?? .standard
        let stored = defaults.persistentDomain(forName: domain) ?? [:]
        do {
            if try coordinator.existingProfile() {
                let id = try coordinator.libraryID()
                if (stored["libraryID"] as? String) == id?.uuidString {
                    return SettingsStore(defaults: defaults, values: stored, libraryID: id)
                }
                return SettingsStore(defaults: defaults, values: [:], libraryID: id)
            }
        } catch { /* LaunchSession reports and blocks inaccessible profiles. */ }
        return SettingsStore(defaults: defaults, values: [:])
    }

    private(set) var libraryID: UUID?
    func credentialAccount(_ account: String) -> String {
        guard let libraryID else { return account }
        return libraryID.uuidString + "." + account
    }

    @Published var autoRefresh: Bool
    @Published var refreshMinutes: Int
    @Published var lookbackHours: Double
    @Published var maxPerDesk: Int
    @Published var weatherCity: String
    @Published var hermesAPIURL: String
    @Published var hermesModel: String
    @Published var hermesUseCLI: Bool
    @Published var openClawURL: String
    @Published var bridgePort: Int
    @Published var enabledDesks: Set<Desk>
    @Published var worldMonitorEnabled: Bool
    @Published var worldMonitorURL: String
    @Published var worldMonitorVariant: String
    @Published var marketSymbols: String
    @Published var appearance: AppearanceMode
    @Published var markOnSelection: Bool
    @Published var readerSize: Int
    @Published var compactList: Bool {
        didSet { defaults.set(compactList, forKey: "compactList") }
    }
    @Published var systemTypeface: Bool {
        didSet { defaults.set(systemTypeface, forKey: "systemTypeface") }
    }
    @Published var readerSort: ReaderSort
    @Published var notices: NoticePolicy {
        didSet { defaults.set(try? JSONEncoder().encode(notices), forKey: "localNotices") }
    }
    @Published private var menuVisible: Bool
    @Published var menuHeadlines: Bool {
        didSet { defaults.set(menuHeadlines, forKey: "menuHeadlines") }
    }
    // MenuBarExtra echoes its insertion state while SwiftUI rebuilds scenes.
    // Republishing the same value here would invalidate the entire app again.
    var showMenuExtra: Bool {
        get { menuVisible }
        set {
            guard menuVisible != newValue else { return }
            menuVisible = newValue
            defaults.set(newValue, forKey: "showMenuExtra")
        }
    }
    @Published var bridgeEnabled: Bool
    @Published var agentsEnabled: Bool
    @Published var disabledSourceIDs: Set<String>
    @Published private(set) var customFeeds: [CustomFeed]
    var sources: [RegisteredSource] { FeedRegistry.builtIns + customFeeds.map(\.source) }

    func setCustomFeed(_ feed: CustomFeed, replacing id: String? = nil, enabled: Bool) throws {
        try CustomFeed.validate(feed, against: customFeeds, replacing: id)
        var updated = customFeeds.filter { $0.id != id }
        updated.append(feed)
        let encoded = try JSONEncoder().encode(updated)
        if let id { disabledSourceIDs.remove(id) }
        if enabled { disabledSourceIDs.remove(feed.id) } else { disabledSourceIDs.insert(feed.id) }
        customFeeds = updated
        defaults.set(encoded, forKey: "customFeeds")
        save()
    }

    func removeCustomFeed(_ id: String) throws {
        guard customFeeds.contains(where: { $0.id == id }) else { throw CustomFeed.Issue.changed }
        let updated = customFeeds.filter { $0.id != id }
        let encoded = try JSONEncoder().encode(updated)
        customFeeds = updated
        defaults.set(encoded, forKey: "customFeeds")
        disabledSourceIDs.remove(id)
        save()
    }

    /// Validate the entire selection before changing either preference. Persist
    /// the pause list first so a restart cannot activate a newly added address.
    func importPaused(_ feeds: [CustomFeed]) throws {
        guard !feeds.isEmpty else { throw FeedList.Issue.empty }
        var updated = customFeeds
        for value in feeds {
            let feed = try CustomFeed(label: value.label, url: value.url, desk: value.desk)
            try CustomFeed.validate(feed, against: updated, replacing: nil)
            updated.append(feed)
        }
        let paused = disabledSourceIDs.union(updated.dropFirst(customFeeds.count).map(\.id))
        let data = try JSONEncoder().encode(updated)
        defaults.set(paused.sorted(), forKey: "disabledSourceIDs")
        defaults.set(data, forKey: "customFeeds")
        disabledSourceIDs = paused
        customFeeds = updated
    }

    @Published var setupCompleted: Bool
    private let defaults: UserDefaults

    static let readerSizes = 13...24
    static let defaultReaderSize = 17

    /// ⌘+ / ⌘− / ⌘0. Persisted at once so the size survives a crash.
    func adjustReaderSize(by step: Int?) {
        let next = step.map { readerSize + $0 } ?? Self.defaultReaderSize
        let clamped = min(Self.readerSizes.upperBound, max(Self.readerSizes.lowerBound, next))
        guard clamped != readerSize else { return }
        readerSize = clamped
        defaults.set(readerSize, forKey: "readerSize")
    }

    init(defaults: UserDefaults = UserDefaults(suiteName: AppPaths.bundleId) ?? .standard,
         values: [String: Any]? = nil, libraryID: UUID? = nil) {
        self.defaults = defaults
        self.libraryID = libraryID
        let saved = values ?? defaults.dictionaryRepresentation()
        // Existing preferences identify an upgrade. An explicit false survives restarts
        // during unfinished onboarding, even after save() has written other defaults.
        setupCompleted = saved["setupCompleted"] as? Bool
            ?? ["enabledDesks", "autoRefresh", "lookbackHours", "worldMonitorEnabled", "bridgePort", "hermesAPIURL"]
                .contains { saved[$0] != nil }

        autoRefresh = saved["autoRefresh"] as? Bool ?? true
        refreshMinutes = min(120, max(5, saved["refreshMinutes"] as? Int ?? 15))
        worldMonitorEnabled = saved["worldMonitorEnabled"] as? Bool ?? false
        worldMonitorURL = saved["worldMonitorURL"] as? String ?? "http://127.0.0.1:3000"
        worldMonitorVariant = saved["worldMonitorVariant"] as? String ?? "full"
        lookbackHours = min(48, max(2, saved["lookbackHours"] as? Double ?? 12))
        maxPerDesk = min(50, max(5, saved["maxPerDesk"] as? Int ?? 20))
        weatherCity = saved["weatherCity"] as? String ?? "New York"
        hermesAPIURL = saved["hermesAPIURL"] as? String ?? "http://127.0.0.1:8642"
        hermesModel = saved["hermesModel"] as? String ?? "hermes-agent"
        hermesUseCLI = saved["hermesUseCLI"] as? Bool ?? true
        openClawURL = saved["openClawURL"] as? String ?? "ws://127.0.0.1:18789"
        bridgePort = saved["bridgePort"] as? Int ?? 18765
        marketSymbols = saved["marketSymbols"] as? String
            ?? "^GSPC,^DJI,^IXIC,SPY,QQQ,AAPL,MSFT,NVDA,GOOGL,AMZN,META,TSLA,BTC-USD,ETH-USD"
        appearance = AppearanceMode(rawValue: saved["appearance"] as? String ?? "") ?? .system
        markOnSelection = saved["markOnSelection"] as? Bool ?? false
        compactList = saved["compactList"] as? Bool ?? false
        systemTypeface = saved["systemTypeface"] as? Bool ?? false
        readerSize = min(24, max(13, saved["readerSize"] as? Int ?? 17))
        readerSort = ReaderSort(rawValue: saved["readerSort"] as? String ?? "") ?? .latest
        notices = NoticePolicy.load(saved["localNotices"] as? Data)
        menuVisible = saved["showMenuExtra"] as? Bool ?? true
        menuHeadlines = saved["menuHeadlines"] as? Bool ?? false
        bridgeEnabled = saved["bridgeEnabled"] as? Bool ?? false
        agentsEnabled = saved["agentsEnabled"] as? Bool ?? false
        disabledSourceIDs = Set(saved["disabledSourceIDs"] as? [String] ?? [])
        customFeeds = CustomFeed.load(saved["customFeeds"] as? Data)
        if let raw = saved["enabledDesks"] as? [String] {
            enabledDesks = Set(raw.compactMap(Desk.init(rawValue:)))
        } else {
            enabledDesks = Desk.starter
        }
    }

    func save() {
        defaults.set(setupCompleted, forKey: "setupCompleted")
        defaults.set(autoRefresh, forKey: "autoRefresh")
        defaults.set(refreshMinutes, forKey: "refreshMinutes")
        defaults.set(worldMonitorEnabled, forKey: "worldMonitorEnabled")
        defaults.set(worldMonitorURL, forKey: "worldMonitorURL")
        defaults.set(worldMonitorVariant, forKey: "worldMonitorVariant")
        defaults.set(lookbackHours, forKey: "lookbackHours")
        defaults.set(maxPerDesk, forKey: "maxPerDesk")
        defaults.set(weatherCity, forKey: "weatherCity")
        defaults.set(hermesAPIURL, forKey: "hermesAPIURL")
        defaults.set(hermesModel, forKey: "hermesModel")
        defaults.set(hermesUseCLI, forKey: "hermesUseCLI")
        defaults.set(openClawURL, forKey: "openClawURL")
        defaults.set(bridgePort, forKey: "bridgePort")
        defaults.set(marketSymbols, forKey: "marketSymbols")
        defaults.set(appearance.rawValue, forKey: "appearance")
        defaults.set(markOnSelection, forKey: "markOnSelection")
        defaults.set(readerSize, forKey: "readerSize")
        defaults.set(readerSort.rawValue, forKey: "readerSort")
        defaults.set(showMenuExtra, forKey: "showMenuExtra")
        defaults.set(bridgeEnabled, forKey: "bridgeEnabled")
        defaults.set(agentsEnabled, forKey: "agentsEnabled")
        defaults.set(disabledSourceIDs.sorted(), forKey: "disabledSourceIDs")
        defaults.set(enabledDesks.map(\.rawValue), forKey: "enabledDesks")
        defaults.set(libraryID?.uuidString, forKey: "libraryID")
    }

    func beginProfile(importing preferences: MigrationSummary.Preferences? = nil, recovered: Bool = false,
                      importedFeeds: [CustomFeed]? = nil, libraryID: UUID? = nil) {
        if let libraryID { self.libraryID = libraryID }
        // Recovery is offline unless explicitly restoring a reviewed schedule.
        if recovered { autoRefresh = false }
        if let prefs = preferences {
            if let value = prefs.enabledDesks {
                let desks = Set(value.compactMap(Desk.init(rawValue:)))
                if !desks.isEmpty { enabledDesks = desks }
            }
            if let value = prefs.appearance.flatMap(AppearanceMode.init(rawValue:)) { appearance = value }
            if let value = prefs.autoRefresh { autoRefresh = value }
            if let value = prefs.refreshMinutes { refreshMinutes = value }
            if let value = prefs.maxPerDesk { maxPerDesk = value }
            if let value = prefs.lookbackHours { lookbackHours = value }
            if let value = prefs.bridgePort { bridgePort = value }
            if let value = prefs.weatherCity { weatherCity = value }
            if let value = prefs.marketSymbols { marketSymbols = value }
            if let value = prefs.readerSort.flatMap(ReaderSort.init(rawValue:)) { readerSort = value }
            if let value = prefs.readerSize { readerSize = value }
            if let value = prefs.markOnSelection { markOnSelection = value }
            if let value = prefs.showMenuExtra { showMenuExtra = value }
        }
        // A brand-new library marks a story read 750 ms after it is selected.
        // Restored and imported libraries keep their saved or imported choice,
        // and init never changes an existing library's preference.
        if !recovered, preferences?.markOnSelection == nil { markOnSelection = true }
        if let importedFeeds {
            // Even when the owner elects to resume automatic refresh, imported
            // URLs stay paused until each source is explicitly enabled.
            let data = try? JSONEncoder().encode(importedFeeds)
            customFeeds = CustomFeed.load(data)
            disabledSourceIDs = (preferences?.disabledBuiltIns ?? []).union(customFeeds.map(\.id))
            defaults.set(disabledSourceIDs.sorted(), forKey: "disabledSourceIDs")
            defaults.set(data, forKey: "customFeeds")
        } else {
            // Also replace stale feed data on a fresh start or an interrupted
            // first open. Otherwise the next restart would load the old URLs.
            defaults.set(try? JSONEncoder().encode(customFeeds), forKey: "customFeeds")
        }
        agentsEnabled = false
        bridgeEnabled = false
        worldMonitorEnabled = false
        notices = NoticePolicy()
        compactList = false
        systemTypeface = false
        menuHeadlines = false
        setupCompleted = true
        save()
    }

    @Published var credentialError = ""

    var worldMonitorKey: String { readCredential("worldmonitor") }
    var hermesToken: String { readCredential("hermes-api") }
    var openClawToken: String { readCredential("openclaw") }

    private func readCredential(_ account: String) -> String {
        do { return try Keychain.get(credentialAccount(account)) ?? "" }
        catch { credentialError = error.localizedDescription; return "" }
    }
}

enum Keychain {
    struct Operations {
        var update: (CFDictionary, CFDictionary) -> OSStatus
        var add: (CFDictionary) -> OSStatus
        var delete: (CFDictionary) -> OSStatus
        var read: (CFDictionary) -> (OSStatus, Data?)
        static var system: Operations {
            Operations(update: { SecItemUpdate($0, $1) },
                add: { SecItemAdd($0, nil) }, delete: { SecItemDelete($0) },
                read: { query in
                    var out: AnyObject?
                    let status = SecItemCopyMatching(query, &out)
                    return (status, out as? Data)
                })
        }
    }

    struct Failure: LocalizedError {
        let status: OSStatus
        var errorDescription: String? {
            "Keychain operation failed: " + (SecCopyErrorMessageString(status, nil) as String? ?? String(status))
        }
    }

    static func set(_ value: String, account: String, using operations: Operations = .system) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: AppPaths.bundleId,
            kSecAttrAccount as String: account
        ]
        if value.isEmpty {
            let status = operations.delete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
            return
        }
        // Update in place. A failure never deletes the previous credential.
        let data = Data(value.utf8)
        let status = operations.update(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let added = operations.add(add as CFDictionary)
            guard added == errSecSuccess else { throw Failure(status: added) }
        } else if status != errSecSuccess { throw Failure(status: status) }
    }

    static func get(_ account: String, using operations: Operations = .system) throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: AppPaths.bundleId,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        let (status, data) = operations.read(query as CFDictionary)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw Failure(status: status) }
        guard let data, let value = String(data: data, encoding: .utf8) else { throw Failure(status: errSecDecode) }
        return value
    }
}
