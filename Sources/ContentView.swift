import SwiftUI
import AppKit

struct ContentView: View {
    @ObservedObject var engine: NewsEngine
    @ObservedObject private var settings = SettingsStore.shared
    @ObservedObject var reader: ReaderModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.undoManager) private var undoManager
    @State private var showReadingOptions = false
    @State private var columns: NavigationSplitViewVisibility = .all
    @SceneStorage("readerSection") private var sectionKey = ReaderSection.today.storageKey
    @SceneStorage("showInspector") private var showInspector = false
    @State private var readerRegion = RegionBox()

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
                } else if reader.reviewingUpdates && reader.items.isEmpty && !reader.loading &&
                            reader.problem.isEmpty && reader.counts.updates == 0 {
                    ContentUnavailableView("No pending updates", systemImage: "checkmark.circle",
                        description: Text("New revisions to stories you follow will appear here after a refresh."))
                } else {
                    ContentUnavailableView("Select a story", systemImage: "text.book.closed",
                        description: Text("Choose a headline to read its excerpt, compare reports and see revisions."))
                }
            }
            .frame(minWidth: 370, maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.paper)
            .background(GeometryReader { proxy in
                Color.clear
                    .onAppear { readerRegion.rect = proxy.frame(in: .global) }
                    .onChange(of: proxy.frame(in: .global)) { _, rect in readerRegion.rect = rect }
            })
            .inspector(isPresented: $showInspector) {
                StoryInspector(reader: reader, item: reader.selected)
            }
        }
        .navigationTitle(reader.section.title)
        .navigationSubtitle(windowSubtitle)
        .searchable(text: Binding(get: { reader.filters.text }, set: { reader.search($0) }),
                    isPresented: $reader.searchPresented, placement: .toolbar,
                    prompt: Text("Search stories"))
        .focusedSceneObject(reader)
        .toolbar { toolbar }
        .background(ReaderKeyMonitor(reader: reader) { [readerRegion] in readerRegion.rect })
        .onAppear {
            if let saved = ReaderSection(storageKey: sectionKey), saved != reader.section,
               saved.desk.map(settings.enabledDesks.contains) ?? true, saved != .search {
                reader.navigate(saved)
            } else {
                reader.reload()
            }
        }
        .onChange(of: reader.section) { sectionKey = reader.section.storageKey }
        .onChange(of: undoManager, initial: true) { reader.undoManager = undoManager }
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
        .sheet(item: $reader.panel, onDismiss: { reader.reload(); engine.refreshHeadlines() }) { panel in
            panelView(panel).environmentObject(engine)
                .preferredColorScheme(settings.appearance.colorScheme)
        }
    }

    @ViewBuilder private func panelView(_ panel: ReaderPanel) -> some View {
        switch panel {
        case .library:
            LibraryView(store: engine.stories, refreshSnapshot: engine.refreshRepairedSnapshot)
        case .savedHistory:
            LibraryView(store: engine.stories, refreshSnapshot: engine.refreshRepairedSnapshot, savedHistory: true)
        case .alerts:
            AlertsView(store: engine.stories, followedUpdates: reader.counts.updates) {
                reader.panel = nil
                reader.showUpdates()
            }
        case .operations: CoverageView()
        case .sources: SourceManagerView(engine: engine)
        case .backup: BackupView()
        case .digest(let digest): DigestView(digest: digest)
        case .editor(let id):
            EditorialView(store: engine.stories, storyID: id) { reader.reload() }
        case .repair(let id):
            GroupRepairView(store: engine.stories, storyID: id, refreshSnapshot: engine.refreshRepairedSnapshot)
        case .handoff(let review):
            HandoffView(reader: reader, review: review)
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

    private var windowSubtitle: String {
        if engine.isFetching { return "Refreshing…" }
        if let item = reader.selected { return item.article.source }
        return ReaderText.quantity(reader.items.count, "story", "stories")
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
                    navigationRow(.desk(desk), count: max(0, engine.deskCounts[desk, default: 0] - reader.hiddenCount(desk)))
                }
            }
            Section("Tools") {
                Button { reader.showDigest() } label: {
                    Label("Reading Digest", systemImage: "doc.text")
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 2)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(reader.items.isEmpty || reader.loading)
                    .help("Prepare a local digest of the current list (⇧⌘D)")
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
                    Button { openWindow(id: "guide") } label: {
                        Label("Guide", systemImage: "questionmark.circle")
                    }.buttonStyle(.borderless).help("Open the WireShadows guide")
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
        ToolbarItem(placement: .navigation) {
            Button { Task { await engine.fetchFresh() } } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }.disabled(engine.working).help("Refresh all enabled desks (⌘R)")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if let item = reader.selected {
                Button { showReadingOptions.toggle() } label: {
                    Label("Reading Options", systemImage: "textformat.size")
                }
                .help("Reading options")
                .popover(isPresented: $showReadingOptions) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Reading Options").font(.headline)
                        ReadingControls(settings: settings)
                        Divider()
                        Toggle("Compact List", isOn: $settings.compactList)
                    }.padding(18).frame(width: 286)
                }
                if let link = item.link {
                    ShareLink(item: link, subject: Text(verbatim: item.article.title),
                              message: Text(verbatim: item.article.source)).help("Share publisher link")
                }
                Menu {
                    ReaderActions(reader: reader, item: item)
                } label: { Label("Story Actions", systemImage: "ellipsis.circle") }
                .help("Story and research actions")
            }
            Button { showInspector.toggle() } label: {
                Label("Inspector", systemImage: "info.circle")
            }.help(showInspector ? "Hide the story inspector (⌃⌘I)" : "Show source details and health (⌃⌘I)")
        }
    }
}

struct ReaderActions: View {
    @ObservedObject var reader: ReaderModel
    let item: ReaderItem

    var body: some View {
        Button("Open Original") { reader.engine.openStory(item.article) }.disabled(item.link == nil)
        Button("Find Stories from This Publisher") { reader.findPublisher(item.article.source) }
            .disabled(item.article.source.isEmpty)
        Button("Copy Link") { reader.copyLink(item) }.disabled(item.link == nil)
        if let link = item.link {
            ShareLink(item: link, subject: Text(verbatim: item.article.title),
                      message: Text(verbatim: item.article.source)) { Text("Share…") }
        }
        Divider()
        Button(item.saved ? "Remove from Saved" : "Save Story") { reader.bookmark(item) }.disabled(reader.writing)
        Button(item.unread ? "Mark Read" : "Mark Unread") { reader.change(item, .read(item.unread)) }.disabled(reader.writing)
        Button(item.following ? "Unfollow Story" : "Follow Story") { reader.change(item, .follow(!item.following)) }
            .disabled(reader.writing)
        if item.followUpdate {
            Button("Mark Update Seen") { reader.markUpdateSeen(item) }.disabled(reader.loading || reader.writing)
        }
        Button("Mark Older Than This as Read") { reader.markOlderRead(item) }
            .disabled(!reader.canMarkAll || reader.writing)
        Button("Mark All as Read") { reader.markAllRead() }.disabled(!reader.canMarkAll || reader.writing)
        Divider()
        Button("Edit Story and Drafts…") { reader.panel = .editor(item.id) }
        Button("Repair Grouping…") { reader.panel = .repair(item.id) }.disabled(reader.engine.working)
        Button("Copy X Draft") { reader.engine.copyTweet(item.article) }
            .disabled(!item.safeLinks || item.article.tweet.isEmpty || item.article.tweetChars > 280)
        HandoffCommands(reader: reader, engine: reader.engine, item: item)
    }
}

/// Holds the reader column's frame without re-rendering the window on resize.
final class RegionBox {
    var rect: CGRect = .zero
}
