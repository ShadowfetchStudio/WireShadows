import SwiftUI
import AppKit

@MainActor
final class LaunchSession: ObservableObject {
    @Published private(set) var reader: ReaderModel?
    var engine: NewsEngine? { reader?.engine }
    @Published private(set) var busy = ""
    @Published private(set) var blocked = false
    @Published private(set) var legacyFound = false
    @Published private(set) var review: MigrationSummary?
    @Published private(set) var error = ""
    @Published var snapshots = ""
    @Published var usePreferences = false
    @Published var useFeeds = false
    private var archive: URL?
    private var checked = false
    private let coordinator = MigrationCoordinator()

    func check() {
        guard !checked else { return }
        checked = true
        do {
            if try coordinator.existingProfile() {
                if !SettingsStore.shared.setupCompleted { SettingsStore.shared.beginProfile(recovered: true) }
                open()
            } else {
                legacyFound = FileManager.default.fileExists(atPath: AppPaths.legacyProfile.appendingPathComponent("stories.sqlite").path)
            }
        } catch {
            blocked = true
            self.error = error.localizedDescription
        }
    }

    func start() {
        guard busy.isEmpty, !blocked, engine == nil else { return }
        do {
            let id = try coordinator.startFresh()
            SettingsStore.shared.beginProfile(libraryID: id)
            // Start Reading with automatic refresh on means "fetch now".
            open(refreshNow: SettingsStore.shared.autoRefresh)
        } catch { self.error = error.localizedDescription }
    }

    private func open(refreshNow: Bool = false) {
        reader = ReaderModel(engine: NewsEngine.shared)
        engine?.start(refreshNow: refreshNow)
    }

    func choose() {
        guard busy.isEmpty, !blocked, engine == nil else { return }
        let panel = NSOpenPanel()
        panel.title = "Select a Mac application or research backup"
        panel.message = "Choose a trusted backup folder containing manifest.json. Quit Agent News Bot and pause its consumers first."
        panel.prompt = "Review Backup"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        busy = "Verifying checksums and journal integrity…"
        error = ""
        Task {
            defer { busy = "" }
            do {
                let info = try await coordinator.review(url)
                reviewVerified(url, info)
            } catch { self.error = error.localizedDescription }
        }
    }

    func reviewVerified(_ url: URL, _ info: MigrationSummary) {
        guard engine == nil, !blocked else { return }
        archive = url
        snapshots = info.roots.first(where: { $0 == "snapshots" }) ?? ""
        usePreferences = false
        useFeeds = false
        error = ""
        review = info
    }

    func cancelReview() {
        guard busy.isEmpty else { return }
        review = nil
        archive = nil
        error = ""
    }

    func activate() {
        guard busy.isEmpty, !blocked, engine == nil, let review, let archive else { return }
        busy = "Restoring the verified archive and building the search index…"
        error = ""
        Task {
            defer { busy = "" }
            do {
                let id = try await coordinator.activate(archive, reviewed: review, snapshots: snapshots,
                                                        importSettings: usePreferences, importFeeds: useFeeds)
                SettingsStore.shared.beginProfile(importing: usePreferences ? review.values : nil, recovered: true,
                                                  importedFeeds: useFeeds ? review.reviewedFeeds : [], libraryID: id)
                self.review = nil
                self.archive = nil
                open()
            } catch { self.error = error.localizedDescription }
        }
    }
}

struct LaunchView: View {
    @ObservedObject var session: LaunchSession
    @ObservedObject private var settings = SettingsStore.shared
    @State private var customize = false
    @State private var backingUp = false
    @State private var confirmFresh = false

    var body: some View {
        VStack(spacing: 22) {
            if let info = session.review {
                reviewView(info)
            } else if session.blocked {
                ContentUnavailableView("Library unavailable", systemImage: "externaldrive.badge.exclamationmark",
                    description: Text("Keep the current folder intact. Review the recovery instructions before trying again."))
                Button("Quit WireShadows") { NSApp.terminate(nil) }
            } else {
                welcome
            }
            if !session.busy.isEmpty {
                HStack { ProgressView().controlSize(.small); Text(session.busy) }
            }
            if !session.error.isEmpty {
                Label(session.error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
        }
        .disabled(!session.busy.isEmpty)
        .frame(maxWidth: 590).padding(36)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { session.check() }
        .sheet(isPresented: $backingUp) { BackupView(review: session.reviewVerified) }
        .alert("Start with an empty library?", isPresented: $confirmFresh) {
            Button("Cancel", role: .cancel) {}
            Button("Start Fresh") { session.start() }
        } message: {
            Text("Your original Agent News Bot library will stay in place. Import requires a new WireShadows folder and can’t merge into a library you’ve already created.")
        }
    }

    private var welcome: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable().interpolation(.high).frame(width: 104, height: 104).accessibilityHidden(true)
            Text("WireShadows").font(.largeTitle.bold()).fontDesign(.serif)
            Text("Read the latest reports, follow revisions and keep your research on this Mac.")
                .font(.title3).multilineTextAlignment(.center).frame(maxWidth: 400)
            if session.legacyFound {
                Label("Agent News Bot research found. Import a verified backup or start fresh. The original library stays in place.",
                      systemImage: "externaldrive.badge.checkmark").font(.callout).frame(maxWidth: 430)
            }
            VStack(spacing: 12) {
                HStack {
                    Label(ReaderText.quantity(settings.enabledDesks.count, "news desk", "news desks"), systemImage: "newspaper")
                    Spacer()
                    Button("Choose Desks…") { customize = true }
                }
                Divider()
                Toggle("Get stories now and every \(settings.refreshMinutes) minutes while open", isOn: $settings.autoRefresh)
                    .toggleStyle(.switch).frame(maxWidth: .infinity, alignment: .leading)
                Text("WireShadows contacts publishers directly. No account or key is needed. Turn this off to start offline and refresh with ⌘R when you’re ready. Agent connections start off.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(18).frame(maxWidth: 450, alignment: .leading).anbCard()
            HStack(spacing: 12) {
                Button("Import Backup…") { session.choose() }
                if session.legacyFound {
                    Button("Back Up Agent News Bot…") { backingUp = true }
                        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                } else {
                    Button("Start Reading") { session.start() }
                        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                        .disabled(settings.enabledDesks.isEmpty)
                }
            }.controlSize(.large)
            HStack(spacing: 16) {
                if session.legacyFound {
                    Button("Start Fresh…") { confirmFresh = true }.buttonStyle(.link)
                        .disabled(settings.enabledDesks.isEmpty)
                }
                if let guide = Bundle.main.url(forResource: "APPLICATION_RECOVERY", withExtension: "md") {
                    Button("Backup Guide") { NSWorkspace.shared.open(guide) }.buttonStyle(.link)
                }
            }
        }
        .sheet(isPresented: $customize) {
            VStack(alignment: .leading, spacing: 18) {
                Text("Choose your desks").font(.title.bold())
                Text("Change these any time in Settings.").foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 16) {
                    ForEach(Desk.allCases) { desk in
                        Toggle(desk.title, isOn: Binding(get: { settings.enabledDesks.contains(desk) }, set: { enabled in
                            if enabled { settings.enabledDesks.insert(desk) } else { settings.enabledDesks.remove(desk) }
                        }))
                    }
                }
                HStack {
                    Button("Select All") { settings.enabledDesks = Set(Desk.allCases) }
                    Spacer()
                    Button("Done") { customize = false }.keyboardShortcut(.defaultAction).disabled(settings.enabledDesks.isEmpty)
                }
            }.padding(26).frame(width: 450)
        }
    }

    private func reviewView(_ info: MigrationSummary) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Backup verified", systemImage: "checkmark.seal.fill").font(.title.bold()).foregroundStyle(.green)
            Text("Import into a new WireShadows library").font(.title2.bold())
            HStack(spacing: 28) {
                ForEach(["stories", "events", "editorial", "consumers"], id: \.self) { key in
                    VStack(alignment: .leading) {
                        Text(info.counts[key, default: 0], format: .number).font(.title.bold())
                        Text(key == "events" ? "Revisions" : key.capitalized).foregroundStyle(.secondary)
                    }
                }
            }
            Text("The backup contains \(ByteCountFormatter.string(fromByteCount: info.bytes, countStyle: .file)). Allow extra space for the search index and temporary files.")
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !info.roots.isEmpty {
                        Picker("Snapshots folder", selection: $session.snapshots) {
                            Text("Keep all as separate exports").tag("")
                            ForEach(info.roots, id: \.self) { Text($0).tag($0) }
                        }
                        Text("Other folders are preserved in Imported Exports.").font(.caption).foregroundStyle(.secondary)
                    }
                    if let prefs = info.values, !prefs.description.isEmpty {
                        Toggle("Use these ordinary settings", isOn: $session.usePreferences)
                        ForEach(prefs.description, id: \.self) { Text($0).font(.callout).foregroundStyle(.secondary) }
                    }
                    let feeds = info.reviewedFeeds
                    if !feeds.isEmpty {
                        Toggle("Import \(ReaderText.quantity(feeds.count, "custom feed")) paused", isOn: $session.useFeeds)
                        Text("Enable feeds individually in Sources after checking their addresses.")
                            .font(.caption).foregroundStyle(.secondary)
                        DisclosureGroup("Review feed addresses") {
                            ForEach(feeds) { feed in
                                VStack(alignment: .leading) {
                                    Text(verbatim: feed.label + " · " + feed.desk.title).bold()
                                    Text(verbatim: feed.url).textSelection(.enabled)
                                }.font(.callout).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    if info.skippedFeeds > 0 {
                        Text("\(ReaderText.quantity(info.skippedFeeds, "duplicate or invalid feed")) will be skipped.").font(.callout)
                    }
                    Text("Stop the old app and pause consumers before importing. Old files and this backup stay in place. Credentials are excluded. The bridge starts off with a new token. Reconcile consumers before reconnecting.")
                    Text(session.usePreferences && info.values?.autoRefresh == true
                         ? "Your selected settings will start automatic refresh."
                         : "Automatic refresh stays off. You can refresh manually whenever you’re ready.")
                        .foregroundStyle(.secondary)
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            }.anbCard()
            HStack {
                Button("Back") { session.cancelReview() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Import and Open") { session.activate() }.buttonStyle(.borderedProminent)
            }
        }.frame(maxHeight: 540)
    }
}
