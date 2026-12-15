import SwiftUI
import AppKit

struct StoryReaderView: View {
    enum Tab: String { case article, compare, history }
    @ObservedObject var reader: ReaderModel
    @ObservedObject private var settings = SettingsStore.shared
    let item: ReaderItem
    @State private var tab: Tab = .article
    @State private var showDraft = false
    @State private var reports: [ReaderReport] = []
    @State private var left = 0
    @State private var right = 1

    init(reader: ReaderModel, item: ReaderItem, initialTab: Tab = .article) {
        self.reader = reader
        self.item = item
        _tab = State(initialValue: initialTab)
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Story view", selection: $tab) {
                Text("Story").tag(Tab.article)
                Text("Reports (\(item.reportCount))").tag(Tab.compare)
                Text("Timeline").tag(Tab.history)
            }
            .pickerStyle(.segmented).labelsHidden()
            .frame(maxWidth: 410).padding(.horizontal, 24).padding(.vertical, 15)
            Divider()
            if tab != .article { attribution; Divider() }
            GeometryReader { viewport in
                ScrollView {
                    VStack(alignment: .leading, spacing: 21) {
                        switch tab {
                        case .article: article
                        case .compare: comparison(sideBySide: viewport.size.width >= 600)
                        case .history: history
                        }
                    }
                    // About 70 characters per line at any reader text size.
                    .frame(maxWidth: tab == .compare ? 920 : CGFloat(settings.readerSize) * 40, alignment: .leading)
                    .padding(.horizontal, 30).padding(.vertical, 27)
                    .frame(maxWidth: .infinity, alignment: .top)
                }.id(tab)
            }
        }
        .task(id: item.article.storyJSON) {
            let value = item
            let loaded = await Task.detached(priority: .userInitiated) { value.reports() }.value
            guard !Task.isCancelled else { return }
            reports = loaded
            if let main = loaded.firstIndex(where: { $0.url == item.article.url }) {
                left = main
                right = main == 0 ? 1 : 0
            }
        }
    }

    @ViewBuilder private var article: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(item.article.desks.map(\.title).joined(separator: "  /  ").uppercased())
                    .font(.caption.weight(.bold)).tracking(0.9).foregroundStyle(Color.accentColor)
                Spacer()
                if item.revision > 1 {
                    Button("Revision \(item.revision)") { tab = .history }.buttonStyle(.link).font(.callout)
                }
            }
            Text(verbatim: item.article.title)
                .font(.system(size: CGFloat(settings.readerSize + 14), weight: .bold, design: .serif))
                .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: item.article.source).font(.headline).textSelection(.enabled)
                if let date = item.article.published {
                    Text("Published \(date.formatted(date: .long, time: .shortened))")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Publication time unavailable").foregroundStyle(.secondary)
                }
            }
            .font(.callout)
        }
        actionBar
        if item.followUpdate {
            HStack {
                Label("New revision for a followed story", systemImage: "star.fill")
                Spacer()
                Button("Mark Seen") { reader.change(item, .seen(item.event)) }.disabled(reader.writing)
            }.font(.callout).padding(12).background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        }
        if !item.note.isEmpty {
            Label(item.note, systemImage: "exclamationmark.triangle").font(.callout)
                .padding(12).background(Color.orange.opacity(0.11), in: RoundedRectangle(cornerRadius: 8))
        }
        Divider()
        VStack(alignment: .leading, spacing: 10) {
            Text("Source excerpt").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            if !item.article.summary.isEmpty && item.article.summary != item.article.title {
                Text(verbatim: item.article.summary)
                    .font(.system(size: CGFloat(settings.readerSize), design: .serif))
                    .lineSpacing(6).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("This source provided a headline only. Open the original to read the report.")
                    .foregroundStyle(.secondary)
            }
            if let url = item.link {
                Link(destination: url) { Label(item.article.host, systemImage: "arrow.up.right.square") }
                    .font(.callout).help(url.absoluteString)
            } else {
                Label("The original link is unavailable because the saved address is invalid.",
                      systemImage: "link.badge.plus").foregroundStyle(.secondary)
            }
        }
        evidence
        Divider()
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Label("Research", systemImage: "books.vertical").font(.headline)
                Spacer()
                Button("Edit and Drafts…") { reader.panel = .editor(item.id) }
            }
            if !item.article.hashtags.isEmpty {
                Text(item.article.hashtags.joined(separator: "   ")).font(.callout)
                    .foregroundStyle(.secondary).textSelection(.enabled)
            }
            DisclosureGroup("X draft", isExpanded: $showDraft) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(verbatim: item.article.tweet.isEmpty ? "Draft unavailable" : item.article.tweet).textSelection(.enabled)
                    HStack {
                        Text("\(item.article.tweetChars) / 280 weighted characters").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Copy") {
                            reader.engine.copyTweet(item.article)
                            reader.toast(reader.engine.status)
                        }.disabled(!item.safeLinks || item.article.tweet.isEmpty || item.article.tweetChars > 280)
                    }
                }.padding(.top, 8)
            }
        }
    }

    /// Keeps the publisher and a way to the original visible on every tab.
    private var attribution: some View {
        HStack(spacing: 8) {
            Image(systemName: "newspaper").foregroundStyle(.secondary).accessibilityHidden(true)
            Text(verbatim: item.article.source).font(.callout.weight(.medium)).lineLimit(1)
            if !item.article.host.isEmpty {
                Text(verbatim: item.article.host).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button { reader.engine.openStory(item.article) } label: {
                Label("Open Original", systemImage: "arrow.up.right")
            }
            .controlSize(.small).disabled(item.link == nil)
            .help("Open the publisher’s page in your browser")
        }
        .padding(.horizontal, 24).padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Source: \(item.article.source)")
    }

    private var actionBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 9) { actionButtons }
            HStack(spacing: 9) { actionButtons }.labelStyle(.iconOnly)
        }
    }

    @ViewBuilder private var actionButtons: some View {
        Button { reader.engine.openStory(item.article) } label: {
            Label("Open Original", systemImage: "arrow.up.right")
        }.buttonStyle(.borderedProminent).disabled(item.link == nil)
            .help("Open the publisher’s page in your browser")
        Button { reader.bookmark(item) } label: {
            Label(item.saved ? "Saved" : "Save", systemImage: item.saved ? "bookmark.fill" : "bookmark")
        }.disabled(reader.writing).help(item.saved ? "Remove from Saved (⌘S)" : "Save for later (⌘S)")
        Button { reader.change(item, .follow(!item.following)) } label: {
            Label(item.following ? "Following" : "Follow", systemImage: item.following ? "star.fill" : "star")
        }.disabled(reader.writing).help(item.following ? "Stop following (⇧⌘L)" : "Follow new revisions (⇧⌘L)")
        Button { reader.change(item, .read(item.unread)) } label: {
            Label(item.unread ? "Mark Read" : "Mark Unread", systemImage: item.unread ? "envelope.open" : "envelope.badge")
        }.disabled(reader.writing).help(item.unread ? "Mark read (⇧⌘U)" : "Mark unread (⇧⌘U)")
        if let link = item.link {
            ShareLink(item: link, subject: Text(verbatim: item.article.title), message: Text(verbatim: item.article.source)) {
                Label("Share", systemImage: "square.and.arrow.up")
            }.help("Share the publisher link")
        }
    }

    private var evidence: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { tab = .compare } label: {
                HStack {
                    Image(systemName: "square.stack").foregroundStyle(Color.accentColor).frame(width: 20)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.reportCount == 1 ? "Source details" : "Compare \(item.reportCount) reports").font(.headline)
                        Text(reports.prefix(4).map(\.source).joined(separator: " · "))
                            .font(.callout).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Divider()
            Button { tab = .history } label: {
                HStack {
                    Image(systemName: "clock.arrow.circlepath").foregroundStyle(Color.accentColor).frame(width: 20)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Story timeline").font(.headline)
                        if let time = item.revision > 1 ? item.changedAt : item.firstSeen {
                            Text((item.revision > 1 ? "Updated " : "First observed ") + time.formatted(date: .abbreviated, time: .shortened))
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
        }.padding(15).background(Color(nsColor: .quaternaryLabelColor).opacity(0.4),
                                 in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder private func comparison(sideBySide: Bool) -> some View {
        Text(item.reportCount == 1 ? "Source details" : "Compare reports")
            .font(.title.bold()).accessibilityAddTraits(.isHeader)
        Text("Reports can share a wire service or an original source. Multiple links do not establish independent confirmation.")
            .foregroundStyle(.secondary)
        if item.grouping == "legacy-title-overlap" {
            Label("This group was assembled by the older title-matching rule. Check each original before relying on the grouping.",
                  systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
        }
        if !item.note.isEmpty { Text(verbatim: item.note).font(.headline) }
        if reports.count > 1 {
            let layout = sideBySide
                ? AnyLayout(HStackLayout(alignment: .top, spacing: 14))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: 18))
            layout {
                reportColumn("First report", selection: $left, other: $right)
                Divider()
                reportColumn("Second report", selection: $right, other: $left)
            }
        } else if let report = reports.first {
            ReportDetail(report: report)
        } else { ProgressView() }
        Divider()
        Button("Repair Grouping…") { reader.panel = .repair(item.id) }
            .disabled(reader.engine.working)
    }

    private func reportColumn(_ label: String, selection: Binding<Int>, other: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker(label, selection: Binding(get: { selection.wrappedValue }, set: { value in
                if value == other.wrappedValue { other.wrappedValue = selection.wrappedValue }
                selection.wrappedValue = value
            })) {
                ForEach(reports) { report in
                    Text("\(report.id + 1). \(report.source)").tag(report.id)
                }
            }.labelsHidden().accessibilityLabel(label)
            if reports.indices.contains(selection.wrappedValue) {
                ReportDetail(report: reports[selection.wrappedValue])
            }
        }.frame(minWidth: 0, maxWidth: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private var history: some View {
        Text("Timeline").font(.title.bold()).accessibilityAddTraits(.isHeader)
        VStack(alignment: .leading, spacing: 9) {
            if let date = item.article.published { dateRow("Published", date) }
            if let date = item.firstSeen { dateRow("First observed", date) }
            if let date = item.changedAt { dateRow("Revision \(item.revision)", date) }
            if let date = item.readAt, let revision = item.readRevision { dateRow("Read revision \(revision)", date) }
            if let date = item.followedAt { dateRow("Followed", date) }
        }
        StoryHistoryView(store: reader.engine.stories, storyID: item.id, revision: item.revision)
    }

    private func dateRow(_ text: String, _ date: Date) -> some View {
        LabeledContent(text) { Text(date.formatted(date: .abbreviated, time: .standard)).monospacedDigit() }
    }
}

private struct ReportDetail: View {
    let report: ReaderReport
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: report.source).font(.headline)
            if let location = report.location, !location.isEmpty {
                Label(location, systemImage: "mappin.and.ellipse").font(.callout).foregroundStyle(.secondary)
            }
            Text(verbatim: report.title).font(.title3.weight(.semibold)).fontDesign(.serif)
            if let date = report.published {
                Text("Published \(date.formatted(date: .abbreviated, time: .shortened))")
                    .font(.callout).foregroundStyle(.secondary)
            } else { Text("Publication time unavailable").font(.caption).foregroundStyle(.secondary) }
            if !report.excerpt.isEmpty && report.excerpt != report.title {
                Text(verbatim: report.excerpt).font(.body).lineSpacing(4)
            }
            if let url = ArticleURL.validated(report.url) {
                Link(destination: url) { Label("Open Original", systemImage: "arrow.up.right") }
                    .help(url.absoluteString)
            } else { Text("Invalid historical link").foregroundStyle(.secondary) }
            ForEach(report.observations) { value in
                Divider()
                VStack(alignment: .leading, spacing: 7) {
                    Text((value.id.hasPrefix("feed.") ? "Custom feed" : value.id == "worldmonitor" ? "World Monitor" : value.id.capitalized)
                         + (value.id == report.provider ? " · Selected" : "")).font(.callout.bold())
                    if value.source != report.source, !value.source.isEmpty { Text(verbatim: value.source) }
                    if let date = value.seen { Text("Observed \(date.formatted())").font(.caption).foregroundStyle(.secondary) }
                    if let date = value.published, date != report.published { Text("Published \(date.formatted())").font(.caption) }
                    if value.title != report.title { Text(verbatim: value.title).fontWeight(.medium) }
                    if value.excerpt != report.excerpt { Text(verbatim: value.excerpt) }
                }
            }
        }.textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }
}
