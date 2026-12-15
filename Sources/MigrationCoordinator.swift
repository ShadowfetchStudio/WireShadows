import Foundation
import Darwin

/// No profile is opened until the user has reviewed an archive or chosen a new desk.
/// Helpers receive explicit paths. No defaults export, Keychain read or agent probe occurs here.
struct MigrationSummary: Decodable, Sendable {
    struct Preferences: Decodable, Sendable {
        let autoRefresh: Bool?
        let refreshMinutes: Int?
        let enabledDesks: [String]?
        let maxPerDesk: Int?
        let lookbackHours: Double?
        let appearance: String?
        let bridgePort: Int?
        let weatherCity: String?
        let marketSymbols: String?
        let readerSort: String?
        let readerSize: Int?
        let markOnSelection: Bool?
        let showMenuExtra: Bool?
        let disabledSourceIDs: [String]?

        var disabledBuiltIns: Set<String> {
            Set(disabledSourceIDs ?? []).intersection(FeedRegistry.builtIns.map(\.id))
        }

        var description: [String] {
            var lines: [String] = []
            if let enabledDesks {
                lines.append("Desks · " + enabledDesks.compactMap { Desk(rawValue: $0)?.title }.joined(separator: ", "))
            }
            if let appearance { lines.append("Appearance · " + appearance.capitalized) }
            if let autoRefresh { lines.append("Automatic refresh · " + (autoRefresh ? "On" : "Off")) }
            if let refreshMinutes { lines.append("Interval · \(refreshMinutes) minutes") }
            if let maxPerDesk { lines.append("Stories per desk · \(maxPerDesk)") }
            if let lookbackHours { lines.append("Lookback · \(Int(lookbackHours)) hours") }
            if let weatherCity { lines.append("Weather · \(weatherCity)") }
            if let marketSymbols { lines.append("Markets · \(marketSymbols)") }
            if let bridgePort { lines.append("Bridge port · \(bridgePort) (listener stays off)") }
            if let readerSort { lines.append("Sort · \(readerSort)") }
            if let readerSize { lines.append("Text · \(readerSize) pt") }
            if let markOnSelection { lines.append("Mark on selection · " + (markOnSelection ? "On" : "Off")) }
            if let showMenuExtra { lines.append("Menu bar icon · " + (showMenuExtra ? "On" : "Off")) }
            if !disabledBuiltIns.isEmpty { lines.append("Disabled built-in sources · \(disabledBuiltIns.count)") }
            return lines
        }
    }

    let kind: String
    let version: Int
    let bytes: Int64
    let counts: [String: Int]
    let roots: [String]
    let digest: String
    let values: Preferences?
    private let feeds: [CustomFeed]?

    /// Never use decoded URLs directly. Apply the same duplicate, count, desk,
    /// label and public address checks as the Sources editor.
    var reviewedFeeds: [CustomFeed] {
        guard let feeds else { return [] }
        return CustomFeed.load(try? JSONEncoder().encode(feeds))
    }
    var skippedFeeds: Int { max(0, (feeds?.count ?? 0) - reviewedFeeds.count) }
}

struct MigrationCoordinator: Sendable {
    enum Failure: LocalizedError {
        case python, unsafe, exists, space, invalid, incomplete, mismatch, staging, unsupported, backup, running
        var errorDescription: String? {
            switch self {
            case .python: return "Backup and import require Python 3.10 or later with SQLite support. Reading news works without Python."
            case .backup: return "Couldn’t verify a new backup. Choose a writable folder outside the library, check disk space and inspect the recovery guide. Keep any incomplete copy separate."
            case .running: return "Quit Agent News Bot and pause its agents, consumers and other writers before making a backup."
            case .unsafe: return "Choose a private, local backup folder. Linked or incomplete locations can’t be used."
            case .exists: return "The WireShadows folder already exists. Quit and reopen to use it. Nothing was replaced."
            case .space: return "There isn’t enough free space to stage the research and build the search index."
            case .invalid: return "The backup could not be verified. Choose a complete Mac application or research backup with its original manifest and files."
            case .incomplete: return "This profile has an incomplete recovery marker. Keep it for inspection and restore a verified backup to a new location."
            case .mismatch: return "The backup changed after review or the restored research failed verification. The original is unchanged."
            case .staging: return "Import failed. Check disk space and permissions. The staging folder was left inactive for inspection."
            case .unsupported: return "The selected profile is not a private WireShadows directory. Check its location and permissions."
            }
        }
    }

    let destination: URL
    let helper: URL
    let python: String?

    init(destination: URL = AppPaths.profile,
         helper: URL = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/migrate.py"),
         python: String? = nil) {
        self.destination = destination
        self.helper = helper
        self.python = python
    }

    /// lstat also sees broken symlinks. A destination that cannot be inspected
    /// is never treated as an empty profile or a valid import destination.
    func existingProfile() throws -> Bool {
        var info = stat()
        guard destination.lastPathComponent.caseInsensitiveCompare("AgentNewsBot") != .orderedSame else {
            throw Failure.unsupported
        }
        if lstat(destination.path, &info) != 0 {
            guard errno == ENOENT else { throw Failure.unsupported }
            return false
        }
        guard info.st_mode & S_IFMT == S_IFDIR, info.st_uid == getuid(),
              info.st_mode & 0o022 == 0 else { throw Failure.unsupported }
        guard !AppPaths.recoveryIncomplete(in: destination) else { throw Failure.incomplete }
        _ = try libraryID()
        return true
    }

    /// Local to this installation. A newly imported copy must never inherit
    /// a displaced library's unattended connections or provider credentials.
    /// Unmarked libraries from earlier builds keep their original namespace.
    private static let identityFile = "WireShadows-Library.id"

    func libraryID() throws -> UUID? {
        let file = destination.appendingPathComponent(Self.identityFile)
        let fd = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            if errno == ENOENT { return nil }
            throw Failure.unsupported
        }
        defer { close(fd) }
        var info = stat()
        var buffer = [UInt8](repeating: 0, count: 36)
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
              info.st_uid == getuid(), info.st_mode & 0o077 == 0, info.st_size == 36,
              read(fd, &buffer, 36) == 36,
              let value = UUID(uuidString: String(decoding: buffer, as: UTF8.self)) else {
            throw Failure.unsupported
        }
        return value
    }

    /// Publish a fully prepared directory, identifier included, in one step.
    private func install(_ home: URL) throws -> UUID {
        let id = UUID()
        try PrivateExport.write(Data(id.uuidString.utf8), to: home.appendingPathComponent(Self.identityFile))
        guard renamex_np(home.path, destination.path, UInt32(RENAME_EXCL)) == 0 else {
            throw errno == EEXIST ? Failure.exists : Failure.staging
        }
        return id
    }

    private func interpreter() async throws -> String {
        let choices = python.map { [$0] } ?? ["/opt/homebrew/bin/python3", "/usr/local/bin/python3", "/usr/bin/python3"]
        for path in choices where FileManager.default.isExecutableFile(atPath: path) {
            let code = "import sqlite3,sys; assert sys.version_info >= (3,10); sqlite3.connect(':memory:').execute(\"SELECT json_valid('{}')\")"
            if (try? await AgentProcess.run(path: path, arguments: ["-I", "-B", "-S", "-c", code], timeout: 10, maxOutput: 4096)) != nil {
                return path
            }
        }
        throw Failure.python
    }

    private func invoke(_ args: [String]) async throws -> MigrationSummary {
        let path = try await interpreter()
        do {
            let raw = try await AgentProcess.run(path: path, arguments: ["-I", "-B", "-S", helper.path] + args,
                                                 timeout: 900, maxOutput: 512 * 1024)
            return try JSONDecoder().decode(MigrationSummary.self, from: Data(raw.utf8))
        } catch is CancellationError { throw CancellationError() }
        catch {
            if args.first?.hasPrefix("backup-") == true { throw Failure.backup }
            throw args.first == "review" ? Failure.invalid : Failure.staging
        }
    }

    func backupResearch(to archive: URL) async throws -> MigrationSummary {
        guard try existingProfile() else { throw Failure.unsupported }
        return try await invoke(["backup-research", "--home", destination.path, "--backup", archive.path])
    }

    /// Only the explicit welcome-screen action provides the stopped legacy
    /// profile and defaults export. A research-only backup never reads either.
    func backupApplication(home: URL, preferences: Data, archive: URL, writersStopped: Bool) async throws -> MigrationSummary {
        guard writersStopped else { throw Failure.running }
        guard try !existingProfile(), preferences.count <= 512 * 1024 else { throw Failure.backup }
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        guard mkdir(temporary.path, 0o700) == 0 else { throw Failure.backup }
        let config = temporary.appendingPathComponent("preferences.plist")
        defer {
            // Remove only this operation's own short-lived private export.
            _ = unlink(config.path)
            _ = rmdir(temporary.path)
        }
        try preferences.write(to: config, options: .withoutOverwriting)
        guard chmod(config.path, 0o600) == 0 else { throw Failure.backup }
        return try await invoke(["backup-application", "--home", home.path, "--config", config.path,
                                 "--backup", archive.path, "--writers-stopped", "--show-settings"])
    }

    func review(_ archive: URL) async throws -> MigrationSummary {
        guard try !existingProfile() else { throw Failure.exists }
        return try await invoke(["review", "--backup", archive.path, "--show-settings"])
    }

    private func parent() throws -> URL {
        let folder = destination.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        return folder
    }

    @discardableResult
    func startFresh() throws -> UUID {
        guard try !existingProfile() else { throw Failure.exists }
        let home = try parent().appendingPathComponent(".WireShadows-Start-" + UUID().uuidString, isDirectory: true)
        guard mkdir(home.path, 0o700) == 0 else { throw Failure.staging }
        return try install(home)
    }

    /// Restores and migrates a new sibling, then makes it visible with one
    /// no-replace rename. No intermediate folder is ever opened as the active home.
    @discardableResult
    func activate(_ archive: URL, reviewed: MigrationSummary, snapshots: String,
                  importSettings: Bool, importFeeds: Bool = false) async throws -> UUID {
        guard try !existingProfile() else { throw Failure.exists }
        guard snapshots.isEmpty || reviewed.roots.contains(snapshots) else { throw Failure.invalid }
        let folder = try parent()
        let capacity = try FileManager.default.attributesOfFileSystem(forPath: folder.path)[.systemFreeSize] as? NSNumber
        guard reviewed.bytes > 0, reviewed.bytes <= 8 * 1024 * 1024 * 1024,
              (capacity?.int64Value ?? 0) > reviewed.bytes + 64 * 1024 * 1024 else { throw Failure.space }
        let stage = folder.appendingPathComponent(".WireShadows-Import-" + UUID().uuidString, isDirectory: true)
        let result = try await invoke(["stage", "--backup", archive.path, "--digest", reviewed.digest,
                                       "--snapshots", snapshots, "--destination", stage.path])
        let home = stage.appendingPathComponent("profile", isDirectory: true)
        guard result.digest == reviewed.digest, result.counts == reviewed.counts,
              !AppPaths.recoveryIncomplete(in: stage), !AppPaths.recoveryIncomplete(in: home) else {
            throw Failure.mismatch
        }
        try Task.checkCancellation()
        let journal = StoryStore(path: home.appendingPathComponent("stories.sqlite"))
        do {
            try journal.withDB(readOnly: true) { db in
                guard try journal.run(db, "PRAGMA integrity_check") == [["ok"]] else { throw Failure.mismatch }
                for table in ["stories", "events", "editorial", "identity_aliases", "consumers", "group_repairs",
                              "watch_alerts", "watch_matches", "library_preferences", "reader_story_state"] {
                    guard let expected = reviewed.counts[table] else { continue }
                    let count = Int(try journal.run(db, "SELECT count(*) FROM \(table)")[0][0])
                    guard let count, count == expected || (table == "identity_aliases" && count > expected) else {
                        throw Failure.mismatch
                    }
                }
                guard try journal.run(db, "SELECT 1 FROM migrations WHERE name='reader-v1'") == [["1"]] else {
                    throw Failure.mismatch
                }
            }
            _ = try BridgeCredential.loadOrCreate(at: home.appendingPathComponent("bridge.token"))
            let receipt: [String: Any] = [
                "version": 1, "app_version": APIContract.appVersion, "archive_version": reviewed.version,
                "archive_kind": reviewed.kind, "source_counts": reviewed.counts, "reader_schema": "reader-v1",
                "consumer_generations_advanced": true, "credentials_imported": false,
                "custom_feeds_selected_paused": importFeeds ? reviewed.reviewedFeeds.count : 0,
                "ordinary_settings_selected": importSettings, "verified_at": ISO8601DateFormatter().string(from: Date())
            ]
            let data = try JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys])
            let url = home.appendingPathComponent("WireShadows-Import.json")
            try data.write(to: url, options: .withoutOverwriting)
            guard chmod(url.path, 0o600) == 0 else { throw Failure.staging }
        } catch let error as Failure { throw error }
        catch { throw Failure.staging }
        try Task.checkCancellation()
        return try install(home)
    }
}
