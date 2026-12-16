import Foundation
import AppKit
import Combine

/// Plain text shared by the reader, system menus and local exports.
enum ReaderText {
    static func quantity(_ value: Int, _ singular: String, _ plural: String? = nil) -> String {
        let noun = value == 1 ? singular : (plural ?? singular + "s")
        return "\(value) \(noun)"
    }

    static func singleLine(_ value: String, limit: Int) -> String {
        let scalars = value.unicodeScalars.prefix(limit + 1).map { scalar -> Unicode.Scalar in
            if CharacterSet.controlCharacters.contains(scalar) || scalar.properties.isBidiControl { return " " }
            return scalar
        }
        let content = String(String.UnicodeScalarView(scalars.prefix(limit))).split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        return content + (scalars.count > limit ? "…" : "")
    }
}

struct MenuHeadline: Identifiable, Sendable {
    let id: String
    let label: String

    init(item: ReaderItem) {
        id = item.id
        let title = ReaderText.singleLine(item.article.title, limit: 72)
        label = title.isEmpty ? "Untitled report" : title
    }
}

enum ReaderSection: Hashable {
    case today, following, saved, search, desk(Desk)

    var title: String {
        switch self {
        case .today: return "Today"
        case .following: return "Following"
        case .saved: return "Saved"
        case .search: return "Search"
        case .desk(let desk): return desk.title
        }
    }

    var symbol: String {
        switch self {
        case .today: return "newspaper"
        case .following: return "star"
        case .saved: return "bookmark"
        case .search: return "magnifyingglass"
        case .desk(let desk): return desk.systemImage
        }
    }

    var desk: Desk? { if case .desk(let value) = self { return value }; return nil }
    var current: Bool { self == .today || desk != nil }

    /// A stable string for window restoration (`@SceneStorage`).
    var storageKey: String {
        switch self {
        case .today: return "today"
        case .following: return "following"
        case .saved: return "saved"
        case .search: return "search"
        case .desk(let desk): return "desk." + desk.rawValue
        }
    }

    init?(storageKey: String) {
        switch storageKey {
        case "today": self = .today
        case "following": self = .following
        case "saved": self = .saved
        case "search": self = .search
        default:
            guard storageKey.hasPrefix("desk."), let desk = Desk(rawValue: String(storageKey.dropFirst(5))) else { return nil }
            self = .desk(desk)
        }
    }
}

enum ReaderPanel: Identifiable {
    case library, savedHistory, alerts, operations, sources, backup, editor(String), repair(String), reply, handoff(ReaderHandoff)
    case digest(ReadingDigest)
    var id: String {
        switch self {
        case .library: return "library"
        case .savedHistory: return "saved-history"
        case .alerts: return "alerts"
        case .operations: return "operations"
        case .sources: return "sources"
        case .backup: return "backup"
        case .digest(let digest): return digest.id.uuidString
        case .editor(let sid): return "editor-" + sid
        case .repair(let sid): return "repair-" + sid
        case .reply: return "reply"
        case .handoff(let review): return review.id.uuidString
        }
    }
}

struct ReaderFilters: Equatable {
    enum Range: String, CaseIterable, Identifiable {
        case all = "Any time", day = "Last 24 hours", week = "Last 7 days", month = "Last 30 days", custom = "Date range"
        var id: String { rawValue }
    }
    var text = ""
    var source = ""
    var desk: Desk?
    var range: Range = .all
    var start = Calendar.current.startOfDay(for: Date())
    var end = Calendar.current.startOfDay(for: Date())
    var unread = false
    var saved = false
    var following = false
    var onlyUpdates = false
    var currentOnly = false
    var includeMuted = false
    var changesOnly = false

    var active: Bool {
        !text.isEmpty || !source.isEmpty || desk != nil || range != .all || unread || saved || following
            || onlyUpdates || currentOnly || includeMuted || changesOnly
    }

    /// Filters that would otherwise be hidden inside the popover.
    var refinements: [String] {
        var labels: [String] = []
        if let desk { labels.append(desk.title) }
        if changesOnly { labels.append("Latest changes") }
        if following { labels.append("Following") }
        if includeMuted { labels.append("Muted included") }
        if range == .custom {
            labels.append(start.formatted(date: .numeric, time: .omitted) + " – " +
                          end.formatted(date: .numeric, time: .omitted))
        } else if range != .all { labels.append(range.rawValue) }
        if !source.isEmpty { labels.append(ReaderText.singleLine(source, limit: 64)) }
        return labels
    }

    mutating func clearRefinements() {
        source = ""
        desk = nil
        range = .all
        changesOnly = false
        following = false
        includeMuted = false
    }

    func query(section: ReaderSection, sort: ReaderSort, cursor: ReaderCursor?, ids: Set<String>?,
               now: Date) -> ReaderQuery {
        var q = ReaderQuery()
        q.text = text
        q.source = source
        q.desk = section.desk ?? desk
        q.unread = unread
        q.saved = saved || section == .saved
        q.following = following || section == .following
        q.updatesOnly = onlyUpdates
        q.includeMuted = includeMuted || section == .saved || section == .following
        q.sort = sort
        q.currentIDs = ids
        q.cursor = cursor
        switch range {
        case .day: q.since = now.addingTimeInterval(-86400)
        case .week: q.since = now.addingTimeInterval(-7 * 86400)
        case .month: q.since = now.addingTimeInterval(-30 * 86400)
        case .custom:
            q.since = Calendar.current.startOfDay(for: start)
            q.until = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: end))
        case .all: break
        }
        return q
    }
}

/// The in-list banner offered after a bulk read change.
struct ReadUndoOffer: Identifiable, Equatable {
    let id = UUID()
    let text: String
}

/// One bulk read change on the undo stack. `receipt` always describes the
/// latest application, so undo and redo can alternate.
@MainActor
final class ReadMark {
    var receipt: ReadReceipt
    let selection: String?
    init(receipt: ReadReceipt, selection: String?) {
        self.receipt = receipt
        self.selection = selection
    }
}

@MainActor
final class ReaderModel: ObservableObject {
    let engine: NewsEngine
    @Published private(set) var section: ReaderSection = .today
    @Published var filters = ReaderFilters() {
        didSet {
            guard filters != oldValue else { return }
            markTask?.cancel()
            keptVisible = nil
            resetPaging()
            reload(debounce: oldValue.text != filters.text || oldValue.source != filters.source)
        }
    }
    @Published private(set) var items: [ReaderItem] = []
    @Published private(set) var selection: String?
    @Published private(set) var counts = ReaderCounts()
    @Published private(set) var loading = false
    @Published private(set) var writing = false
    @Published private(set) var next: ReaderCursor?
    @Published private(set) var page = 1
    @Published var message = ""
    @Published var problem = ""
    @Published var panel: ReaderPanel?
    @Published var focusSearch = 0
    /// Drives the toolbar search field (⌘F).
    @Published var searchPresented = false
    @Published private(set) var undoOffer: ReadUndoOffer?
    /// The window's undo stack (⌘Z), supplied by the view.
    weak var undoManager: UndoManager?
    private struct PageTarget {
        let cursors: [ReaderCursor]
        let selectLast: Bool
        let adjacent: Bool
        var select: String?
    }
    private var retryTarget: PageTarget?
    private var cursors: [ReaderCursor] = []
    private var remembered: [ReaderSection: String] = [:]
    private var anchor = Date()
    private var loadTask: Task<Void, Never>?
    private var locateTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var markTask: Task<Void, Never>?
    private var offerTask: Task<Void, Never>?
    private var offered: ReadMark?
    /// Writes run one at a time, in order. None is dropped.
    private var writeChain: Task<Void, Never>?
    private var pendingWrites = 0
    private var locating = false
    /// Marked read on selection while the Unread filter is on. It stays listed
    /// until the selection moves, so the row doesn't vanish under the reader.
    private(set) var keptVisible: String?
    private var request = 0
    private var requestedInbox = false

    var selected: ReaderItem? { items.first { $0.id == selection } }
    var current: Bool { section.current || (section == .search && filters.currentOnly) }

    func hiddenCount(_ desk: Desk) -> Int {
        guard !counts.hidden.isEmpty else { return 0 }
        return engine.displayIDs[desk, default: []].intersection(counts.hidden).count
    }

    init(engine: NewsEngine) { self.engine = engine }

    func navigate(_ value: ReaderSection) {
        if value == .search { focusSearch &+= 1; searchPresented = true }
        guard section != value else { return }
        if let selection { remembered[section] = selection }
        markTask?.cancel()
        keptVisible = nil
        section = value
        selection = remembered[value]
        items = []
        filters = ReaderFilters()
        resetPaging()
        reload()
    }

    func resetPaging() {
        retryTarget = nil
        page = 1
        cursors.removeAll()
        next = nil
        anchor = Date()
    }

    @discardableResult
    func changePage(forward: Bool, adjacent: Bool = false) -> Bool {
        guard !loading else { return false }
        var proposed = cursors
        if forward, let next { proposed.append(next) }
        else if !forward, !proposed.isEmpty { proposed.removeLast() }
        else { return false }
        markTask?.cancel()
        load(target: PageTarget(cursors: proposed, selectLast: adjacent && !forward, adjacent: adjacent))
        return true
    }

    func retryLoad() {
        load(target: retryTarget)
    }

    func findPublisher(_ source: String) {
        guard panel == nil, !source.isEmpty else { return }
        navigate(.search)
        searchPresented = false
        filters = ReaderFilters(source: LibraryModel.clipped(source, 300))
    }

    var reviewingUpdates: Bool { section == .following && filters.onlyUpdates }

    func showUpdates() {
        guard panel == nil else { return }
        navigate(.following)
        // The alert count covers every followed publisher, even if the
        // current Following view has a date, source or unread filter.
        filters = ReaderFilters(onlyUpdates: true)
    }

    func markUpdateSeen(_ item: ReaderItem) {
        guard !loading, !writing, item.followUpdate else { return }
        change(item, .seen(item.event))
    }

    func openHeadline(_ id: String) {
        guard panel == nil, engine.settings.showMenuExtra, engine.settings.menuHeadlines,
              engine.menuHeadlines.contains(where: { $0.id == id }) else { return }
        markTask?.cancel()
        navigate(.today)
        filters = ReaderFilters()
        resetPaging()
        items = []
        selection = id
        reload()
    }

    func openInbox() {
        // A notification click must never dismiss an editor or another sheet.
        guard panel == nil else { return }
        requestedInbox = true
        if !engine.isRestoring { reload() }
    }

    func showDigest() {
        guard panel == nil, !loading, !items.isEmpty else { return }
        panel = .digest(ReadingDigest(section: section, page: page, items: items))
    }

    func reload(debounce: Bool = false) {
        load(debounce: debounce)
    }

    private func load(debounce: Bool = false, target: PageTarget? = nil, keepPosition: Bool = false) {
        retryTarget = nil
        let proposed = target?.cursors ?? cursors
        loadTask?.cancel()
        locateTask?.cancel()
        locating = false
        request &+= 1
        let token = request
        guard !engine.isRestoring else { return }
        let all = engine.currentIDs
        let query = viewQuery(cursor: proposed.last)
        let journal = engine.stories
        loading = true
        problem = ""
        loadTask = Task { [weak self] in
            do {
                if debounce { try await Task.sleep(for: .milliseconds(220)) }
                try Task.checkCancellation()
                let worker = Task.detached(priority: .userInitiated) {
                    let result = try journal.readerPage(query)
                    try Task.checkCancellation()
                    return (result, try journal.readerCounts(currentIDs: all))
                }
                let (result, totals) = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: { worker.cancel() }
                guard let self, !Task.isCancelled, self.request == token else { return }
                self.loading = false
                // Commit the cursor, rows and selection together only after a successful read.
                if result.items.isEmpty, !proposed.isEmpty {
                    self.load(target: PageTarget(cursors: Array(proposed.dropLast()), selectLast: true, adjacent: false))
                    return
                }
                let index = keepPosition ? self.items.firstIndex(where: { $0.id == self.selection }) ?? 0 : 0
                self.cursors = proposed
                self.page = proposed.count + 1
                self.items = result.items
                self.counts = totals
                self.next = result.next
                if let target {
                    let edge = target.selectLast ? self.items.last?.id : self.items.first?.id
                    let id = target.select.flatMap { wanted in self.items.contains { $0.id == wanted } ? wanted : nil } ?? edge
                    if target.adjacent, let id { self.select(id) }
                    else { self.selection = id }
                } else if !self.items.contains(where: { $0.id == self.selection }) {
                    self.selection = self.items.isEmpty ? nil : self.items[min(index, self.items.count - 1)].id
                }
                if self.requestedInbox {
                    self.requestedInbox = false
                    if self.panel == nil { self.panel = .alerts }
                }
            } catch is CancellationError { return }
            catch {
                guard let self, self.request == token else { return }
                self.requestedInbox = false
                self.loading = false
                if target == nil {
                    self.items = []
                    self.next = nil
                    self.selection = nil
                }
                self.retryTarget = target
                self.problem = StoryStore.advice(for: error, otherwise: "Couldn’t load the library. Check Operations, then retry.")
            }
        }
    }

    /// The current section, filters and sort as a journal query.
    private func viewQuery(cursor: ReaderCursor?) -> ReaderQuery {
        var ids: Set<String>?
        if current {
            var visible = engine.enabledIDs(in: section.desk ?? filters.desk)
            if filters.changesOnly { visible.subtract(engine.carriedIDs) }
            ids = visible
        }
        var query = filters.query(section: section, sort: engine.settings.readerSort, cursor: cursor, ids: ids, now: anchor)
        if filters.unread { query.keep = keptVisible }
        return query
    }

    /// Search text from the toolbar. Typing anywhere opens Search, keeping the text.
    func search(_ text: String) {
        let clipped = text.unicodeScalars.count > 300 ? LibraryModel.clipped(text, 300) : text
        if section != .search {
            guard !clipped.isEmpty else { return }
            navigate(.search)
        }
        if filters.text != clipped { filters.text = clipped }
    }

    /// Cross page boundaries without wrapping at either end of the library.
    @discardableResult
    func selectAdjacent(forward: Bool) -> Bool {
        guard !loading, !items.isEmpty else { return false }
        guard let current = items.firstIndex(where: { $0.id == selection }) else {
            select(items[forward ? 0 : items.count - 1].id)
            return true
        }
        let target = forward ? current + 1 : current - 1
        guard items.indices.contains(target) else {
            return changePage(forward: forward, adjacent: true)
        }
        select(items[target].id)
        return true
    }

    func select(_ id: String?) {
        guard let id, let item = items.first(where: { $0.id == id }) else { return }
        markTask?.cancel()
        // The kept row leaves the Unread list at the next reload, not now,
        // so moving with J or N never shifts the rows under the pointer.
        if id != keptVisible { keptVisible = nil }
        selection = id
        guard engine.settings.markOnSelection, item.unread else { return }
        markTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(750)) } catch { return }
            guard let self, self.selection == id, self.selected?.revision == item.revision,
                  self.engine.settings.markOnSelection, self.selected?.unread == true else { return }
            if self.filters.unread { self.keptVisible = id }
            self.change(item, .read(true))
        }
    }

    /// Run journal writes one at a time. A write requested while another is
    /// running waits its turn instead of being dropped.
    private func enqueue(_ job: @escaping @MainActor () async -> Void) {
        pendingWrites += 1
        writing = true
        let previous = writeChain
        writeChain = Task { [weak self] in
            await previous?.value
            await job()
            guard let self else { return }
            self.pendingWrites -= 1
            if self.pendingWrites == 0 { self.writing = false }
            self.load(keepPosition: true)
        }
    }

    private func write<T: Sendable>(_ operation: @escaping @Sendable (StoryStore) throws -> T,
                                    then: @escaping @MainActor (T) -> Void = { _ in }) {
        let store = engine.stories
        enqueue { [weak self] in
            do {
                let value = try await Task.detached(priority: .userInitiated) { try operation(store) }.value
                then(value)
            }
            catch LibraryFailure.conflict(let detail) { self?.toast(detail) }
            catch { self?.toast(StoryStore.advice(for: error, otherwise: "This change couldn’t be saved. Check storage in Operations.")) }
        }
    }

    func change(_ item: ReaderItem, _ action: ReaderChange) {
        write { db in try db.changeReader(item.id, revision: item.revision, action) }
    }

    var canMarkAll: Bool { !items.isEmpty && !loading && !engine.isRestoring && panel == nil }

    /// Mark every unread story in this view as read: all pages, not just this one.
    func markAllRead() { markRead(from: nil) }

    /// Mark `item` (the selection by default) and every story below it as read.
    func markOlderRead(_ item: ReaderItem? = nil) {
        guard let item = item ?? selected else { return }
        markRead(from: item.cursor)
    }

    private func markRead(from start: ReaderCursor?) {
        guard canMarkAll else { return }
        markTask?.cancel()
        let query = viewQuery(cursor: nil)
        let boundary = counts.latestEvent
        let selection = self.selection
        write({ db in try db.markRead(matching: query, from: start, throughEvent: boundary) }) { [weak self] receipt in
            guard let self else { return }
            guard !receipt.entries.isEmpty else {
                self.toast(start == nil ? "No unread stories here." : "No unread stories from here down.")
                return
            }
            let mark = ReadMark(receipt: receipt, selection: selection)
            self.registerUndo(mark, restoring: true)
            self.offer(mark)
        }
    }

    /// Undo from the banner. Same result as ⌘Z for this change.
    func undoOffered() {
        guard let mark = offered else { return }
        undoManager?.removeAllActions(withTarget: mark)
        apply(mark, read: false)
    }

    /// Register the inverse of the change just made. Called synchronously
    /// inside undo and redo, so the undo manager files it on the right stack.
    private func registerUndo(_ mark: ReadMark, restoring: Bool) {
        guard let undoManager else { return }
        // Tests use a manager without event grouping.
        let group = !undoManager.groupsByEvent && !undoManager.isUndoing && !undoManager.isRedoing
        if group { undoManager.beginUndoGrouping() }
        // The undo manager doesn't retain its target. The handler holds the
        // mark, so it lives exactly as long as this entry on the stack.
        undoManager.registerUndo(withTarget: mark) { [weak self] _ in
            MainActor.assumeIsolated { self?.apply(mark, read: !restoring) }
        }
        if !undoManager.isUndoing && !undoManager.isRedoing {
            undoManager.setActionName(restoring ? "Mark as Read" : "Restore Unread")
        }
        if group { undoManager.endUndoGrouping() }
    }

    /// Restore (read: false) or re-apply (read: true) a bulk change, persisted.
    private func apply(_ mark: ReadMark, read: Bool) {
        markTask?.cancel()
        clearOffer()
        registerUndo(mark, restoring: read)
        let store = engine.stories
        enqueue { [weak self] in
            let receipt = mark.receipt
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try read ? store.redoRead(receipt) : store.undoRead(receipt)
                }.value
                mark.receipt = result
                guard let self else { return }
                if !read, let selection = mark.selection { self.selection = selection }
                let count = ReaderText.quantity(result.entries.count, "story", "stories")
                self.toast(read ? "Marked \(count) read" : "Restored \(count) to unread")
            } catch { self?.toast(StoryStore.advice(for: error, otherwise: "This change couldn’t be saved. Check storage in Operations.")) }
        }
    }

    private func offer(_ mark: ReadMark) {
        offered = mark
        let text = "Marked \(ReaderText.quantity(mark.receipt.entries.count, "story", "stories")) read"
        undoOffer = ReadUndoOffer(text: text)
        AccessibilityNotification.Announcement(text + ". Undo with Command-Z.").post()
        offerTask?.cancel()
        offerTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            self?.clearOffer()
        }
    }

    private func clearOffer() {
        offerTask?.cancel()
        offered = nil
        undoOffer = nil
    }

    /// N: the next unread story in this view, across pages, wrapping to the top.
    func selectNextUnread() {
        guard !loading, !locating, !engine.isRestoring else { return }
        let start = items.firstIndex { $0.id == selection }.map { $0 + 1 } ?? 0
        if let next = items[start...].first(where: \.unread) {
            select(next.id)
            return
        }
        let query = viewQuery(cursor: nil)
        let after = items.last?.cursor
        let current = selection
        let journal = engine.stories
        let token = request
        locating = true
        locateTask?.cancel()
        locateTask = Task { [weak self] in
            let search = Task.detached(priority: .userInitiated) {
                try journal.nextUnread(query, after: after, excluding: current)
                    ?? journal.nextUnread(query, after: nil, excluding: current)
            }
            let outcome: Result<ReaderLocation?, Error> = await withTaskCancellationHandler {
                await search.result
            } onCancel: { search.cancel() }
            guard let self else { return }
            self.locating = false
            guard !Task.isCancelled, self.request == token else { return }
            guard case .success(let location) = outcome else {
                if case .failure(let error) = outcome, !(error is CancellationError) {
                    self.toast(StoryStore.advice(for: error, otherwise: "Couldn’t look for unread stories. Check storage in Operations."))
                }
                return
            }
            guard let found = location else {
                self.toast(self.selected?.unread == true ? "No other unread stories here." : "No unread stories here.")
                return
            }
            if found.pages == self.cursors, self.items.contains(where: { $0.id == found.id }) {
                self.select(found.id)
            } else {
                self.markTask?.cancel()
                self.load(target: PageTarget(cursors: found.pages, selectLast: false, adjacent: true, select: found.id))
            }
        }
    }

    func bookmark(_ item: ReaderItem) {
        write { db in
            _ = try db.saveEditorial(item.id, change: [
                "expected_revision": item.revision, "expected_editorial_version": item.editorialVersion,
                "bookmarked": !item.saved
            ])
        }
    }

    func copyLink(_ item: ReaderItem) {
        guard let url = item.link else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
        toast("Link copied")
    }

    func review(_ agent: AgentKind, item: ReaderItem? = nil) {
        guard panel == nil, engine.canHandoff(agent),
              let choice = ReaderHandoff(stories: items, agent: agent, engine: engine, selection: item?.id)
        else { return }
        panel = .handoff(choice)
    }

    func send(_ review: ReaderHandoff, selected: Set<String>) {
        guard case .handoff(let current) = panel, current.id == review.id,
              engine.canHandoff(review.agent), review.prompt(selected) != nil else { return }
        panel = nil
        Task {
            let received = await engine.deliver(review, selected: selected)
            if received && panel == nil { panel = .reply }
            else { toast(engine.status) }
        }
    }

    func toast(_ text: String) {
        message = text
        // The note disappears after a few seconds; VoiceOver hears it either way.
        AccessibilityNotification.Announcement(text).post()
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            self?.message = ""
        }
    }
}
