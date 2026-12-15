import AppKit
import SwiftUI

/// The reader can take online SQLite snapshots. Application archives are
/// offered on first launch only, with the legacy app and its writers stopped.
struct BackupView: View {
    typealias ReviewAction = (URL, MigrationSummary) -> Void
    private let review: ReviewAction?
    private var legacy: Bool { review != nil }

    @Environment(\.dismiss) private var dismiss
    @State private var stopped = false
    @State private var busy = false
    @State private var problem = ""
    @State private var result: (URL, MigrationSummary)?

    init(review: ReviewAction? = nil) { self.review = review }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let (url, info) = result {
                Label("Backup verified", systemImage: "checkmark.seal.fill")
                    .font(.title.bold()).foregroundStyle(.green)
                let stories = ReaderText.quantity(info.counts["stories", default: 0], "story", "stories")
                let revisions = ReaderText.quantity(info.counts["events", default: 0], "revision")
                Text("\(stories) · \(revisions) · \(ByteCountFormatter.string(fromByteCount: info.bytes, countStyle: .file))")
                Text(verbatim: url.path).font(.callout).textSelection(.enabled)
                Text("Keep this folder and its manifest together. To recover, select the folder in Import Backup before creating a new library.")
                HStack {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    Spacer()
                    Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
                    if let review {
                        Button("Review for Import…") {
                            dismiss()
                            review(url, info)
                        }.buttonStyle(.borderedProminent)
                    }
                }
            } else {
                Label(legacy ? "Back up Agent News Bot" : "Back up research", systemImage: "externaldrive.badge.plus")
                    .font(.title2.bold())
                Text(legacy
                     ? "Copy the original Mac library, preferences and Exports folder into a new verified backup. The original stays in place. You can review the backup before importing."
                     : "Save the journal, bookmarks, drafts, read and follow state, saved searches, alerts, consumer checkpoints and any local caches. Each SQLite database is copied separately.")
                if legacy {
                    Text("For other export folders, follow the application backup guide. The bridge token and Keychain credentials are excluded.")
                    Toggle("I’ve quit Agent News Bot and paused its consumers and other writers.", isOn: $stopped)
                        .toggleStyle(.checkbox)
                } else {
                    Text("This excludes preferences, exported files, bridge tokens and Keychain credentials. Caches can contain feed URLs. Quit the app and follow the backup guide to include preferences and exports.")
                }
                Label("The backup is private and unencrypted. Choose a trusted folder outside the library. Verification needs Python 3.10 or newer.",
                      systemImage: "lock.open").font(.callout).foregroundStyle(.secondary)
                if !problem.isEmpty {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange).textSelection(.enabled)
                }
                if busy {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("Copying and checking the backup…").foregroundStyle(.secondary)
                    }
                } else {
                    HStack {
                        if let guide = Bundle.main.url(forResource: "APPLICATION_RECOVERY", withExtension: "md") {
                            Button("Backup Guide") { NSWorkspace.shared.open(guide) }.buttonStyle(.link)
                        }
                        Spacer()
                        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                        Button("Choose Folder…") { choose() }
                            .buttonStyle(.borderedProminent).disabled(legacy && !stopped)
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(26).frame(width: 520)
        .interactiveDismissDisabled(busy)
    }

    private func choose() {
        guard !busy, !legacy || stopped else { return }
        let panel = NSOpenPanel()
        panel.title = "Choose a parent folder for the backup"
        panel.message = "WireShadows will create a new dated folder here and verify its contents."
        panel.prompt = "Create Backup"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.resolvesAliases = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let prefix = legacy ? "AgentNewsBot" : "WireShadows-Research"
        let date = Date().ISO8601Format().replacingOccurrences(of: ":", with: "-")
        let target = folder.appendingPathComponent("\(prefix)-\(date)-\(UUID().uuidString.prefix(6))", isDirectory: true)
        problem = ""
        busy = true
        Task {
            defer { busy = false }
            do {
                let coordinator = MigrationCoordinator()
                let info: MigrationSummary
                if legacy {
                    let domain = AppPaths.bundleId.contains(".test.") ? AppPaths.bundleId + ".legacy" : "ai.shadowfetch.agentnewsbot"
                    guard NSRunningApplication.runningApplications(withBundleIdentifier: domain).isEmpty else {
                        throw MigrationCoordinator.Failure.running
                    }
                    let prefs = UserDefaults.standard.persistentDomain(forName: domain) ?? [:]
                    let data = try PropertyListSerialization.data(fromPropertyList: prefs, format: .binary, options: 0)
                    info = try await coordinator.backupApplication(home: AppPaths.legacyProfile, preferences: data,
                                                                   archive: target, writersStopped: stopped)
                } else {
                    info = try await coordinator.backupResearch(to: target)
                }
                result = (target, info)
            } catch { problem = error.localizedDescription }
        }
    }
}
