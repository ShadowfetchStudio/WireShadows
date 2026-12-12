import SwiftUI
import AppKit

@main
struct AgentNewsBotApp: App {
    @ObservedObject private var engine = NewsEngine.shared
    @ObservedObject private var settings = SettingsStore.shared
    @Environment(\.openWindow) private var openWindow

    init() {
        NSApplication.shared.appearance = SettingsStore.shared.appearance.nsAppearance
    }

    var body: some Scene {
        Window("Agent News Bot", id: "desk") {
            ContentView()
                .environmentObject(engine)
                .preferredColorScheme(settings.appearance.colorScheme)
                .frame(minWidth: 960, minHeight: 640)
                .onAppear {
                    NSApplication.shared.appearance = settings.appearance.nsAppearance
                    engine.start()
                }
                .onChange(of: settings.appearance) {
                    NSApplication.shared.appearance = settings.appearance.nsAppearance
                }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open News Desk") {
                    openWindow(id: "desk")
                    NSApp.activate(ignoringOtherApps: true)
                }
                .keyboardShortcut("n", modifiers: [.command])
            }
            CommandMenu("Desk") {
                Button("Fetch Fresh") {
                    Task { await engine.fetchFresh() }
                }
                .keyboardShortcut("r", modifiers: [.command])
                .disabled(engine.isFetching)
                Button("Bookmark Selected Story") {
                    if let article = engine.selected ?? engine.filtered.first {
                        engine.toggleBookmark(article)
                    }
                }
                .keyboardShortcut("b", modifiers: [.command])
                .disabled((engine.selected ?? engine.filtered.first) == nil)
                Button("Open Story in Browser") {
                    if let article = engine.selected ?? engine.filtered.first {
                        engine.openStory(article)
                    }
                }
                .keyboardShortcut("o", modifiers: [.command])
                .disabled((engine.selected ?? engine.filtered.first) == nil)
                Button("Copy Selected Tweet") {
                    if let article = engine.selected ?? engine.filtered.first {
                        engine.copyTweet(article)
                    }
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled({
                    guard let a = engine.selected ?? engine.filtered.first else { return true }
                    return a.tweet.isEmpty || a.tweetChars > 280
                }())
                Divider()
                Button("Send Selection to Hermes") {
                    Task { await engine.sendToHermes() }
                }
                .keyboardShortcut("h", modifiers: [.command, .shift])
                .disabled(engine.agentTestRunning || !engine.hermes.canSend || (engine.selected ?? engine.filtered.first) == nil)
                Button("Send Selection to OpenClaw") {
                    Task { await engine.sendToOpenClaw() }
                }
                .disabled(engine.agentTestRunning || !engine.openclaw.canSend || (engine.selected ?? engine.filtered.first) == nil)
                Divider()
                Button("Reveal Exports") {
                    engine.revealExports()
                }
            }
        }

        Settings {
            SettingsView()
                .environmentObject(engine)
                .preferredColorScheme(settings.appearance.colorScheme)
                .frame(width: 620, height: 560)
        }

        MenuBarExtra("Agent News Bot", systemImage: "dot.radiowaves.left.and.right") {
            Button(engine.isFetching ? "Fetching…" : "Fetch Fresh") {
                Task { await engine.fetchFresh() }
            }
            .disabled(engine.isFetching)
            Text("\(engine.articles.count) stories displayed")
            Divider()
            Button("Open Desk") {
                openWindow(id: "desk")
                NSApp.activate(ignoringOtherApps: true)
            }
            Button("Quit") { NSApp.terminate(nil) }
        }
    }
}
