import SwiftUI

private struct StoryHistoryEntry: Identifiable, Sendable {
    let id: Int
    let revision: Int
    let gap: Bool
    let change: String
    let time: String
    let oldTitle: String?
    let title: String
    let oldSummary: String?
    let summary: String?
    let fields: [String]
}

struct StoryHistoryView: View {
    let store: StoryStore
    let storyID: String
    let revision: Int
    @State private var entries: [StoryHistoryEntry] = []
    @State private var error = ""
    @State private var cursors: [Int] = []
    @State private var earlier: Int?
    @State private var loading = false
    @State private var retry = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Recorded revisions").font(.headline)
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                if earlier != nil || !cursors.isEmpty {
                    Button("Newer") { _ = cursors.popLast() }.disabled(loading || cursors.isEmpty)
                    Text("Page \(cursors.count + 1)").font(.caption)
                    Button("Older") { if let earlier { cursors.append(earlier) } }.disabled(loading || earlier == nil)
                }
            }
            Text("Newest first. A provider observation can repeat a report from another source.")
                .font(.caption).foregroundStyle(Theme.textLow)
            if !error.isEmpty {
                Text(error).foregroundStyle(Theme.warning)
                Button("Retry") { retry &+= 1 }
            }
            ForEach(entries) { entry in
                DisclosureGroup("Revision \(entry.revision) · \(entry.change.capitalized)") {
                    VStack(alignment: .leading, spacing: 8) {
                        if entry.gap {
                            Text("The previous revision is missing from the retained history. Check your research archive for an earlier copy.")
                                .font(.caption).foregroundStyle(Theme.warning)
                        }
                        Text(entry.time).font(.caption).foregroundStyle(Theme.textLow)
                        if let old = entry.oldTitle, old != entry.title {
                            Text("Earlier headline").font(.caption.bold())
                            Text(old).foregroundStyle(Theme.textMed)
                            Text("Updated headline").font(.caption.bold())
                        }
                        Text(entry.title)
                        if let summary = entry.summary {
                            if let old = entry.oldSummary {
                                Text("Earlier summary").font(.caption.bold())
                                Text(old).foregroundStyle(Theme.textMed)
                            }
                            Text(entry.gap ? "Recorded summary" : "Updated summary").font(.caption.bold())
                            Text(summary)
                        }
                        if !entry.gap && !entry.fields.isEmpty {
                            Text("Changes · " + entry.fields.joined(separator: ", "))
                                .font(.caption).foregroundStyle(Theme.textLow)
                        }
                    }.padding(.vertical, 6).textSelection(.enabled)
                }
            }
        }
        .padding(10).anbCard()
        .onChange(of: storyID) { cursors = [] }
        .onChange(of: revision) { cursors = [] }
        .task(id: "\(storyID):\(revision):\(cursors.last ?? 0):\(retry)") {
            let db = store, id = storyID, before = cursors.last ?? Int.max
            error = ""
            loading = true
            earlier = nil
            entries = []
            defer { if !Task.isCancelled { loading = false } }
            do {
                let loaded = try await Task.detached(priority: .utility) {
                    let page = try db.revisionPage(id, before: before)
                    let records = page.rows.reversed().map { row -> StoryHistoryEntry in
                        let story = row["story"] as? [String: Any] ?? [:]
                        let diff = row["diff"] as? [String: [String: Any]] ?? [:]
                        let stamp = story["updated_at"] as? String ?? ""
                        return StoryHistoryEntry(id: row["seq"] as? Int ?? 0,
                            revision: story["revision"] as? Int ?? 0,
                            gap: row["history_gap_before"] as? Bool ?? false,
                            change: story["change"] as? String ?? "recorded",
                            time: DateStamp.parse(stamp)?.formatted(date: .long, time: .standard) ?? stamp,
                            oldTitle: diff["title"]?["before"] as? String,
                            title: story["title"] as? String ?? "",
                            oldSummary: diff["summary"]?["before"] as? String,
                            summary: (diff["summary"]?["after"] ?? story["summary"]) as? String,
                            fields: diff.keys.sorted())
                    }
                    return (records, page.earlier)
                }.value
                guard !Task.isCancelled else { return }
                entries = loaded.0
                earlier = loaded.1
                if entries.isEmpty { self.error = "No revisions are available in the current journal." }
            } catch {
                if !Task.isCancelled { self.error = "Story history could not be loaded. Try again after the current fetch." }
            }
        }
    }
}
