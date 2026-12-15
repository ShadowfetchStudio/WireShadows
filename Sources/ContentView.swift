import SwiftUI
import AppKit

struct ContentView: View {
    @ObservedObject var engine: NewsEngine
    @ObservedObject private var settings = SettingsStore.shared
    @StateObject private var reader: ReaderModel
    @State private var columns: NavigationSplitViewVisibility = .all

    init(engine: NewsEngine) {
        self.engine = engine
        _reader = StateObject(wrappedValue: ReaderModel(engine: engine))
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            sidebar
                .navigationSplitViewColumnWidth(min: 170, ideal: 216, max: 265)
        } content: {
            ReaderListView(reader: reader, engine: engine)
                .navigationSplitViewColumnWidth(min: 305, ideal: 378, max: 520)
        } detail: {
            Group {
                if let item = reader.selected {
                    StoryReaderView(reader: reader, item: item)
                        .id(item.id)
                } else {
                    ContentUnavailableView("Select a story", systemImage: "text.book.closed",
                        description: Text("Choose a headline to read its excerpt, compare reports and see revisions."))
                }
            }
            .frame(minWidth: 370, maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .textBackgroundColor))
        }
        .navigationTitle("WireShadows")
        .focusedSceneObject(reader)
        .toolbar { toolbar }
        .onAppear { reader.reload() }
        .onChange(of: engine.libraryRevision) { reader.reload() }
        .onChange(of: engine.isRestoring) { if !engine.isRestoring { reader.reload() } }
        .onChange(of: settings.enabledDesks) {
            if let desk = reader.section.desk, !settings.enabledDesks.contains(desk) { reader.navigate(.today) }
            reader.reload()
        }
        .onChange(of: settings.readerSort) {
            settings.save()
            reader.resetPaging()
            reader.reload()
        }
        .sheet(item: $reader.panel, onDismiss: { reader.reload() }) { panel in
            panelView(panel).environmentObject(engine)
                .preferredColorScheme(settings.appearance.colorScheme)
        }
        .alert(item: $reader.handoff) { choice in
            Alert(title: Text("Send this story to \(choice.name)?"),
                  message: Text("The selected headline, link, attribution and excerpt will be shared with the configured agent for drafting. The service may charge for use.\n\n\(choice.story.article.title)"),
                  primaryButton: .default(Text("Send")) { reader.send(choice) },
                  secondaryButton: .cancel())
        }
    }

    @ViewBuilder private func panelView(_ panel: ReaderPanel) -> some View {
        switch panel {
        case .library:
            LibraryView(store: engine.stories, refreshSnapshot: engine.refreshRepairedSnapshot)
        case .alerts:
            AlertsView(store: engine.stories, followedUpdates: reader.counts.updates) {
                reader.panel = nil
                reader.showUpdates()
            }
        case .operations: CoverageView()
        case .sources: SourceManagerView(engine: engine)
        case .editor(let id):
            EditorialView(store: engine.stories, storyID: id) { reader.reload() }
        case .repair(let id):
            GroupRepairView(store: engine.stories, storyID: id, refreshSnapshot: engine.refreshRepairedSnapshot)
        case .reply:
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Agent reply").font(.title2.bold())
                    Spacer()
                    Button("Done") { reader.panel = nil }.keyboardShortcut(.cancelAction)
                }
                ScrollView {
                    Text(verbatim: engine.lastAgentReply).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }.padding(24).frame(width: 640, height: 460)
        }
    }

    private var sidebar: some View {
        List(selection: Binding<ReaderSection?>(get: { reader.section }, set: { value in
            if let value { reader.navigate(value) }
        })) {
            Section {
                navigationRow(.today)
                if settings.enabledDesks.contains(.breaking) { navigationRow(.desk(.breaking)) }
                navigationRow(.following, count: reader.counts.updates)
                navigationRow(.saved, count: reader.counts.saved)
                navigationRow(.search)
                sidebarButton("Alerts", "bell", .alerts)
                    .badge(reader.counts.alerts)
            }
            Section("Desks") {
                ForEach(Desk.allCases.filter { $0 != .breaking && settings.enabledDesks.contains($0) }) { desk in
                    navigationRow(.desk(desk), count: engine.deskCounts[desk, default: 0])
                }
            }
            Section("Tools") {
                sidebarButton("Research Library", "books.vertical", .library)
                sidebarButton("Sources", "dot.radiowaves.left.and.right", .sources)
                sidebarButton("Operations", "waveform.path.ecg", .operations)
                if !engine.lastAgentReply.isEmpty {
                    sidebarButton("Last Agent Reply", "text.bubble", .reply)
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Divider()
                HStack {
                    SettingsLink { Label("Settings", systemImage: "gearshape") }
                        .buttonStyle(.plain)
                    Spacer()
                    if reader.counts.followed > 0 {
                        Image(systemName: "star.fill").foregroundStyle(.secondary)
                        Text("\(reader.counts.followed)").monospacedDigit()
                            .help("\(reader.counts.followed) followed stories")
                    }
                }
                .font(.callout).padding(.horizontal, 17).padding(.vertical, 13)
            }.background(.bar)
        }
    }

    private func navigationRow(_ value: ReaderSection, count: Int = 0) -> some View {
        Label(value.title, systemImage: value.symbol)
            .lineLimit(1).minimumScaleFactor(0.8).padding(.vertical, 2)
            .badge(count).tag(value)
            .accessibilityHint(value == .following ? "Shows tracked reports and new revision count" : "Open \(value.title)")
    }

    private func sidebarButton(_ title: String, _ symbol: String, _ panel: ReaderPanel) -> some View {
        Button { reader.panel = panel } label: {
            Label(title, systemImage: symbol)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 2)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .automatic) {
            Button { Task { await engine.fetchFresh() } } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }.disabled(engine.isFetching || engine.isRestoring).help("Refresh all enabled desks (⌘R)")
            Button { reader.navigate(.search) } label: {
                Label("Search", systemImage: "magnifyingglass")
            }.help("Search retained stories (⌘F)")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if let item = reader.selected {
                Button { reader.change(item, .read(item.unread)) } label: {
                    Label(item.unread ? "Mark Read" : "Mark Unread", systemImage: item.unread ? "envelope.open" : "envelope.badge")
                }.disabled(reader.writing).help(item.unread ? "Mark read (⇧⌘U)" : "Mark unread (⇧⌘U)")
                Button { reader.bookmark(item) } label: {
                    Label(item.saved ? "Unsave" : "Save", systemImage: item.saved ? "bookmark.fill" : "bookmark")
                }.disabled(reader.writing).help(item.saved ? "Remove from Saved (⌘B)" : "Save story (⌘B)")
                if let link = item.link {
                    ShareLink(item: link, subject: Text(verbatim: item.article.title),
                              message: Text(verbatim: item.article.source)).help("Share publisher link")
                }
                Menu {
                    ReaderActions(reader: reader, item: item)
                } label: { Label("Story Actions", systemImage: "ellipsis.circle") }
                .help("Story and research actions")
            }
        }
    }
}

struct ReaderActions: View {
    @ObservedObject var reader: ReaderModel
    let item: ReaderItem

    var body: some View {
        Button("Open Original") { reader.engine.openStory(item.article) }.disabled(item.link == nil)
        Button("Copy Link") { reader.copyLink(item) }.disabled(item.link == nil)
        Divider()
        Button(item.saved ? "Remove from Saved" : "Save Story") { reader.bookmark(item) }.disabled(reader.writing)
        Button(item.unread ? "Mark Read" : "Mark Unread") { reader.change(item, .read(item.unread)) }.disabled(reader.writing)
        Button(item.following ? "Unfollow Story" : "Follow Story") { reader.change(item, .follow(!item.following)) }
            .disabled(reader.writing)
        if item.followUpdate {
            Button("Mark Update Seen") { reader.change(item, .seen(item.event)) }.disabled(reader.writing)
        }
        Divider()
        Button("Edit Story and Drafts…") { reader.panel = .editor(item.id) }
        Button("Repair Grouping…") { reader.panel = .repair(item.id) }.disabled(reader.engine.isFetching)
        Button("Copy X Draft") { reader.engine.copyTweet(item.article) }
            .disabled(!item.safeLinks || item.article.tweet.isEmpty || item.article.tweetChars > 280)
        if reader.engine.settings.agentsEnabled {
            Divider()
            Button("Send to Hermes…") { reader.handoff = ReaderHandoff(story: item, agent: .hermes) }
                .disabled(!reader.canSend(.hermes, item: item))
            Button("Send to OpenClaw…") { reader.handoff = ReaderHandoff(story: item, agent: .openclaw) }
                .disabled(!reader.canSend(.openclaw, item: item))
        }
    }
}
