import Foundation
import Combine
import UserNotifications

/// A local presentation cursor. Saved-search receipts, read marks and consumer
/// acknowledgements belong to the journal and are never written by this code.
struct NoticePolicy: Codable, Equatable {
    var through: Int?
    var quiet = true
    var start = 22
    var end = 7
    var enabled: Bool { through != nil }

    static func load(_ bytes: Data?) -> Self {
        guard let bytes, let value = try? JSONDecoder().decode(Self.self, from: bytes),
              (0...23).contains(value.start), (0...23).contains(value.end),
              value.start != value.end, (value.through ?? 0) >= 0 else { return Self() }
        return value
    }

    func isQuiet(hour: Int) -> Bool {
        guard quiet else { return false }
        return start < end ? (start..<end).contains(hour) : hour >= start || hour < end
    }
}

struct NoticeBatch: Equatable, Sendable {
    let through: Int
    let matches: Int
    let updates: Int
    var empty: Bool { matches == 0 && updates == 0 }

    // The whole notification is produced from counts. No title, URL, saved
    // query, account, free text, story ID or source label reaches the system.
    var body: String {
        var parts: [String] = []
        if matches > 0 { parts.append(matches == 1 ? "1 saved search match" : "\(matches) saved search matches") }
        if updates > 0 { parts.append(updates == 1 ? "1 followed story updated" : "\(updates) followed stories updated") }
        return parts.joined(separator: " · ")
    }
}

extension StoryStore {
    func noticeBatch(after sequence: Int) throws -> NoticeBatch {
        try withDB(readOnly: true) { db in
            // One SQLite snapshot. Count only unread matches for currently
            // enabled versions and current, unseen revisions of followed stories.
            let values = try run(db, """
                SELECT coalesce((SELECT seq FROM sqlite_sequence WHERE name='events'),0),
                       (SELECT count(*) FROM watch_matches m JOIN watch_alerts a ON m.alert=a.name
                        WHERE m.seq>? AND m.seen_seq<m.seq AND json_extract(a.payload,'$.enabled')=1
                          AND json_extract(a.payload,'$.version')=m.subscription_version),
                       (SELECT count(*) FROM reader_story_state r JOIN reader_catalog c USING(story_id)
                        WHERE r.followed_at IS NOT NULL AND r.follow_seen_seq<c.event_seq AND c.event_seq>?)
                """, [String(sequence), String(sequence)])[0].compactMap(Int.init)
            guard values.count == 3 else { throw Failure.database }
            return NoticeBatch(through: values[0], matches: values[1], updates: values[2])
        }
    }
}

@MainActor
protocol NoticeDelivery: AnyObject {
    func request() async throws -> Bool
    func authorized() async -> Bool
    func post(_ batch: NoticeBatch) async throws
    func clear()
}

@MainActor
final class MacNoticeDelivery: NoticeDelivery {
    nonisolated static let identifier = "WireShadows.Updates"

    // The development override must never request permission or post through
    // an installed copy's Notification Center identity.
    private var available: Bool { AppPaths.bundleId == "ai.shadowfetch.wireshadows" &&
                                  Bundle.main.bundleIdentifier == AppPaths.bundleId }

    func request() async throws -> Bool {
        guard available else { return false }
        return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
    }

    func authorized() async -> Bool {
        guard available else { return false }
        let permission = await UNUserNotificationCenter.current().notificationSettings()
        return permission.authorizationStatus == .authorized
    }

    func post(_ batch: NoticeBatch) async throws {
        guard available, !batch.empty else { return }
        let content = UNMutableNotificationContent()
        content.title = "WireShadows"
        content.body = batch.body
        let request = UNNotificationRequest(identifier: Self.identifier, content: content, trigger: nil)
        try await UNUserNotificationCenter.current().add(request)
    }

    func clear() {
        guard available else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.identifier])
        center.removeDeliveredNotifications(withIdentifiers: [Self.identifier])
    }
}

/// SwiftUI may still be opening the library when a notification launches the
/// app. Hold only a request to reveal the inbox, never article data.
@MainActor
final class NoticeRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NoticeRouter()
    private var reveal: (() -> Void)?
    private var pending = false

    func install() {
        guard AppPaths.bundleId == "ai.shadowfetch.wireshadows",
              Bundle.main.bundleIdentifier == AppPaths.bundleId else { return }
        UNUserNotificationCenter.current().delegate = self
    }

    func connect(_ action: @escaping () -> Void) {
        reveal = action
        if pending { pending = false; action() }
    }

    func receive(_ identifier: String, open: Bool) {
        guard identifier == MacNoticeDelivery.identifier, open else { return }
        if let reveal { reveal() } else { pending = true }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        await receive(response.notification.request.identifier,
                      open: response.actionIdentifier == UNNotificationDefaultActionIdentifier)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        notification.request.identifier == MacNoticeDelivery.identifier ? [.banner, .list] : []
    }
}

@MainActor
final class ReaderNotices: ObservableObject {
    private let settings: SettingsStore
    private let journal: StoryStore
    private let destination: NoticeDelivery
    private let hour: () -> Int
    private var dirty = false
    private var generation = 0
    @Published private(set) var authorizing = false
    @Published private(set) var processing = false
    @Published private(set) var status = ""

    init(settings: SettingsStore, journal: StoryStore, destination: NoticeDelivery,
         hour: @escaping () -> Int = { Calendar.current.component(.hour, from: Date()) }) {
        self.settings = settings
        self.journal = journal
        self.destination = destination
        self.hour = hour
    }

    private let denied = "Notifications are unavailable. Check System Settings → Notifications → WireShadows. Your Alerts inbox still works."

    func enable() async {
        guard !authorizing, !processing, !settings.notices.enabled else { return }
        authorizing = true
        defer { authorizing = false }
        let current = generation
        do {
            guard try await destination.request(), await destination.authorized() else {
                status = denied
                return
            }
            // No retrospective alerts. Start with the current sequence at opt-in.
            let head = try await batch(after: Int.max)
            guard current == generation else { return }
            settings.notices.through = head.through
            status = "Notifications are on for future updates."
            changed()
        } catch { status = "Couldn’t turn on notifications. Try again after checking the library and permissions." }
    }

    func disable() {
        generation &+= 1
        dirty = false
        settings.notices.through = nil
        destination.clear()
        status = ""
    }

    private func batch(after sequence: Int) async throws -> NoticeBatch {
        let journal = journal
        return try await Task.detached(priority: .utility) { try journal.noticeBatch(after: sequence) }.value
    }

    /// Reuse the existing launch and journal-change signals. No extra polling,
    /// background service, scheduled wakeup or push registration.
    func changed() {
        guard settings.notices.enabled, !settings.notices.isQuiet(hour: hour()) else { return }
        dirty = true
        guard !processing else { return }
        processing = true
        Task {
            defer { processing = false }
            while dirty {
                dirty = false
                await review()
            }
        }
    }

    private func review() async {
        guard let cursor = settings.notices.through else { return }
        let current = generation
        do {
            let batch = try await batch(after: cursor)
            guard generation == current, batch.through > cursor else { return }
            if !batch.empty {
                let allowed = await destination.authorized()
                guard generation == current, !settings.notices.isQuiet(hour: hour()) else { return }
                guard allowed else {
                    disable()
                    status = denied
                    return
                }
                try await destination.post(batch)
                guard generation == current else { destination.clear(); return }
                status = "Last submitted \(Date().formatted(date: .abbreviated, time: .shortened))"
            }
            settings.notices.through = batch.through
        } catch {
            guard generation == current else { return }
            status = "Couldn’t submit updates. WireShadows will retry on the next library change."
        }
    }
}
