import Combine
import Foundation

/// Runs the same launch, settings, engine and reader model as the app, with a
/// fresh private WIRESHADOWS_HOME seeded by tests/manual/seed_reader.py.
@MainActor
enum ReaderWorkflow {
    enum Failure: Error { case unisolated, timeout, empty }

    static func settle(_ ready: () -> Bool) async throws {
        for _ in 0..<500 {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw Failure.timeout
    }

    static func paging() async throws -> [String: Any] {
        guard AppPaths.bundleId.contains(".test."), AppPaths.profile.lastPathComponent == "paging-workflow"
        else { throw Failure.unisolated }
        let session = LaunchSession()
        SettingsStore.shared.autoRefresh = false
        session.check()
        guard let model = session.reader else { throw Failure.empty }
        try await settle { !model.engine.isRestoring }
        model.navigate(.search)
        try await settle { !model.loading }
        guard model.items.count == 50 else { throw Failure.empty }
        model.select(model.items.last?.id)
        model.selectAdjacent(forward: true)
        try await settle { !model.loading }
        var output: [String: Any] = ["nextPage": model.selection ?? ""]
        model.selectAdjacent(forward: false)
        try await settle { !model.loading }
        output["previousPage"] = model.selection ?? ""
        model.filters.unread = true
        try await settle { !model.loading }
        let item = model.items[17]
        model.select(item.id)
        model.change(item, .read(true))
        try await settle { !model.writing && !model.loading }
        output["afterRead"] = model.selection ?? ""
        for _ in 0..<2 {
            model.changePage(forward: true)
            try await settle { !model.loading }
        }
        model.select(model.items.last?.id)
        output["page"] = model.page
        output["final"] = model.selection ?? ""
        output["atEnd"] = !model.selectAdjacent(forward: true)
        model.filters = ReaderFilters()
        try await settle { !model.loading }
        output["reset"] = model.page == 1 && model.items.count == 50
        let selected = model.selection
        // A corrupt payload on page two must not relabel page one or discard selection.
        let store = model.engine.stories
        let saved = try store.withDB { db in
            let payload = try store.run(db, "SELECT payload FROM stories WHERE id='story-00050'")[0][0]
            try store.run(db, "UPDATE stories SET payload='broken' WHERE id='story-00050'")
            return payload
        }
        model.changePage(forward: true)
        try await settle { !model.loading }
        output["survivedFailure"] = model.page == 1 && model.selection == selected &&
            !model.problem.isEmpty && model.items.first?.id == "story-00000"
        _ = try store.withDB { db in
            try store.run(db, "UPDATE stories SET payload=? WHERE id='story-00050'", [saved])
        }
        model.retryLoad()
        try await settle { !model.loading }
        output["retried"] = model.problem.isEmpty && model.page == 2 && model.selection == "story-00050"
        model.engine.settings.markOnSelection = true
        model.selectAdjacent(forward: false)
        try await settle { !model.loading && !model.writing && model.selected?.unread == false }
        output["autoRead"] = model.selection == "story-00049"
        model.changePage(forward: true)
        try await settle { !model.loading }
        try await Task.sleep(for: .milliseconds(950))
        output["passivePage"] = model.selected?.unread == true
        return output
    }

    /// Triage on the 105-story paging fixture: queued writes, bulk marks with
    /// undo and redo, the Undo banner, next unread across pages, and the kept
    /// row under the Unread filter.
    static func triage() async throws -> [String: Any] {
        guard AppPaths.bundleId.contains(".test."), AppPaths.profile.lastPathComponent == "triage-workflow"
        else { throw Failure.unisolated }
        let session = LaunchSession()
        SettingsStore.shared.autoRefresh = false
        session.check()
        guard let model = session.reader else { throw Failure.empty }
        let settings = model.engine.settings
        settings.markOnSelection = false
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.undoManager = undo
        try await settle { !model.engine.isRestoring }
        model.navigate(.search)
        try await settle { !model.loading }
        guard model.items.count == 50 else { throw Failure.empty }
        let store = model.engine.stories
        func unread(_ text: String = "") throws -> Set<String> {
            var query = ReaderQuery()
            query.text = text
            query.unread = true
            query.limit = 100
            var ids = Set<String>(), page = try store.readerPage(query)
            while true {
                ids.formUnion(page.items.map(\.id))
                guard let next = page.next else { return ids }
                query.cursor = next
                page = try store.readerPage(query)
            }
        }
        func state() throws -> [[String]] {
            try store.withDB(readOnly: true) { db in
                try store.run(db, "SELECT story_id,printf('%!.17g',read_at),read_revision,followed_at FROM reader_story_state ORDER BY story_id")
            }
        }
        var out: [String: Any] = [:]
        // Two writes in a row: the second used to be dropped while the first ran.
        let first = model.items[0], second = model.items[1]
        model.change(first, .read(true))
        model.change(second, .read(true))
        try await settle { !model.writing && !model.loading }
        let afterQueue = try unread()
        out["queued"] = !afterQueue.contains(first.id) && !afterQueue.contains(second.id) && afterQueue.count == 103
        let original = try state()

        // Mark all in a filtered view covers matching stories on every page only.
        model.filters.text = "orbit 1"
        try await settle { !model.loading }
        let matching = Set(model.items.map(\.id))
        model.markAllRead()
        try await settle { !model.writing && !model.loading }
        let remaining = try unread()
        out["filteredMarked"] = matching.count == 16 && remaining.isDisjoint(with: matching) &&
            remaining.count == 103 - 15 && model.undoOffer?.text == "Marked 15 stories read"
        undo.undo()
        try await settle { !model.writing && !model.loading }
        let undone = try state()
        out["filteredUndo"] = undone == original && model.undoOffer == nil && undo.canRedo
        undo.redo()
        try await settle { !model.writing && !model.loading }
        let redone = try unread()
        out["filteredRedo"] = redone.isDisjoint(with: matching) && undo.canUndo
        undo.undo()
        try await settle { !model.writing && !model.loading }
        out["filteredUndoAgain"] = try state() == original

        // Mark all across three pages, then undo from the banner.
        model.filters = ReaderFilters()
        try await settle { !model.loading }
        model.select(model.items[7].id)
        model.markAllRead()
        try await settle { !model.writing && !model.loading }
        let none = try unread()
        out["allPages"] = none.isEmpty && model.items.allSatisfy { !$0.unread } &&
            model.undoOffer?.text == "Marked 103 stories read"
        model.undoOffered()
        try await settle { !model.writing && !model.loading }
        let restored = try state()
        // The banner's undo is itself undoable (⌘Z marks them read again).
        out["bannerUndo"] = restored == original && model.selection == model.items[7].id &&
            undo.canUndo && undo.undoActionName == "Restore Unread"

        // Mark older: the selected story and everything below it, on every page.
        let pivot = model.items[10]
        model.select(pivot.id)
        model.markOlderRead()
        try await settle { !model.writing && !model.loading }
        let older = try unread()
        out["older"] = older == Set((2..<10).map { String(format: "story-%05d", $0) })
        undo.undo()
        try await settle { !model.writing && !model.loading }
        out["olderUndo"] = try state() == original

        // N: next unread across pages, then wrap to the top of the view.
        model.select(model.items[3].id)
        model.markOlderRead()
        try await settle { !model.writing && !model.loading }
        let late = model.engine.stories
        _ = try late.withDB { db in
            try late.run(db, "DELETE FROM reader_story_state WHERE story_id IN ('story-00101','story-00002')")
        }
        model.reload()
        try await settle { !model.loading }
        model.select("story-00005")
        model.selectNextUnread()
        try await settle { !model.loading && model.selection == "story-00101" }
        out["nextAcrossPages"] = model.page == 3
        model.selectNextUnread()
        try await settle { !model.loading && model.selection == "story-00002" }
        out["nextWraps"] = model.page == 1
        model.selectNextUnread()
        try await settle { !model.loading && model.selection == "story-00101" }
        out["nextCycles"] = model.page == 3

        // Under the Unread filter, a story marked on selection stays listed
        // until the selection moves, then leaves at the next reload.
        _ = try late.withDB { db in try late.run(db, "DELETE FROM reader_story_state") }
        model.filters = ReaderFilters()
        try await settle { !model.loading }
        settings.markOnSelection = true
        model.filters.unread = true
        try await settle { !model.loading }
        let kept = model.items[1]
        model.select(kept.id)
        try await Task.sleep(for: .milliseconds(950))
        try await settle { !model.writing && !model.loading }
        let stillListed = model.items.contains { $0.id == kept.id } && model.selected?.unread == false
        let unreadNow = try unread()
        out["autoMarkInUnread"] = stillListed && !unreadNow.contains(kept.id) && model.keptVisible == kept.id
        let next = model.items[2]
        model.select(next.id)
        out["staysUntilReload"] = model.items.contains { $0.id == kept.id } && model.keptVisible == nil
        try await Task.sleep(for: .milliseconds(950))
        try await settle { !model.writing && !model.loading }
        out["leftAfterMove"] = !model.items.contains { $0.id == kept.id } && model.items.contains { $0.id == next.id }
        out["error"] = model.problem
        return out
    }

    static func isolation(_ coordinator: MigrationCoordinator, old: URL) throws -> [String: Bool] {
        let domain = "ai.shadowfetch.wireshadows.profile-test." + UUID().uuidString
        let store = UserDefaults(suiteName: domain)!
        defer { store.removePersistentDomain(forName: domain) }
        let earlier = MigrationCoordinator(destination: old)
        let firstID = try earlier.startFresh()
        let first = SettingsStore.open(for: earlier, domain: domain)
        first.beginProfile(libraryID: firstID)
        first.agentsEnabled = true
        first.worldMonitorEnabled = true
        first.bridgeEnabled = true
        first.hermesAPIURL = "https://previous.example.org"
        first.markOnSelection = true
        let custom = try CustomFeed(label: "Fixture", url: "https://www.example.org/feed", desk: .world)
        try first.setCustomFeed(custom, enabled: true)
        let same = SettingsStore.open(for: earlier, domain: domain)
        let welcome = SettingsStore.open(for: coordinator, domain: domain)
        let secondID = try coordinator.startFresh()
        // Simulate a crash after the exclusive rename but before saving defaults.
        let interrupted = SettingsStore.open(for: coordinator, domain: domain)
        let skipped = !interrupted.setupCompleted && interrupted.customFeeds.isEmpty &&
            !interrupted.bridgeEnabled && !interrupted.agentsEnabled && !interrupted.worldMonitorEnabled
        if !interrupted.setupCompleted { interrupted.beginProfile(recovered: true) }
        let reopened = SettingsStore.open(for: coordinator, domain: domain)
        return [
            "same": same.setupCompleted && same.customFeeds == [custom] && same.agentsEnabled && same.bridgeEnabled,
            "welcome": !welcome.setupCompleted && !welcome.markOnSelection && welcome.customFeeds.isEmpty &&
                !welcome.agentsEnabled && !welcome.worldMonitorEnabled && !welcome.bridgeEnabled,
            "interrupted": skipped, "distinct": firstID != secondID,
            "reopen": reopened.setupCompleted && reopened.libraryID == secondID &&
                !reopened.autoRefresh && reopened.customFeeds.isEmpty && reopened.hermesAPIURL != first.hermesAPIURL,
            "keychain": first.credentialAccount("hermes-api") == same.credentialAccount("hermes-api") &&
                first.credentialAccount("hermes-api") != reopened.credentialAccount("hermes-api")
        ]
    }

    static func run(visit: Bool, stub: String? = nil) async throws -> [String: Any] {
        guard let home = ProcessInfo.processInfo.environment["WIRESHADOWS_HOME"], !home.isEmpty,
              AppPaths.bundleId.contains(".test."), AppPaths.profile.lastPathComponent == "reader-workflow",
              FileManager.default.fileExists(atPath: AppPaths.profile.appendingPathComponent("stories.sqlite").path)
        else { throw Failure.unisolated }
        let session = LaunchSession()
        let settings = SettingsStore.shared
        settings.autoRefresh = false
        settings.worldMonitorEnabled = false
        settings.agentsEnabled = false
        settings.bridgeEnabled = false
        session.check()
        guard let engine = session.engine else { throw Failure.empty }
        try await settle { !engine.isRestoring }
        guard let reader = session.reader else { throw Failure.empty }
        reader.reload()
        try await settle { !reader.loading }
        guard let top = reader.items.first, let last = reader.items.last else { throw Failure.empty }
        var out: [String: Any] = [
            "current": reader.items.count, "saved": reader.counts.saved, "alerts": reader.counts.alerts,
            "reports": top.reports().count, "cache": engine.coverageState,
            "carried": engine.carriedIDs.count, "listening": engine.bridge.isListening,
            "auto": settings.autoRefresh, "agents": settings.agentsEnabled, "connector": settings.worldMonitorEnabled,
            "followed": reader.counts.followed, "topRead": !top.unread, "lastRead": !last.unread
        ]
        if let stub {
            guard let address = URLComponents(string: stub), address.host == "127.0.0.1",
                  address.scheme == "http", address.port != nil,
                  reader.items.allSatisfy({ $0.article.host == "example.org" })
            else { throw Failure.unisolated }
            settings.hermesUseCLI = false
            settings.hermesAPIURL = stub
            settings.hermesModel = "reader-test"
            engine.hermes.canSend = true
            reader.review(.hermes)
            out["disabled"] = reader.panel == nil
            settings.agentsEnabled = true
            reader.review(.hermes, item: last)
            guard case .handoff(let single) = reader.panel else { throw Failure.empty }
            out["onlyLast"] = single.initial == [last.id]
            reader.panel = nil
            reader.review(.hermes)
            guard case .handoff(let batch) = reader.panel else { throw Failure.empty }
            out["page"] = batch.stories.count
            out["initial"] = batch.initial.count
            out["preview"] = batch.prompt(batch.initial)
            out["emptyRejected"] = batch.prompt([]) == nil
            out["unknownRejected"] = batch.prompt(["absent"]) == nil
            let all = Set(reader.items.map(\.id))
            out["limit"] = batch.prompt(all) != nil && batch.prompt(all.union(["extra"])) == nil
            settings.hermesModel = "unexpected"
            out["rerouteRejected"] = await !engine.deliver(batch, selected: batch.initial)
            settings.hermesModel = "reader-test"
            reader.send(batch, selected: batch.initial)
            reader.send(batch, selected: batch.initial)
            try await settle { reader.panel?.id == "reply" && !engine.sending }
            out["reply"] = engine.lastAgentReply
            return out
        }
        if !visit { return out }
        reader.showDigest()
        guard case .digest(let snapshot) = reader.panel else { throw Failure.empty }
        let digest = snapshot.text(scope: .page, limit: 10, excerpts: false)
        out["digestPreview"] = digest
        out["digestExcerpts"] = snapshot.text(scope: .unread, limit: 99, excerpts: true)
        out["digestNoUpdates"] = snapshot.text(scope: .updates, limit: 10, excerpts: false).isEmpty
        let url = AppPaths.profile.appendingPathComponent("reading.txt")
        try PrivateExport.write(Data(digest.utf8), to: url)
        do {
            try PrivateExport.write(Data("unwanted".utf8), to: url)
            out["digestProtected"] = false
        } catch let error as POSIXError {
            out["digestProtected"] = error.code == .EEXIST
        }
        reader.panel = nil
        let visible = settings.showMenuExtra
        var notifications = 0
        let token = settings.objectWillChange.sink { notifications += 1 }
        for _ in 0..<100 { settings.showMenuExtra = visible }
        out["unchangedNotifications"] = notifications
        settings.showMenuExtra.toggle()
        out["updatedNotifications"] = notifications
        settings.showMenuExtra = visible
        token.cancel()
        out["headlinesOff"] = !settings.menuHeadlines && engine.menuHeadlines.isEmpty
        out["counts"] = ReaderText.quantity(1, "story", "stories") == "1 story" &&
            ReaderText.quantity(0, "story", "stories") == "0 stories" &&
            ReaderText.quantity(2, "revision") == "2 revisions"
        settings.menuHeadlines = true
        engine.refreshHeadlines()
        try await settle { engine.menuHeadlines.count == 5 }
        out["headlines"] = engine.menuHeadlines.map(\.label)
        out["singleLine"] = ReaderText.singleLine("  Morning\n\t \u{202E}Paper  ", limit: 36) == "Morning Paper" &&
            ReaderText.singleLine("1234567", limit: 5) == "12345…"
        let target = engine.menuHeadlines[3].id
        reader.navigate(.saved)
        reader.filters.text = "should disappear"
        reader.panel = .library
        reader.openHeadline(target)
        out["menuProtected"] = reader.section == .saved && reader.panel?.id == "library"
        reader.panel = nil
        reader.openHeadline(target)
        try await settle { !reader.loading }
        out["menuOpened"] = reader.section == .today && reader.selection == target &&
                            !reader.filters.active && reader.selected?.unread == true
        settings.enabledDesks = [.world]
        engine.refreshHeadlines()
        try await settle { engine.menuHeadlines.count == 2 }
        out["worldHeadlines"] = engine.menuHeadlines.map(\.label)
        settings.enabledDesks = Set(Desk.allCases)
        engine.refreshHeadlines()
        reader.filters.changesOnly = true
        try await settle { !reader.loading }
        out["noNew"] = reader.items.isEmpty
        reader.filters.changesOnly = false
        try await settle { !reader.loading }
        _ = try engine.stories.librarySettings(kind: "mute", name: last.article.source, value: true, write: true)
        engine.refreshHeadlines()
        try await settle { engine.menuHeadlines.count == 5 }
        out["muteApplied"] = !engine.menuHeadlines.contains(where: { $0.label.contains("archiving digital") })
        settings.menuHeadlines = false
        engine.refreshHeadlines()
        out["menuHidden"] = engine.menuHeadlines.isEmpty
        reader.reload()
        try await settle { !reader.loading }
        out["muted"] = reader.hiddenCount(last.article.desk) == 2 && reader.items.count == 10
        _ = try engine.stories.librarySettings(kind: "mute", name: last.article.source, value: nil, write: true)
        reader.reload()
        try await settle { !reader.loading }
        reader.select(last.id)
        reader.reload()
        try await settle { !reader.loading }
        out["selectionStable"] = reader.selected?.id == last.id
        reader.navigate(.search)
        for term in ["unrelated", "school", "rail", "absent", "weather"] { reader.filters.text = term }
        try await settle { !reader.loading }
        out["search"] = reader.items.map { $0.article.title }
        reader.showDigest()
        guard case .digest(let searchDigest) = reader.panel else { throw Failure.empty }
        out["filteredDigest"] = searchDigest.text(scope: .page, limit: 10, excerpts: false)
        reader.panel = nil
        reader.filters.source = "no matches"
        try await settle { !reader.loading }
        reader.showDigest()
        out["noEmptyDigest"] = reader.panel == nil
        out["empty"] = reader.items.isEmpty && reader.selection == nil
        reader.filters.clearRefinements()
        try await settle { !reader.loading }
        out["refined"] = reader.filters.text == "weather" && !reader.items.isEmpty && reader.filters.refinements.isEmpty
        reader.findPublisher(top.article.source)
        try await settle { !reader.loading }
        out["publisher"] = reader.filters.text.isEmpty && reader.items.contains { $0.id == top.id }
            && reader.filters.refinements == [top.article.source]
        reader.navigate(.today)
        try await settle { !reader.loading }
        out["restored"] = reader.selected?.id == last.id
        settings.markOnSelection = true
        reader.select(top.id)
        reader.select(last.id)
        try await settle { reader.selected?.unread == false && !reader.loading }
        reader.bookmark(top)
        try await settle { !reader.writing && !reader.loading }
        reader.change(top, .follow(true))
        try await settle { !reader.writing && !reader.loading }
        reader.navigate(.following)
        try await settle { !reader.loading }
        out["following"] = reader.items.map { $0.article.title }
        out["updatedSaved"] = reader.counts.saved
        _ = try engine.stories.withDB { db in
            try engine.stories.run(db, "UPDATE reader_story_state SET follow_seen_seq=1 WHERE story_id=?", [top.id])
        }
        reader.filters.source = "no such publisher"
        reader.filters.unread = true
        reader.showUpdates()
        try await settle { !reader.loading }
        guard let update = reader.selected else { throw Failure.empty }
        out["reviewUpdates"] = reader.reviewingUpdates && reader.counts.updates == 1 &&
            update.id == top.id && update.followUpdate && update.unread && reader.filters.source.isEmpty
        reader.markUpdateSeen(update)
        try await settle { !reader.loading && !reader.writing }
        out["acknowledged"] = reader.items.isEmpty && reader.counts.updates == 0 && reader.counts.followed == 1
        reader.filters.onlyUpdates = false
        try await settle { !reader.loading }
        out["independent"] = reader.selected?.unread == true && reader.selected?.saved == true
        out["error"] = reader.problem
        return out
    }
}
