import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var engine: NewsEngine
    @ObservedObject private var settings = SettingsStore.shared
    @State private var showCoverage = false
    @State private var showLibrary = false
    @State private var showAlerts = false
    @State private var alertCount: Int?
    @State private var directEditorID: String?
    @State private var directRepairID: String?
    @State private var copiedTweetID: String?
    @FocusState private var searchFocused: Bool
    private struct StorySheetID: Identifiable { let id: String }

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 205, ideal: 230, max: 270)
        } content: {
            articleList
                .navigationSplitViewColumnWidth(min: 360, ideal: 460, max: 580)
        } detail: {
            inspector
        }
        .background(Theme.bgDeep)
        .toolbar { toolbar }
        .sheet(isPresented: Binding(get: { !settings.setupCompleted }, set: { _ in })) {
            SetupView().environmentObject(engine).interactiveDismissDisabled()
        }
        .sheet(isPresented: $showCoverage) { CoverageView().environmentObject(engine) }
        .sheet(isPresented: $showAlerts) { AlertsView(store: engine.stories) }
        .task(id: settings.setupCompleted) {
            guard settings.setupCompleted else { return }
            while !Task.isCancelled {
                do {
                    let store = engine.stories
                    let count = try await Task.detached { try store.alerts(["limit": "1"])["unread_count"] as? Int ?? 0 }.value
                    try Task.checkCancellation()
                    alertCount = count
                } catch is CancellationError { break } catch { alertCount = nil }
                do { try await Task.sleep(nanoseconds: 10_000_000_000) } catch { break }
            }
        }
        .sheet(isPresented: $showLibrary) { LibraryView(store: engine.stories, refreshSnapshot: engine.refreshRepairedSnapshot) }
        .sheet(item: Binding(get: { directEditorID.map { StorySheetID(id: $0) } }, set: { directEditorID = $0?.id })) { item in
            EditorialView(store: engine.stories, storyID: item.id) { }
        }
        .sheet(item: Binding(get: { directRepairID.map { StorySheetID(id: $0) } }, set: { directRepairID = $0?.id })) { item in
            GroupRepairView(store: engine.stories, storyID: item.id, refreshSnapshot: engine.refreshRepairedSnapshot)
        }
    }

    private var sidebar: some View {
        List(selection: $engine.selectedDesk) {
            Section("Desks") {
                Button {
                    engine.selectedDesk = nil
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "square.grid.2x2")
                            .foregroundStyle(engine.selectedDesk == nil ? .white : Theme.accent)
                            .frame(width: 18)
                        Text("All Stories")
                            .fontWeight(engine.selectedDesk == nil ? .semibold : .regular)
                            .foregroundStyle(engine.selectedDesk == nil ? .white : Theme.textHi)
                        Spacer()
                        if !engine.articles.isEmpty {
                            Text("\(engine.articles.count)")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(engine.selectedDesk == nil ? Color.white.opacity(0.22) : Theme.bgSubtle)
                                .foregroundStyle(engine.selectedDesk == nil ? .white : Theme.textMed)
                                .clipShape(Capsule())
                        }
                    }
                    .padding(.vertical, 5)
                    .padding(.horizontal, 8)
                    .background(engine.selectedDesk == nil ? Theme.accent : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)

                ForEach(Desk.allCases) { desk in
                    if engine.settings.enabledDesks.contains(desk) {
                        let count = engine.deskCounts[desk, default: 0]
                        NavigationLink(value: desk) {
                            HStack(spacing: 8) {
                                Image(systemName: desk.systemImage)
                                    .foregroundStyle(Theme.accent)
                                    .frame(width: 18)
                                Text(desk.title)
                                Spacer()
                                if count > 0 {
                                    Text("\(count)")
                                        .font(.caption2.weight(.semibold).monospacedDigit())
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Theme.bgSubtle)
                                        .foregroundStyle(Theme.textMed)
                                        .clipShape(Capsule())
                                }
                            }
                        }
                    }
                }
            }

            Section("Status") {
                HStack(spacing: 8) {
                    Circle()
                        .fill(engine.bridgeReady ? Theme.success : Theme.danger)
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Local Bridge")
                            .font(.subheadline.weight(.medium))
                        Text(engine.bridgeReady ? engine.bridge.endpoint : "Offline — check Settings")
                            .font(.caption)
                            .foregroundStyle(Theme.textMed)
                            .lineLimit(1)
                    }
                }
                .padding(.vertical, 2)
                AgentBadge(status: engine.hermes)
                AgentBadge(status: engine.openclaw)
            }
        }
        .listStyle(.sidebar)
    }

    private var articleList: some View {
        VStack(spacing: 0) {
            // Clean Apple-style search bar
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Theme.textLow)
                        .font(.subheadline)
                    TextField("Filter titles, sources, tags…", text: $engine.search)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                    if !engine.search.isEmpty {
                        Button {
                            engine.search = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(Theme.textLow)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear filter")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Theme.bgSubtle.opacity(0.65))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                // Hidden shortcut button for Cmd+F
                Button("") { searchFocused = true }
                    .keyboardShortcut("f", modifiers: [.command])
                    .frame(width: 0, height: 0)
                    .opacity(0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            // Non-blocking inline refresh progress banner (keeps articles readable!)
            if engine.isFetching && !engine.filtered.isEmpty {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Refreshing desks and revisions…")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.textMed)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Theme.accent.opacity(0.08))
            }

            if !engine.snapshotError.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.warning)
                    Text(engine.snapshotError)
                        .font(.caption)
                        .textSelection(.enabled)
                    Spacer()
                    Button("Retry Save") { engine.retrySnapshotSave() }
                        .controlSize(.small)
                        .disabled(engine.isFetching)
                }
                .padding(10)
                .background(Theme.warning.opacity(0.10))
            }

            Divider()

            if engine.isFetching && engine.filtered.isEmpty {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Scanning desks for fresh stories…")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textMed)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if engine.filtered.isEmpty {
                let hasQuery = !engine.search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                VStack(spacing: 12) {
                    Image(systemName: hasQuery ? "magnifyingglass" : "newspaper")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(Theme.accent)
                    Text(hasQuery ? "No Matches for \"\(engine.search)\"" : "No Stories in Lookback Window")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Theme.textHi)
                    Text(hasQuery
                         ? "Try clearing the filter, switching to All Stories, or searching the full Research Library."
                         : "Fetch Fresh scans RSS, Hacker News, Polymarket, markets, and weather. Open Operations to inspect source coverage.")
                        .font(.callout)
                        .foregroundStyle(Theme.textMed)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 360)
                    HStack(spacing: 10) {
                        if hasQuery {
                            Button("Clear Filter") { engine.search = "" }
                            Button("Research Library") { showLibrary = true }
                                .buttonStyle(.borderedProminent)
                        } else {
                            Button("Fetch Fresh") { Task { await engine.fetchFresh() } }
                                .buttonStyle(.borderedProminent)
                                .keyboardShortcut("r", modifiers: [.command])
                        }
                    }
                    .padding(.top, 4)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(engine.filtered, selection: $engine.selected) { article in
                    ArticleRow(article: article)
                        .tag(article)
                        .contextMenu {
                            Button("Edit & Drafts…") { directEditorID = article.id }
                            Button("Toggle Bookmark") { engine.toggleBookmark(article) }
                            Button("Repair Grouping…") { directRepairID = article.id }
                            Divider()
                            Button("Copy Tweet") { engine.copyTweet(article) }
                                .disabled(article.tweet.isEmpty || article.tweetChars > 280)
                            Button("Open in Browser") { engine.openStory(article) }
                            Divider()
                            Button("Send to Hermes") { Task { await engine.sendToHermes([article]) } }
                                .disabled(engine.agentTestRunning || !engine.hermes.canSend)
                            Button("Send to OpenClaw") { Task { await engine.sendToOpenClaw([article]) } }
                                .disabled(engine.agentTestRunning || !engine.openclaw.canSend)
                        }
                }
                .listStyle(.inset)
            }

            Divider()
            HStack(spacing: 8) {
                Text(engine.status)
                    .font(.caption)
                    .foregroundStyle(Theme.textMed)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
                Text("\(engine.filtered.count) shown")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.textLow)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Theme.bgDeep)
        }
    }

    private var inspector: some View {
        Group {
            if let article = engine.selected ?? engine.filtered.first {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        // Editorial Header
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text(article.desks.map(\.title).joined(separator: " · ").uppercased())
                                    .font(.caption2.weight(.bold))
                                    .tracking(0.6)
                                    .foregroundStyle(Theme.accent)
                                Spacer()
                                if let revision = article.wire["revision"] as? Int {
                                    Text("Rev \(revision) · \(article.wire["change"] as? String ?? "new")")
                                        .font(.caption2.monospacedDigit())
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Theme.bgSubtle)
                                        .foregroundStyle(Theme.textMed)
                                        .clipShape(Capsule())
                                }
                            }

                            Text(article.title)
                                .font(.title2.weight(.bold))
                                .foregroundStyle(Theme.textHi)
                                .textSelection(.enabled)

                            HStack(spacing: 6) {
                                Text(article.source)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(Theme.textMed)
                                Text("·")
                                    .foregroundStyle(Theme.textLow)
                                Text(DateStamp.age(article.published))
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(Theme.textLow)
                            }
                        }

                        if !article.summary.isEmpty {
                            Text(article.summary)
                                .font(.body)
                                .lineSpacing(4)
                                .foregroundStyle(Theme.textHi.opacity(0.9))
                                .textSelection(.enabled)
                        }

                        // Primary Action Strip
                        HStack(spacing: 8) {
                            Button {
                                directEditorID = article.id
                            } label: {
                                Label("Edit & Drafts", systemImage: "square.and.pencil")
                            }
                            .buttonStyle(.borderedProminent)

                            Button {
                                engine.toggleBookmark(article)
                            } label: {
                                Label("Bookmark", systemImage: "bookmark")
                            }

                            Button {
                                engine.openStory(article)
                            } label: {
                                Label("Open", systemImage: "safari")
                            }

                            Button {
                                directRepairID = article.id
                            } label: {
                                Label("Repair", systemImage: "arrow.triangle.branch")
                            }

                            Spacer()

                            Menu {
                                Button("Send to Hermes") { Task { await engine.sendToHermes([article]) } }
                                    .disabled(engine.agentTestRunning || !engine.hermes.canSend)
                                Button("Send to OpenClaw") { Task { await engine.sendToOpenClaw([article]) } }
                                    .disabled(engine.agentTestRunning || !engine.openclaw.canSend)
                            } label: {
                                Label("Send", systemImage: "paperplane")
                            }
                            .disabled(engine.agentTestRunning || (!engine.hermes.canSend && !engine.openclaw.canSend))
                        }

                        if article.wire["disagreement"] as? Bool == true {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(Theme.warning)
                                    .padding(.top, 2)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Reports Differ — Review Before Use")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Theme.warning)
                                    Text("Provider headlines or related reports disagree. This is a review flag, not a verdict about which report is correct.")
                                        .font(.caption)
                                        .foregroundStyle(Theme.textMed)
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.warning.opacity(0.10))
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }

                        // X Draft Card
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("X Draft", systemImage: "text.bubble")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.textHi)
                                Spacer()
                                Text("\(article.tweetChars) / 280")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(
                                        (article.tweetChars > 280 ? Theme.danger : article.tweetChars > 260 ? Theme.warning : Theme.bgSubtle)
                                            .opacity(article.tweetChars > 260 ? 0.16 : 1)
                                    )
                                    .foregroundStyle(article.tweetChars > 280 ? Theme.danger : article.tweetChars > 260 ? Theme.warning : Theme.textMed)
                                    .clipShape(Capsule())
                                Button(copiedTweetID == article.id ? "Copied" : "Copy") {
                                    engine.copyTweet(article)
                                    copiedTweetID = article.id
                                    Task {
                                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                                        if copiedTweetID == article.id { copiedTweetID = nil }
                                    }
                                }
                                .controlSize(.small)
                                .disabled(article.tweet.isEmpty || article.tweetChars > 280)
                            }
                            Text(article.tweet.isEmpty ? "Draft unavailable. Refresh to retry validation." : article.tweet)
                                .font(.body)
                                .lineSpacing(3)
                                .foregroundStyle(article.tweet.isEmpty ? Theme.textLow : Theme.textHi)
                                .textSelection(.enabled)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .anbCard()

                        if !article.hashtags.isEmpty {
                            FlowTags(tags: article.hashtags)
                        }

                        let sources = article.wire["sources"] as? [[String: Any]] ?? []
                        if !sources.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text("Sources (\(sources.count))")
                                        .font(.subheadline.weight(.semibold))
                                    Spacer()
                                }
                                Text("Grouped by shared URL or equivalent wording. Multiple links do not establish independent confirmation.")
                                    .font(.caption)
                                    .foregroundStyle(Theme.textLow)
                                ForEach(sources.indices, id: \.self) { i in
                                    let source = sources[i]
                                    if let raw = source["url"] as? String, let url = ArticleURL.validated(raw) {
                                        if i > 0 { Divider() }
                                        VStack(alignment: .leading, spacing: 4) {
                                            Link(source["source"] as? String ?? raw, destination: url)
                                                .font(.callout.weight(.medium))
                                            Text(source["title"] as? String ?? "")
                                                .font(.caption)
                                                .foregroundStyle(Theme.textMed)
                                            let observations = source["observations"] as? [String: [String: Any]] ?? [:]
                                            if !observations.isEmpty {
                                                DisclosureGroup("Provider observations") {
                                                    ForEach(observations.keys.sorted(), id: \.self) { provider in
                                                        let observation = observations[provider] ?? [:]
                                                        VStack(alignment: .leading, spacing: 4) {
                                                            HStack(spacing: 6) {
                                                                Text(provider == "worldmonitor" ? "World Monitor" : provider.capitalized)
                                                                    .font(.caption.bold())
                                                                if provider == source["selected_provider"] as? String {
                                                                    Text("Selected")
                                                                        .font(.caption2.weight(.semibold))
                                                                        .foregroundStyle(Theme.accent)
                                                                }
                                                            }
                                                            Text(observation["title"] as? String ?? "").font(.caption)
                                                            Text(observation["summary"] as? String ?? "")
                                                                .font(.caption)
                                                                .foregroundStyle(Theme.textMed)
                                                        }
                                                        .padding(.vertical, 4)
                                                        .textSelection(.enabled)
                                                    }
                                                }
                                                .font(.caption)
                                            }
                                            if let metadata = source["metadata"] as? [String: Any],
                                               let location = metadata["locationName"] as? String, !location.isEmpty {
                                                Label("Location: \(location)", systemImage: "mappin.and.ellipse")
                                                    .font(.caption)
                                                    .foregroundStyle(Theme.textLow)
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .anbCard()
                        }

                        StoryHistoryView(store: engine.stories, storyID: article.id, revision: article.wire["revision"] as? Int ?? 0)

                        if !engine.lastAgentReply.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Last Agent Reply")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Theme.textMed)
                                Text(engine.lastAgentReply)
                                    .font(.system(.callout, design: .monospaced))
                                    .textSelection(.enabled)
                                    .padding(12)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .anbCard()
                            }
                        }
                    }
                    .frame(maxWidth: 680, alignment: .leading)
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(Theme.textLow)
                    Text("Select a Story")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Theme.textMed)
                    Text("Choose a headline from the list to inspect sources, revisions, and drafts.")
                        .font(.callout)
                        .foregroundStyle(Theme.textLow)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.bgRaised)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Text(engine.selectedDesk?.title ?? "All Stories")
                .font(.headline)
                .foregroundStyle(Theme.textHi)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { showAlerts = true } label: {
                HStack(spacing: 3) {
                    Image(systemName: (alertCount ?? 0) > 0 ? "bell.badge.fill" : "bell")
                    if let alertCount, alertCount > 0 {
                        Text(String(alertCount)).font(.caption.monospacedDigit())
                    }
                }
            }
            .accessibilityLabel(Text(alertCount.map { "Alerts, \($0) unread" } ?? "Alerts unavailable"))
            .help("Saved-search alerts")

            Button { showLibrary = true } label: {
                Label("Library", systemImage: "books.vertical")
            }
            .help("Research Library & Drafts")

            Button { showCoverage = true } label: {
                Label("Operations", systemImage: "gauge.with.dots.needle.33percent")
            }
            .help("Operations & Source Coverage")

            Button {
                Task { await engine.fetchFresh() }
            } label: {
                Label("Fetch Fresh", systemImage: "arrow.clockwise")
            }
            .disabled(engine.isFetching)
            .help("Fetch fresh stories (⌘R)")

            Button {
                Task { await engine.sendToHermes(Array(engine.filtered.prefix(8))) }
            } label: {
                Label("Send Desk", systemImage: "paperplane")
            }
            .disabled(engine.agentTestRunning || !engine.hermes.canSend || engine.filtered.isEmpty)
            .help("Send top 8 desk stories to Hermes")

            Button(action: engine.revealExports) {
                Label("Exports", systemImage: "folder")
            }
            .help("Reveal JSON exports in Finder")
        }
    }
}

struct AgentBadge: View {
    let status: AgentStatus
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(status.ready ? Theme.success : Theme.warning)
                .frame(width: 8, height: 8)
                .padding(.top, 5)
            VStack(alignment: .leading, spacing: 1) {
                Text(status.label)
                    .font(.subheadline.weight(.medium))
                Text(status.detail)
                    .font(.caption)
                    .foregroundStyle(Theme.textMed)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
        }
        .padding(.vertical, 2)
    }
}

struct ArticleRow: View {
    let article: Article
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(article.desk.title.uppercased())
                    .font(.caption2.weight(.bold))
                    .tracking(0.4)
                    .foregroundStyle(Theme.accent)
                Text("·")
                    .foregroundStyle(Theme.textLow)
                Text(article.source)
                    .font(.caption)
                    .foregroundStyle(Theme.textMed)
                    .lineLimit(1)
                if article.wire["disagreement"] as? Bool == true {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(Theme.warning)
                }
                Spacer()
                Text(DateStamp.age(article.published))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.textLow)
            }
            Text(article.title)
                .font(.headline)
                .foregroundStyle(Theme.textHi)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            if !article.summary.isEmpty {
                Text(article.summary)
                    .font(.caption)
                    .foregroundStyle(Theme.textMed)
                    .lineLimit(2)
            }
            if !article.hashtags.isEmpty {
                Text(article.hashtags.prefix(4).joined(separator: " "))
                    .font(.caption2)
                    .foregroundStyle(Theme.aqua)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 6)
    }
}

struct FlowTags: View {
    let tags: [String]
    var body: some View {
        WrappingFlowLayout(spacing: 6) {
            ForEach(tags, id: \.self) { tag in
                Text(tag)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Theme.accent.opacity(0.12))
                    .clipShape(Capsule())
            }
        }
    }
}

private struct WrappingFlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, usedWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0; y += rowHeight + spacing; rowHeight = 0
            }
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
            usedWidth = max(usedWidth, min(x, maxWidth))
        }
        return CGSize(width: usedWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX; y += rowHeight + spacing; rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
    }
}
