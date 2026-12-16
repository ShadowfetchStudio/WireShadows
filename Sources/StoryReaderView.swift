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

    init(reader: ReaderModel, item: ReaderItem, initialTab: Tab? = nil) {
        self.reader = reader
        self.item = item
        _tab = State(initialValue: initialTab ?? (reader.reviewingUpdates ? .history : .article))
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
            if item.followUpdate && tab == .history {
                updateBar
                Divider()
            }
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
                    .padding(.horizontal, viewport.size.width < 500 ? 20 : 34).padding(.vertical, 28)
                    .frame(maxWidth: .infinity, alignment: .top)
                }.id(tab)
            }
        }
        .background(Theme.paper)
        .onChange(of: reader.reviewingUpdates) { _, reviewing in
            tab = reviewing ? .history : .article
        }
        .task(id: tab == .history ? nil : item.article.storyJSON) {
            guard tab != .history else { return }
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

    private var updateBar: some View {
        HStack(spacing: 10) {
            Label("Updates through revision \(item.revision)", systemImage: "star.fill")
                .font(.callout.weight(.medium))
            Spacer(minLength: 0)
            Button("Mark Seen") { reader.markUpdateSeen(item) }
                .disabled(reader.loading || reader.writing)
                .accessibilityLabel("Mark updates through revision \(item.revision) seen")
                .help("Acknowledge these revisions without changing read status (⇧⌘M)")
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
        .background(Color.accentColor.opacity(0.08))
    }

    @ViewBuilder private var article: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Image(systemName: item.article.desk.systemImage)
                    .foregroundStyle(Color.accentColor).accessibilityHidden(true)
                Text(item.article.desks.map(\.title).joined(separator: "  ·  "))
                    .font(.callout.weight(.semibold)).foregroundStyle(Theme.textMed)
                Spacer(minLength: 6)
                if item.revision > 1 {
                    Button("Revision \(item.revision)") { tab = .history }.buttonStyle(.plain).font(.callout.weight(.medium)).fixedSize().help("Show the story timeline")
                }
            }
            Text(verbatim: item.article.title)
                .font(.system(size: CGFloat(settings.readerSize + 13), weight: .semibold, design: settings.readingDesign))
                .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled).accessibilityAddTraits(.isHeader)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 9) { byline }.fixedSize()
                VStack(alignment: .leading, spacing: 4) { byline }
            }
        }
        actionBar
        if item.followUpdate {
            HStack {
                Button { tab = .history } label: {
                    Label("Review changes", systemImage: "star.fill")
                }.buttonStyle(.link)
                Spacer()
                Button("Mark Seen") { reader.markUpdateSeen(item) }.disabled(reader.loading || reader.writing)
            }.font(.callout).padding(12).background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        }
        if !item.note.isEmpty {
            Label(item.note, systemImage: "exclamationmark.triangle").font(.callout)
                .padding(12).background(Color.orange.opacity(0.11), in: RoundedRectangle(cornerRadius: 8))
        }
        Divider()
        VStack(alignment: .leading, spacing: 10) {
            Text("Source excerpt").font(.callout.weight(.semibold)).foregroundStyle(Theme.textMed)
            if !item.article.summary.isEmpty && item.article.summary != item.article.title {
                Text(verbatim: item.article.summary)
                    .font(settings.readingFont)
                    .lineSpacing(6).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("This source provided a headline only. Open the original to read the report.")
                    .foregroundStyle(Theme.textMed)
            }
            if let url = item.link {
                Link(destination: url) { Label(item.article.host, systemImage: "arrow.up.right.square") }
                    .font(.callout).help(url.absoluteString)
            } else {
                Label("The original link is unavailable because the saved address is invalid.",
                      systemImage: "link.badge.plus").foregroundStyle(Theme.textMed)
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
                    .foregroundStyle(Theme.textMed).textSelection(.enabled)
            }
            DisclosureGroup("X draft", isExpanded: $showDraft) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(verbatim: item.article.tweet.isEmpty ? "Draft unavailable" : item.article.tweet).textSelection(.enabled)
                    HStack {
                        Text("\(item.article.tweetChars) / 280 weighted characters").font(.caption).foregroundStyle(Theme.textMed)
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

    @ViewBuilder private var byline: some View {
        Text(verbatim: item.article.source).font(.headline).textSelection(.enabled)
        if let date = item.article.published {
            Text(date.formatted(date: .long, time: .shortened))
                .accessibilityLabel("Published \(date.formatted())")
                .font(.callout).foregroundStyle(Theme.textMed)
        } else {
            Text("Publication time unavailable").font(.callout).foregroundStyle(Theme.textMed)
        }
    }

    /// Keeps the publisher and a way to the original visible on every tab.
    private var attribution: some View {
        HStack(spacing: 8) {
            Image(systemName: "newspaper").foregroundStyle(Theme.textMed).accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { publisherDetails }.fixedSize()
                VStack(alignment: .leading, spacing: 2) { publisherDetails }
            }
            Spacer(minLength: 8)
            Button { reader.engine.openStory(item.article) } label: {
                Label("Open Original", systemImage: "arrow.up.right")
            }
            .controlSize(.regular).fixedSize().disabled(item.link == nil)
            .help("Open the publisher’s page in your browser")
        }
        .padding(.horizontal, 24).padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Source: \(item.article.source)")
    }

    @ViewBuilder private var publisherDetails: some View {
        Text(verbatim: item.article.source).font(.callout.weight(.medium)).lineLimit(2).help(item.article.source)
        if !item.article.host.isEmpty {
            Text(verbatim: item.article.host).font(.callout).foregroundStyle(Theme.textMed)
                .lineLimit(1).truncationMode(.middle).help(item.article.host)
        }
    }

    private var actionBar: some View {
        HStack(spacing: 14) {
            Button { reader.engine.openStory(item.article) } label: {
                Label("Open Original", systemImage: "arrow.up.right")
            }
            .buttonStyle(.borderedProminent).controlSize(.large).fixedSize()
            .disabled(item.link == nil).help("Open the publisher’s page in your browser (O or ⌘O)")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { actionButtons }.fixedSize()
                HStack(spacing: 4) { actionButtons }.labelStyle(.iconOnly)
            }.buttonStyle(.plain)
        }
    }

    @ViewBuilder private var actionButtons: some View {
        Button { reader.bookmark(item) } label: {
            Label(item.saved ? "Saved" : "Save", systemImage: item.saved ? "bookmark.fill" : "bookmark")
                .frame(minWidth: 30, minHeight: 30).contentShape(Rectangle())
        }.disabled(reader.writing).help(item.saved ? "Remove from Saved (S or ⌘S)" : "Save for later (S or ⌘S)")
        Button { reader.change(item, .follow(!item.following)) } label: {
            Label(item.following ? "Following" : "Follow", systemImage: item.following ? "star.fill" : "star")
                .frame(minWidth: 30, minHeight: 30).contentShape(Rectangle())
        }.disabled(reader.writing).help(item.following ? "Stop following (⇧⌘L)" : "Follow new revisions (⇧⌘L)")
        Button { reader.change(item, .read(item.unread)) } label: {
            Label(item.unread ? "Mark Read" : "Mark Unread", systemImage: item.unread ? "envelope.open" : "envelope.badge")
                .frame(minWidth: 30, minHeight: 30).contentShape(Rectangle())
        }.disabled(reader.writing).help(item.unread ? "Mark read (M or ⇧⌘U)" : "Mark unread (M or ⇧⌘U)")
    }

    private var evidence: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { tab = .compare } label: {
                HStack {
                    Image(systemName: "square.stack").foregroundStyle(Color.accentColor).frame(width: 20).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.reportCount == 1 ? "Source details" : "Compare \(item.reportCount) reports").font(.headline)
                        Text(reports.prefix(4).map(\.source).joined(separator: " · "))
                            .font(.callout).foregroundStyle(Theme.textMed).lineLimit(2)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.textMed).accessibilityHidden(true)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Divider()
            Button { tab = .history } label: {
                HStack {
                    Image(systemName: "clock.arrow.circlepath").foregroundStyle(Color.accentColor).frame(width: 20).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Story timeline").font(.headline)
                        if let time = item.revision > 1 ? item.changedAt : item.firstSeen {
                            Text((item.revision > 1 ? "Updated " : "First observed ") + time.formatted(date: .abbreviated, time: .shortened))
                                .font(.callout).foregroundStyle(Theme.textMed)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.textMed).accessibilityHidden(true)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
        }.padding(16).anbCard()
    }

    @ViewBuilder private func comparison(sideBySide: Bool) -> some View {
        Text(item.reportCount == 1 ? "Source details" : "Compare reports")
            .font(.title.bold()).accessibilityAddTraits(.isHeader)
        Text("Reports may share a source. Check each original for independent confirmation.")
            .foregroundStyle(Theme.textMed)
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
                .help(reports.indices.contains(selection.wrappedValue) ? reports[selection.wrappedValue].source : label)
            if reports.indices.contains(selection.wrappedValue) {
                ReportDetail(report: reports[selection.wrappedValue], showPublisher: false)
            }
        }.frame(minWidth: 0, maxWidth: .infinity, alignment: .topLeading).padding(16).anbCard()
    }

    @ViewBuilder private var history: some View {
        if item.followUpdate {
            revisions
            DisclosureGroup("Story dates") { dates }
        } else {
            Text("Timeline").font(.title.bold()).accessibilityAddTraits(.isHeader)
            dates
            revisions
        }
    }

    private var revisions: some View {
        StoryHistoryView(store: reader.engine.stories, storyID: item.id, revision: item.revision,
                         seenThrough: item.followUpdate ? item.followSeen : nil)
    }

    private var dates: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let date = item.article.published { dateRow("Published", date) }
            if let date = item.firstSeen { dateRow("First observed", date) }
            if let date = item.changedAt { dateRow("Revision \(item.revision)", date) }
            if let date = item.readAt, let revision = item.readRevision { dateRow("Read revision \(revision)", date) }
            if let date = item.followedAt { dateRow("Followed", date) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(16).anbCard()
    }

    private func dateRow(_ text: String, _ date: Date) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(text).fixedSize()
                Spacer(minLength: 12)
                Text(date.formatted(date: .abbreviated, time: .standard)).monospacedDigit().fixedSize()
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(text).fontWeight(.medium)
                Text(date.formatted(date: .abbreviated, time: .standard)).foregroundStyle(Theme.textMed)
            }
        }
    }
}

private struct ReportDetail: View {
    @ObservedObject private var settings = SettingsStore.shared
    let report: ReaderReport
    var showPublisher = true
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if showPublisher { Text(verbatim: report.source).font(.headline) }
            if let location = report.location, !location.isEmpty {
                Label(location, systemImage: "mappin.and.ellipse").font(.callout).foregroundStyle(Theme.textMed)
            }
            Text(verbatim: report.title).font(.title3.weight(.semibold)).fontDesign(settings.readingDesign)
            if let date = report.published {
                Text("Published \(date.formatted(date: .abbreviated, time: .shortened))")
                    .font(.callout).foregroundStyle(Theme.textMed)
            } else { Text("Publication time unavailable").font(.caption).foregroundStyle(Theme.textMed) }
            if !report.excerpt.isEmpty && report.excerpt != report.title {
                Text(verbatim: report.excerpt).font(.system(size: CGFloat(max(13, settings.readerSize - 2)), design: settings.readingDesign)).lineSpacing(4)
            }
            if let url = ArticleURL.validated(report.url) {
                Link(destination: url) { Label("Open Original", systemImage: "arrow.up.right") }
                    .help(url.absoluteString)
            } else { Text("Invalid historical link").foregroundStyle(Theme.textMed) }
            ForEach(report.observations) { value in
                Divider()
                VStack(alignment: .leading, spacing: 7) {
                    Text((value.id.hasPrefix("feed.") ? "Custom feed" : value.id == "worldmonitor" ? "World Monitor" : value.id.capitalized)
                         + (value.id == report.provider ? " · Selected" : "")).font(.callout.bold())
                    if value.source != report.source, !value.source.isEmpty { Text(verbatim: value.source) }
                    if let date = value.seen { Text("Observed \(date.formatted())").font(.caption).foregroundStyle(Theme.textMed) }
                    if let date = value.published, date != report.published { Text("Published \(date.formatted())").font(.caption) }
                    if value.title != report.title { Text(verbatim: value.title).fontWeight(.medium) }
                    if value.excerpt != report.excerpt { Text(verbatim: value.excerpt) }
                }
            }
        }.textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }
}
