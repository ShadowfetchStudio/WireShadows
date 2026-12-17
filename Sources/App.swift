import SwiftUI
import AppKit

#if !arch(arm64) || !os(macOS)
#error("WireShadows requires Apple Silicon and macOS 14 or later.")
#endif

@main
struct WireShadowsApp: App {
    @StateObject private var session = LaunchSession()
    @ObservedObject private var settings = SettingsStore.shared
    @Environment(\.openWindow) private var openWindow

    init() {
        NoticeRouter.shared.install()
        NSApplication.shared.appearance = SettingsStore.shared.appearance.nsAppearance
    }

    var body: some Scene {
        Window("WireShadows", id: "desk") {
            Group {
                if let reader = session.reader {
                    ContentView(engine: reader.engine, reader: reader).environmentObject(reader.engine)
                } else {
                    LaunchView(session: session)
                }
            }
            .preferredColorScheme(settings.appearance.colorScheme)
            .frame(minWidth: 920, minHeight: 620)
            .onAppear { NSApplication.shared.appearance = settings.appearance.nsAppearance }
            .onChange(of: session.reader != nil, initial: true) {
                guard let reader = session.reader else { return }
                let open = openWindow
                NoticeRouter.shared.connect { [weak reader] in
                    guard let reader, reader.engine.settings.notices.enabled else { return }
                    open(id: "desk")
                    NSApp.activate(ignoringOtherApps: true)
                    reader.openInbox()
                }
            }
            .onChange(of: settings.appearance) {
                NSApplication.shared.appearance = settings.appearance.nsAppearance
            }
        }
        .defaultSize(width: 1280, height: 830)
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open WireShadows") {
                    openWindow(id: "desk")
                    NSApp.activate(ignoringOtherApps: true)
                }.keyboardShortcut("n", modifiers: .command)
            }
            SidebarCommands()
            ToolbarCommands()
            InspectorCommands()
            ReaderCommands()
            TextSizeCommands()
            CommandGroup(replacing: .help) {
                Button("WireShadows Help") {
                    openWindow(id: "guide")
                    NSApp.activate(ignoringOtherApps: true)
                }.keyboardShortcut("/", modifiers: .command)
            }
        }

        Window("WireShadows Help", id: "guide") {
            GuideView().preferredColorScheme(settings.appearance.colorScheme)
        }
        .defaultSize(width: 810, height: 630)

        Settings {
            Group {
                if let engine = session.engine {
                    SettingsView().environmentObject(engine)
                        .frame(width: 704, height: 590)
                } else {
                    Text("Open a WireShadows library to change settings.").padding(36)
                }
            }.preferredColorScheme(settings.appearance.colorScheme)
        }

        MenuBarExtra(isInserted: $settings.showMenuExtra) {
            if let reader = session.reader { MenuStatus(engine: reader.engine, reader: reader) }
            Button("Open WireShadows") {
                openWindow(id: "desk")
                NSApp.activate(ignoringOtherApps: true)
            }
            Divider()
            Button("Quit WireShadows") { NSApp.terminate(nil) }
        } label: {
            if let icon = NSImage(systemSymbolName: "dot.radiowaves.left.and.right",
                                  accessibilityDescription: "WireShadows") {
                Image(nsImage: icon).accessibilityLabel("WireShadows")
            } else {
                Text("WireShadows")
            }
        }
    }
}

private struct MenuStatus: View {
    @ObservedObject var engine: NewsEngine
    @ObservedObject var reader: ReaderModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(ReaderText.quantity(engine.articles.count, "current story", "current stories"))
        if let time = engine.lastChecked {
            Text("Checked \(time.formatted(date: .abbreviated, time: .shortened))")
        }
        if !engine.menuHeadlines.isEmpty {
            Divider()
            Text("Today · \(engine.settings.readerSort.rawValue) · \(engine.coverageState.capitalized)")
            ForEach(engine.menuHeadlines) { item in
                Button {
                    reader.openHeadline(item.id)
                    openWindow(id: "desk")
                    NSApp.activate(ignoringOtherApps: true)
                } label: { Text(verbatim: item.label) }
                .disabled(reader.panel != nil)
            }
            Divider()
        }
        Button(engine.isFetching ? "Refreshing…" : "Refresh") { Task { await engine.fetchFresh() } }
            .disabled(engine.working)
        Divider()
    }
}

private struct ReaderCommands: Commands {
    @FocusedObject private var focusedReader: ReaderModel?
    private var reader: ReaderModel? { focusedReader?.panel == nil ? focusedReader : nil }

    var body: some Commands {
        CommandGroup(after: .saveItem) {
            Button("Back Up Research…") { reader?.panel = .backup }
                .disabled(reader == nil || reader?.writing == true || reader?.panel != nil)
        }
        CommandMenu("Reader") {
            Button("Refresh") { Task { await reader?.engine.fetchFresh() } }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(reader == nil || reader?.engine.working == true)
            Button("Search Stories") {
                reader?.navigate(.search)
                reader?.searchPresented = true
            }
                .keyboardShortcut("f", modifiers: .command).disabled(reader == nil)
            Divider()
            Button("Today") { reader?.navigate(.today) }
                .keyboardShortcut("1", modifiers: .command).disabled(reader == nil)
            Button("Following") {
                reader?.navigate(.following)
                reader?.filters.onlyUpdates = false
            }
                .keyboardShortcut("2", modifiers: .command).disabled(reader == nil)
            Button("Review Followed Updates") { reader?.showUpdates() }
                .keyboardShortcut("2", modifiers: [.command, .shift]).disabled(reader == nil)
            Button("Saved") { reader?.navigate(.saved) }
                .keyboardShortcut("3", modifiers: .command).disabled(reader == nil)
            Button("Search") { reader?.navigate(.search) }
                .keyboardShortcut("4", modifiers: .command).disabled(reader == nil)
            let desks = Desk.allCases.filter { $0 != .breaking && SettingsStore.shared.enabledDesks.contains($0) }
            ForEach(Array(desks.prefix(5).enumerated()), id: \.element) { index, desk in
                Button(desk.title) { reader?.navigate(.desk(desk)) }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 5))), modifiers: .command)
                    .disabled(reader == nil)
            }
            Divider()
            // J and K work in the reader window; they are not menu key equivalents
            // so they never steal letters from a text field.
            Button("Next Story (J)") { reader?.selectAdjacent(forward: true) }
                .disabled(reader?.items.isEmpty != false)
            Button("Previous Story (K)") { reader?.selectAdjacent(forward: false) }
                .disabled(reader?.items.isEmpty != false)
            Button("Next Unread Story (N)") { reader?.selectNextUnread() }
                .disabled(reader?.items.isEmpty != false)
            Divider()
            let item = reader?.selected
            Button("Open Original") { if let item { reader?.engine.openStory(item.article) } }
                .keyboardShortcut("o", modifiers: .command).disabled(item?.link == nil)
            Button(item?.saved == true ? "Remove from Saved" : "Save Story") {
                if let item { reader?.bookmark(item) }
            }.keyboardShortcut("s", modifiers: .command).disabled(item == nil || reader?.writing == true)
            Button(item?.unread == false ? "Mark Unread" : "Mark Read") {
                if let item { reader?.change(item, .read(item.unread)) }
            }.keyboardShortcut("u", modifiers: [.command, .shift]).disabled(item == nil || reader?.writing == true)
            Button(item?.following == true ? "Unfollow Story" : "Follow Story") {
                if let item { reader?.change(item, .follow(!item.following)) }
            }.keyboardShortcut("l", modifiers: [.command, .shift]).disabled(item == nil || reader?.writing == true)
            Divider()
            Button("Mark All as Read") { reader?.markAllRead() }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(reader?.canMarkAll != true || reader?.writing == true)
            Button("Mark Older Than This as Read") { reader?.markOlderRead() }
                .keyboardShortcut("k", modifiers: [.command, .option])
                .disabled(item == nil || reader?.canMarkAll != true || reader?.writing == true)
            Button("Mark Update Seen") {
                if let item { reader?.markUpdateSeen(item) }
            }.keyboardShortcut("m", modifiers: [.command, .shift])
                .disabled(item?.followUpdate != true || reader?.loading == true || reader?.writing == true)
            Divider()
            Button("Reading Digest…") { reader?.showDigest() }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(reader?.items.isEmpty != false || reader?.loading == true)
            Button("Research Library…") { reader?.panel = .library }
                .keyboardShortcut("l", modifiers: .command).disabled(reader == nil)
            Button("Edit Story and Drafts…") { if let item { reader?.panel = .editor(item.id) } }
                .keyboardShortcut("e", modifiers: [.command, .shift]).disabled(item == nil)
            Button("Copy X Draft") { if let item { reader?.engine.copyTweet(item.article) } }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(item?.safeLinks != true || item?.article.tweet.isEmpty != false || (item?.article.tweetChars ?? 281) > 280)
            if let reader, let item {
                HandoffCommands(reader: reader, engine: reader.engine, item: item)
            }
            Button("Reveal Exports") { reader?.engine.revealExports() }.disabled(reader == nil)
        }
    }
}

/// View → Bigger Text / Smaller Text / Actual Size for the story reader.
private struct TextSizeCommands: Commands {
    @ObservedObject private var settings = SettingsStore.shared

    var body: some Commands {
        CommandGroup(after: .toolbar) {
            Divider()
            Button("Bigger Text") { settings.adjustReaderSize(by: 1) }
                .keyboardShortcut("+", modifiers: .command)
                .disabled(settings.readerSize >= SettingsStore.readerSizes.upperBound)
            Button("Smaller Text") { settings.adjustReaderSize(by: -1) }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(settings.readerSize <= SettingsStore.readerSizes.lowerBound)
            Button("Actual Size") { settings.adjustReaderSize(by: nil) }
                .keyboardShortcut("0", modifiers: .command)
                .disabled(settings.readerSize == SettingsStore.defaultReaderSize)
            Divider()
        }
    }
}
