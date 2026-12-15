import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Capture only source metadata from a single reader page. No editorial
/// payload, user search terms, draft, approval or agent state enters a digest.
struct ReadingDigest: Identifiable {
    enum Scope: String, CaseIterable, Identifiable {
        case page = "This Page", unread = "Unread", updates = "Followed Updates"
        var id: Self { self }
    }

    struct Entry {
        let title: String
        let credit: String
        let excerpt: String
        let link: String
        let unread: Bool
        let updated: Bool
    }

    let id = UUID()
    let title: String
    let created: Date
    let entries: [Entry]

    init(section: ReaderSection, page: Int, items: [ReaderItem], created: Date = Date()) {
        title = "\(section.title) · Page \(page)"
        self.created = created
        entries = items.prefix(50).map { item in
            let name = Self.clean(item.article.title, limit: 480)
            let source = Self.clean(item.article.source, limit: 200)
            let date = item.article.published.map { "Published " + $0.formatted(date: .abbreviated, time: .shortened) }
                ?? "Publication time unknown"
            let summary = Self.clean(item.article.summary, limit: 400)
            let count = item.reportCount == 1 ? "1 report" : "\(item.reportCount) reports"
            return Entry(title: name.isEmpty ? "Untitled report" : name,
                         credit: "\(source.isEmpty ? "Unknown source" : source) · \(date) · Revision \(item.revision) · \(count)",
                         excerpt: summary == name ? "" : summary,
                         link: item.link?.absoluteString ?? "Invalid publisher link withheld",
                         unread: item.unread, updated: item.followUpdate)
        }
    }

    private static func clean(_ value: String, limit: Int) -> String {
        let scalars = value.unicodeScalars.prefix(limit + 1).map { scalar -> Unicode.Scalar in
            if CharacterSet.controlCharacters.contains(scalar) || scalar.properties.isBidiControl { return " " }
            return scalar
        }
        let content = String(String.UnicodeScalarView(scalars.prefix(limit))).split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        return content + (scalars.count > limit ? "…" : "")
    }

    func selected(_ scope: Scope) -> [Entry] {
        switch scope {
        case .page: entries
        case .unread: entries.filter(\.unread)
        case .updates: entries.filter(\.updated)
        }
    }

    func text(scope: Scope, limit: Int, excerpts: Bool) -> String {
        let rows = selected(scope).prefix(max(0, min(50, limit)))
        guard !rows.isEmpty else { return "" }
        var lines = ["WireShadows · \(title)", "Prepared \(created.formatted(date: .long, time: .shortened))",
                     "Source links for review. Grouped reports can share an origin.", ""]
        for (offset, item) in rows.enumerated() {
            lines.append("\(offset + 1). \(item.title)")
            lines.append(item.credit)
            if excerpts && !item.excerpt.isEmpty { lines.append("Source excerpt · \(item.excerpt)") }
            lines.append(item.link)
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}

struct DigestView: View {
    let digest: ReadingDigest
    @Environment(\.dismiss) private var dismiss
    @State private var scope = ReadingDigest.Scope.page
    @State private var limit = 10
    @State private var excerpts = false
    @State private var status = ""
    @State private var writing = false

    var body: some View {
        let total = digest.selected(scope).count
        let count = min(total, limit)
        let text = digest.text(scope: scope, limit: limit, excerpts: excerpts)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Reading digest", systemImage: "doc.text").font(.title2.bold())
                Spacer()
                Text(digest.title).foregroundStyle(.secondary)
            }
            Text("Preview the current list in order. This local digest includes publisher links and leaves out private notes and drafts.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 18) {
                Picker("Include", selection: $scope) {
                    ForEach(ReadingDigest.Scope.allCases) { choice in
                        Text(choice.rawValue).tag(choice)
                    }
                }.labelsHidden().frame(width: 162)
                Stepper("First \(count) of \(total)", value: Binding(
                    get: { max(1, count) }, set: { limit = $0 }
                ), in: 1...max(total, 1)).disabled(total < 2)
                Spacer()
                Toggle("Include excerpts", isOn: $excerpts).toggleStyle(.checkbox)
            }
            .disabled(writing)
            Group {
                if text.isEmpty {
                    ContentUnavailableView("No matching stories", systemImage: "text.badge.minus",
                        description: Text("Try This Page, or adjust the filters in the reader."))
                } else {
                    ScrollView {
                        Text(verbatim: text).font(.system(.body, design: .monospaced))
                            .lineSpacing(3).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(18)
                    }.id(scope)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Text(status.isEmpty ? "Review attribution and rights before sharing." : status)
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction).disabled(writing)
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    status = NSPasteboard.general.setString(text, forType: .string) ? "Copied to the clipboard." : "Couldn’t copy."
                }.disabled(text.isEmpty || writing)
                Button("Save Text…") { save(text) }.buttonStyle(.borderedProminent).disabled(text.isEmpty || writing)
            }
        }.padding(24).frame(width: 690, height: 528)
            .interactiveDismissDisabled(writing)
            .onChange(of: text) { status = "" }
    }

    private func save(_ text: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "WireShadows \(digest.created.ISO8601Format().prefix(10)).txt"
        panel.message = "Choose a new file name. Existing files are preserved."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        writing = true
        Task {
            defer { writing = false }
            do {
                try await Task.detached(priority: .userInitiated) { try PrivateExport.write(Data(text.utf8), to: url) }.value
                status = "Saved \(url.lastPathComponent)"
            } catch { status = "Choose a new name in a writable folder." }
        }
    }
}
