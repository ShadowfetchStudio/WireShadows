import AppKit
import SwiftUI

/// Local help can be opened before a profile exists. It never touches an
/// engine, the journal, a feed address or any agent endpoint.
enum GuideTopic: String, Identifiable, CaseIterable {
    case start = "Getting Started"
    case reading = "Reading"
    case feeds = "Sources"
    case research = "Research"
    case backups = "Backups"
    case privacy = "Privacy"
    case agents = "Integrations"
    case keys = "Keyboard"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .start: "newspaper"
        case .reading: "book"
        case .feeds: "dot.radiowaves.left.and.right"
        case .research: "books.vertical"
        case .backups: "externaldrive"
        case .privacy: "hand.raised"
        case .agents: "cable.connector"
        case .keys: "keyboard"
        }
    }

    var sections: [(String, String)] {
        switch self {
        case .start:
            [
                ("Bring your research along", "If you used Agent News Bot, quit it and pause its consumers. On first launch, choose Back Up Agent News Bot or Import Backup. Import needs a new WireShadows folder. Your original library stays in place."),
                ("Choose your desks", "Select the subjects you want. Start Reading creates a separate library on this Mac. Change your choices at any time in Settings → Desks."),
                ("Refresh when you want", "Press ⌘R to check enabled sources. Settings → General controls the schedule, lookback window, city and stock symbols. Turn off automatic refresh to stay offline. Quitting stops scheduled checks."),
                ("Understand the feed", "Today shows the current batch. Some stories may be carried over from a previous check. Open the status control at the bottom of the list or choose Operations to inspect gaps.")
            ]
        case .reading:
            [
                ("Read a source", "Choose a headline, then use Story to read its attributed excerpt. Open Original visits the publisher in your browser. Use Reading Options in the toolbar for typeface, text size and compact rows. Settings → Reading also controls ordering and automatic read marks."),
                ("Catch up quickly", "Press N for the next unread story, M to mark read or unread, S to save and O to open the original. Single keys never act while you type. Mark All as Read (⌘K) covers every page of the current view and filters. Mark Older Than This (⌥⌘K) covers the selected story and those below it. Undo either with ⌘Z or the Undo button."),
                ("Save or follow", "Save adds a research bookmark. Follow tracks updates even after an item leaves Today. Use ⇧⌘2 to review all followed updates in Timeline. Mark Seen (⇧⌘M) acknowledges the displayed story through its current revision. Your read mark stays separate."),
                ("Compare and track changes", "Reports places two accounts side by side when there’s room. Use the selectors to compare other reports. Similar wording may come from a shared wire service. Timeline shows retained revisions."),
                ("Search offline", "Press ⌘F and type in the toolbar search field to find a headline, excerpt or publisher across your library. Narrow results by source, desk, date and reading state. Clear All resets filters.")
            ]
        case .feeds:
            [
                ("Control requests", "Sources lists every connection by desk. Disable one to stop future requests. Muting a publisher hides groups whose sources are all muted and keeps checks running."),
                ("Add a public feed", "Use Add Feed for RSS or Atom. Choose an HTTPS feed with no private token and preview it before saving. Use a final feed address because custom feeds do not follow redirects."),
                ("Move a feed list", "Choose Feed Lists to import or export OPML. Review the URLs, verify the desk selection and add the sources paused. Enable them individually when ready. The limit is 50 custom feeds."),
                ("Check an unavailable source", "Test Source contacts one provider and updates its status. It adds no stories. Check the retry time before trying again. See Operations for the last fetch and storage limits.")
            ]
        case .research:
            [
                ("Make a reading digest", "Filter a page in Today, Saved, Following or Search, then open Reading Digest. Pick the number of stories and optionally include source excerpts. Preview before saving text or copying. No agent is involved."),
                ("Edit the current revision", "Press ⇧⌘E to open notes, the brief, revision history and draft tools. Review each source. Approval records your own editorial decision. Evidence changes can require renewed review."),
                ("Watch a search", "In Research Library, choose filters, give them a name and select Watch for changes. Alerts shows future matches. Marking an alert seen does not approve a draft or acknowledge an agent event."),
                ("Check the menu bar", "Settings → General can show five headlines from Today in the WireShadows menu. The menu uses the list order and publisher mutes. Choose one to reopen Today with its filters cleared. Research searches stay out of the menu."),
                ("Choose local notifications", "In Settings → Alerts, opt in to counts of future matches and followed story changes. Quiet hours use local time. WireShadows checks for outstanding changes on the next library update outside those hours. No message contains headlines or watch names."),
                ("Repair a group", "In Reports choose Repair Grouping. Review the source links and explain a merge or split before applying it. Include merged history in Research Library to see retired notes and drafts."),
                ("Export carefully", "Export packages can contain private notes and source evidence. Keep the original links. Check publisher terms before sharing or republishing material.")
            ]
        case .backups:
            [
                ("Save research now", "Choose File → Back Up Research. WireShadows creates and verifies a new folder using SQLite snapshots. Keep the entire folder private. It is unencrypted."),
                ("Include settings and exports", "For a full application backup, quit the app and stop other writers. Follow the application backup guide below. Backup and maintenance require Python 3.10 or newer with SQLite."),
                ("Restore separately", "Import a trusted backup before creating a new library. Check the counts, settings and snapshot root. The new bridge token and consumer generations require reconciliation. Custom feeds start paused."),
                ("Recover after an interruption", "Keep incomplete folders separate. Never remove a marker to force a restore. Check available space and retry in a new folder. Keep the source library and verified archive."),
                ("Recover a damaged library", "If WireShadows reports a damaged library file, it stops saving changes to it. Quit, copy the whole library folder somewhere private, then move the original aside. Relaunch, choose Import Backup and select your newest verified backup. See Storage limits below for details.")
            ]
        case .privacy:
            [
                ("Local by default", "Your journal, search index and reading state live on this Mac. WireShadows has no accounts, analytics or sync service. Settings → Privacy & Storage shows the library and lets you clear read marks."),
                ("Know what leaves the Mac", "Refreshing and testing contact enabled or selected sources. Weather uses your city and coordinates. Markets uses your symbols. Opening a link, sharing, exporting or sending to an agent is a separate action."),
                ("Protect local files", "Backups, saved searches, draft notes and cache entries may be sensitive. Keep them private. Store optional provider keys in the Credentials pane and never paste them into feed URLs.")
            ]
        case .agents:
            [
                ("Choose integrations", "Use Settings → Advanced to enable optional Hermes or OpenClaw discovery, the loopback API or World Monitor. Direct feeds work without these services. Model tests can incur provider charges."),
                ("Review a handoff", "In the Reader menu, choose a single story or several from this page. Check the recipient, sources and exact message before sending. An agent may use remote services and its own tools."),
                ("Protect the bridge", "The loopback token grants access to private research and supported writes. Only enable the bridge for clients you trust. Pause workers and reconcile checkpoints before migrating or rotating credentials.")
            ]
        case .keys:
            [
                ("Refresh", "⌘R"), ("Search", "⌘F"), ("Today", "⌘1"), ("Following", "⌘2"), ("Saved", "⌘3"),
                ("Search section", "⌘4"), ("First five desks", "⌘5 … ⌘9"),
                ("Next story, previous story or next unread", "J  K  N"),
                ("Page through a story", "Space  ⇧Space"),
                ("Move through the focused list", "↑  ↓"), ("Open original", "O  ⌘O"), ("Save or remove", "S  ⌘S"),
                ("Bigger, smaller or actual size text", "⌘+  ⌘−  ⌘0"), ("Show or hide the inspector", "⌃⌘I"),
                ("Mark read or unread", "M  ⇧⌘U"), ("Mark all in this view as read", "⌘K"),
                ("Mark the selected story and older as read", "⌥⌘K"), ("Undo marking", "⌘Z"),
                ("Follow or unfollow", "⇧⌘L"), ("Research Library", "⌘L"),
                ("Reading Digest", "⇧⌘D"), ("Edit Story and Drafts", "⇧⌘E"),
                ("Copy X draft", "⇧⌘C"), ("Review Hermes handoff", "⇧⌘H"),
                ("Settings", "⌘,"), ("Reopen WireShadows", "⌘N"), ("Help", "⌘/")
            ]
        }
    }

    var references: [(String, String)] {
        switch self {
        case .start: [("Move from Agent News Bot", "APPLICATION_RECOVERY")]
        case .reading: [("Research Library", "RESEARCH_LIBRARY")]
        case .feeds: [("Source health", "SOURCE_HEALTH"), ("Source inventory", "DATA_RIGHTS")]
        case .research: [("Editorial workflow", "RESEARCH_LIBRARY"), ("Saved searches", "SAVED_SEARCH_ALERTS")]
        case .backups: [("Application backup", "APPLICATION_RECOVERY"), ("Research backup", "RESEARCH_RECOVERY"),
                        ("Retention", "HISTORY_RETENTION"), ("Storage limits", "OPERATIONS")]
        case .privacy: [("Privacy details", "PRIVACY"), ("Sources and rights", "DATA_RIGHTS")]
        case .agents: [("Agent handoffs", "AGENT_HANDOFF"), ("API v1", "API_CONTRACT"),
                       ("Consumer recovery", "CONSUMER_RECOVERY")]
        case .keys: []
        }
    }

    func matches(_ text: String) -> Bool {
        text.isEmpty || rawValue.localizedCaseInsensitiveContains(text) ||
        sections.contains { ($0 + " " + $1).localizedCaseInsensitiveContains(text) }
    }
}

struct GuideView: View {
    @State private var selection: GuideTopic? = .start
    @State private var search = ""
    @FocusState private var focusSearch: Bool

    var body: some View {
        let matches = GuideTopic.allCases.filter { $0.matches(search) }
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                TextField("Find a topic", text: $search)
                    .focused($focusSearch).textFieldStyle(.roundedBorder).padding(12)
                List(matches, selection: $selection) { topic in
                    Label(topic.rawValue, systemImage: topic.symbol).tag(topic)
                }.listStyle(.sidebar)
                Text("WireShadows \(APIContract.appVersion)").font(.callout).foregroundStyle(Theme.textMed).padding(16)
            }.frame(width: 193)
            Divider()
            Group {
                if let current = matches.first(where: { $0 == selection }) ?? matches.first {
                    GuideDetail(topic: current).id(current)
                } else {
                    ContentUnavailableView.search(text: search)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .textBackgroundColor))
        }
        .frame(minWidth: 700, minHeight: 460)
        .onAppear { focusSearch = true }
        .onChange(of: search) {
            if !matches.contains(where: { $0 == selection }) { selection = matches.first }
        }
    }
}

struct GuideDetail: View {
    let topic: GuideTopic

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 21) {
                HStack {
                    Image(systemName: topic.symbol).foregroundStyle(Color.accentColor)
                    Text(topic.rawValue).accessibilityAddTraits(.isHeader)
                }.font(.system(size: 27, weight: .bold, design: .serif))
                ForEach(topic.sections, id: \.0) { title, detail in
                    if topic == .keys {
                        HStack {
                            Text(title)
                            Spacer()
                            Text(detail).font(.system(.body, design: .monospaced).weight(.medium))
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(title).font(.headline)
                            Text(detail).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if !topic.references.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Local reference files").font(.headline)
                        ForEach(topic.references, id: \.1) { label, resource in
                            Button {
                                if let url = Bundle.main.url(forResource: resource, withExtension: "md"),
                                   !NSWorkspace.shared.open(url) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                            } label: {
                                Label(label, systemImage: "doc.text")
                            }.buttonStyle(.link)
                        }
                    }
                }
            }
            .textSelection(.enabled).frame(maxWidth: 630, alignment: .leading)
            .padding(28).frame(maxWidth: .infinity)
        }
    }
}
