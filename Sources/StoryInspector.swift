import SwiftUI

/// Health of one checked source, in plain words for the inspector.
struct SourceHealthSummary: Equatable, Sendable {
    let state: String
    let circuit: String
    let lastSuccess: Date?
    let lastAttempt: Date?
    let nextRetry: Date?
    let failures: Int
    let error: String

    init?(row: [String: Any]) {
        func date(_ key: String) -> Date? {
            guard let value = (row[key] as? NSNumber)?.doubleValue, value > 0 else { return nil }
            return Date(timeIntervalSince1970: value)
        }
        guard row["source"] is String else { return nil }
        state = row["last_state"] as? String ?? "unknown"
        circuit = row["circuit"] as? String ?? "ready"
        lastSuccess = date("last_success")
        lastAttempt = date("last_attempt")
        nextRetry = date("next_retry")
        failures = (row["failure_streak"] as? NSNumber)?.intValue ?? 0
        error = row["last_error"] as? String ?? ""
    }

    var title: String {
        switch circuit {
        case "open": return "Paused after repeated failures"
        case "backoff": return "Waiting before the next try"
        case "probing": return "Checking now"
        default:
            switch state {
            case "success": return "Working"
            case "partial": return "Partly working"
            case "unavailable": return "Unavailable"
            default: return "Not checked yet"
            }
        }
    }

    var symbol: String {
        switch (circuit, state) {
        case ("open", _), (_, "unavailable"): return "exclamationmark.triangle"
        case ("backoff", _), (_, "partial"): return "clock.badge.exclamationmark"
        case (_, "success"): return "checkmark.circle"
        default: return "questionmark.circle"
        }
    }

    /// Match the publisher name against the source labels that were checked.
    static func find(_ source: String, in rows: [[String: Any]]) -> SourceHealthSummary? {
        let name = source.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !name.isEmpty else { return nil }
        return rows.first { ($0["source"] as? String)?.lowercased() == name }.flatMap(SourceHealthSummary.init(row:))
    }
}

/// Story metadata and source health beside the reader (⌃⌘I).
struct StoryInspector: View {
    @ObservedObject var reader: ReaderModel
    let item: ReaderItem?
    @State private var health: SourceHealthSummary?
    @State private var healthLoaded = false

    var body: some View {
        Group {
            if let item {
                Form {
                    Section("Source") {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: item.article.source).font(.title3.weight(.semibold))
                            Text(verbatim: item.article.host.isEmpty ? "Website unavailable" : item.article.host)
                                .font(.callout).foregroundStyle(Theme.textMed)
                        }.textSelection(.enabled).padding(.vertical, 4)
                        if let link = item.link {
                            Link(destination: link) { Label("Open Original", systemImage: "arrow.up.right.square") }
                                .help(link.absoluteString)
                        }
                    }
                    Section("Source Health") {
                        if let health {
                            Label(health.title, systemImage: health.symbol)
                                .symbolRenderingMode(.hierarchical)
                            if let date = health.lastSuccess { dateRow("Last success", date) }
                            if let date = health.lastAttempt { dateRow("Last check", date) }
                            if let date = health.nextRetry, date > .now { dateRow("Next try", date) }
                            if health.failures > 0 {
                                LabeledContent("Failures in a row") { Text("\(health.failures)").monospacedDigit() }
                            }
                            if !health.error.isEmpty {
                                LabeledContent("Last problem") { Text(verbatim: health.error.replacingOccurrences(of: "_", with: " ")) }
                            }
                        } else {
                            Text(healthLoaded ? "No check recorded for this publisher yet." : "Loading…")
                                .foregroundStyle(Theme.textMed)
                        }
                        Button("Manage Sources…") { reader.panel = .sources }
                    }
                    Section("Story") {
                        LabeledContent("Desks") { Text(item.article.desks.map(\.title).joined(separator: ", ")) }
                        if let date = item.article.published { dateRow("Published", date) }
                        if let date = item.firstSeen { dateRow("First observed", date) }
                        if let date = item.changedAt, item.revision > 1 { dateRow("Updated", date) }
                        LabeledContent("Revision") { Text("\(item.revision)").monospacedDigit() }
                        LabeledContent("Reports") { Text("\(item.reportCount)").monospacedDigit() }
                    }
                    Section("Your Research") {
                        LabeledContent("Status") { Text(item.unread ? (item.updatedSinceRead ? "Updated since read" : "Unread") : "Read") }
                        LabeledContent("Saved") { Text(item.saved ? "Yes" : "No") }
                        LabeledContent("Following") { Text(item.following ? "Yes" : "No") }
                        if let date = item.readAt { dateRow("Last read", date) }
                        Button("Edit Notes and Drafts…") { reader.panel = .editor(item.id) }
                    }
                }
                .formStyle(.grouped)
                .task(id: item.article.source) { await loadHealth(item.article.source) }
            } else {
                ContentUnavailableView("No Story Selected", systemImage: "info.circle",
                                       description: Text("Select a story to see its source, health and history."))
            }
        }
        .inspectorColumnWidth(min: 240, ideal: 280, max: 380)
        .accessibilityLabel("Story inspector")
    }

    private func dateRow(_ label: String, _ date: Date) -> some View {
        LabeledContent(label) {
            Text(date.formatted(date: .numeric, time: .shortened)).monospacedDigit()
                .font(.callout).foregroundStyle(Theme.textMed)
                .help(date.formatted(date: .complete, time: .standard))
        }
    }

    private func loadHealth(_ source: String) async {
        healthLoaded = false
        health = nil
        let monitor = reader.engine.store.health
        let found = await Task.detached(priority: .utility) {
            SourceHealthSummary.find(source, in: (try? monitor.list()) ?? [])
        }.value
        guard !Task.isCancelled else { return }
        health = found
        healthLoaded = true
    }
}
