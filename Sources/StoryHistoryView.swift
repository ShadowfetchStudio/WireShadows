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

    var summaryLabel: String {
        if gap { return "Gap in history" }
        if revision == 1 { return "First report" }
        let titles = ["title": "Headline", "summary": "Excerpt", "sources": "Reports",
                      "desks": "Desks", "disagreement": "Disagreement"]
        return fields.isEmpty ? change.capitalized : fields.map { titles[$0] ?? $0 }.joined(separator: " · ")
    }
}

struct StoryHistoryView: View {
    let store: StoryStore
    let storyID: String
    let revision: Int
    var seenThrough: Int? = nil
    @State private var entries: [StoryHistoryEntry] = []
    @State private var error = ""
    @State private var cursors: [Int] = []
    @State private var earlier: Int?
    @State private var loading = false
    @State private var retry = 0
    @State private var expanded = Set<Int>()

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
            Text(seenThrough == nil ? "Newest first. Separate reports can share a source." :
                "Newest changes appear first.")
                .font(.callout).foregroundStyle(Theme.textMed)
            if !error.isEmpty {
                Text(error).foregroundStyle(Theme.warning)
                Button("Retry") { retry &+= 1 }
            }
            ForEach(entries) { entry in
                DisclosureGroup(isExpanded: Binding(get: { expanded.contains(entry.id) }, set: { show in
                    if show { expanded.insert(entry.id) } else { expanded.remove(entry.id) }
                })) {
                    VStack(alignment: .leading, spacing: 8) {
                        if entry.gap {
                            Text("The previous revision is missing from the retained history. Check your research archive for an earlier copy.")
                                .font(.caption).foregroundStyle(Theme.warning)
                        }
                        Text(entry.time).font(.callout).foregroundStyle(Theme.textMed)
                        if let old = entry.oldTitle, old != entry.title {
                            Text("Earlier headline").font(.caption.bold())
                            Text(old).foregroundStyle(Theme.textMed)
                            Text("Updated headline").font(.caption.bold())
                        }
                        Text(entry.title)
                        if let old = entry.oldSummary, !old.isEmpty {
                            Text("Earlier excerpt").font(.caption.bold())
                            Text(old).foregroundStyle(Theme.textMed)
                        }
                        if let summary = entry.summary, !summary.isEmpty {
                            Text(entry.oldSummary == nil ? "Recorded excerpt" : "Updated excerpt").font(.caption.bold())
                            Text(summary)
                        } else if entry.oldSummary?.isEmpty == false {
                            Text("No excerpt in this revision.").foregroundStyle(Theme.textMed)
                        }
                    }.padding(.vertical, 8).lineSpacing(3).textSelection(.enabled)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        if let seenThrough, entry.id > seenThrough {
                            Label("Unseen update", systemImage: "star.fill")
                                .font(.caption.weight(.semibold)).foregroundStyle(Theme.textMed)
                        }
                        Text("Revision \(entry.revision) · \(entry.change.capitalized)").font(.headline)
                        if entry.gap || entry.revision == 1 || !entry.fields.isEmpty {
                            Text(entry.summaryLabel).font(.callout).foregroundStyle(entry.gap ? Theme.warning : Theme.textMed)
                        }
                    }.padding(.vertical, 4)
                }
                if entry.id != entries.last?.id { Divider() }
            }
        }
        .padding(16).anbCard()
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
                let worker = Task.detached(priority: .utility) {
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
                }
                let loaded = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: { worker.cancel() }
                guard !Task.isCancelled else { return }
                expanded = Set(loaded.0.prefix(1).map(\.id))
                entries = loaded.0
                earlier = loaded.1
                if entries.isEmpty { self.error = "No revisions are available in the current journal." }
            } catch {
                if !Task.isCancelled { self.error = "Story history could not be loaded. Try again after the current fetch." }
            }
        }
    }
}
