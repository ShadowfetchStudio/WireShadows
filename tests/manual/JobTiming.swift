import Foundation

/// Offline model timings, with separate invocations for first open and reopen.
/// Only run on seed_reader.py output in a fresh test home.
@main @MainActor
struct JobTiming {
    enum Failure: Error { case fixture, timeout }
    static func main() async throws {
        guard AppPaths.bundleId.contains(".test."), AppPaths.profile.lastPathComponent == "job-fixture",
              FileManager.default.fileExists(atPath: AppPaths.profile.appendingPathComponent("stories.sqlite").path)
        else { throw Failure.fixture }
        var times: [String: Double] = [:]
        var start = ProcessInfo.processInfo.systemUptime
        func record(_ label: String) {
            let now = ProcessInfo.processInfo.systemUptime
            times[label] = (now - start) * 1000
            start = now
        }
        let session = LaunchSession()
        let settings = SettingsStore.shared
        settings.autoRefresh = false
        settings.agentsEnabled = false
        settings.bridgeEnabled = false
        settings.worldMonitorEnabled = false
        settings.markOnSelection = false
        session.check()
        guard let reader = session.reader else { throw Failure.fixture }
        let engine = reader.engine
        func settle() async throws {
            for _ in 0..<5000 {
                if !reader.loading && !reader.writing && !engine.isRestoring { return }
                try await Task.sleep(for: .milliseconds(1))
            }
            throw Failure.timeout
        }
        try await settle()
        reader.reload()
        try await settle()
        guard reader.items.count == 12, reader.items.allSatisfy({ $0.article.host == "example.org" }),
              let top = reader.selected, top.revision == 2 else { throw Failure.fixture }
        record("restore")
        reader.navigate(.desk(.science))
        try await settle()
        guard reader.items.contains(where: { $0.id == top.id }) else { throw Failure.fixture }
        record("desk")
        reader.select(top.id)
        if let previous = reader.selected, previous.saved {
            reader.bookmark(previous)
            try await settle()
            start = ProcessInfo.processInfo.systemUptime
        }
        guard let item = reader.selected, !item.saved else { throw Failure.fixture }
        reader.bookmark(item)
        try await settle()
        guard reader.selected?.saved == true else { throw Failure.fixture }
        record("save")
        guard Set(item.reports().map(\.source)) == ["Meridian Review", "Sky Bulletin"] else { throw Failure.fixture }
        record("compare")
        _ = try engine.stories.withDB { db in
            try engine.stories.run(db, "INSERT OR REPLACE INTO reader_story_state(story_id,followed_at,follow_seen_seq) VALUES (?,1,1)", [top.id])
        }
        start = ProcessInfo.processInfo.systemUptime
        reader.showUpdates()
        try await settle()
        guard reader.selected?.followUpdate == true,
              let last = try engine.stories.revisionPage(top.id).rows.last,
              let diff = last["diff"] as? [String: [String: Any]],
              diff["summary"]?["after"] as? String == top.article.summary else { throw Failure.fixture }
        record("changes")
        reader.navigate(.saved)
        try await settle()
        guard let other = reader.items.first(where: { $0.id != top.id }),
              let row = try engine.stories.editorial(other.id),
              let state = row["editorial"] as? [String: Any],
              state["notes"] as? String == "Synthetic notes for interface testing." else { throw Failure.fixture }
        record("notes")
        print(String(decoding: try JSONEncoder().encode(times), as: UTF8.self))
    }
}
