import SwiftUI

private struct StorySection: Identifiable {
    let id: String
    let label: String
    var rows: [ReaderItem]

    static func make(_ items: [ReaderItem], sort: ReaderSort) -> [Self] {
        var result: [Self] = []
        let calendar = Calendar.current
        for item in items {
            let label: String
            switch sort {
            case .latest:
                if calendar.isDateInToday(item.time) { label = "Today" }
                else if calendar.isDateInYesterday(item.time) { label = "Yesterday" }
                else { label = item.time.formatted(.dateTime.weekday(.wide).month(.abbreviated).day().year()) }
            case .source: label = item.article.source
            case .desk: label = item.article.desk.title
            }
            if result.last?.label != label { result.append(Self(id: "section-" + item.id, label: label, rows: [])) }
            result[result.count - 1].rows.append(item)
        }
        return result
    }
}

struct ReaderListView: View {
    @ObservedObject var reader: ReaderModel
    @ObservedObject var engine: NewsEngine
    @ObservedObject private var settings = SettingsStore.shared
    @State private var showFilters = false
    @State private var showStatus = false

    private var hasSources: Bool {
        if settings.worldMonitorEnabled { return true }
        return settings.sources.contains {
            settings.enabledDesks.contains($0.desk) && !settings.disabledSourceIDs.contains($0.id) &&
              (reader.section.desk == nil || reader.section.desk == $0.desk)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if !engine.snapshotError.isEmpty {
                warning(engine.snapshotError, button: "Retry Save") { Task { await engine.retrySnapshotSave() } }
            }
            if !reader.problem.isEmpty {
                warning(reader.problem, button: "Retry") { reader.retryLoad() }
            }
            if reader.section == .saved && reader.counts.historicalSaved > 0 {
                Button { reader.panel = .savedHistory } label: {
                    Label("Include merged bookmarks (\(reader.counts.historicalSaved)) in Library",
                          systemImage: "books.vertical")
                }
                .buttonStyle(.link).font(.callout).padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if reader.current && engine.coverageState == "unavailable" {
                warning("Sources unavailable. " + lastUsable, button: "Retry") {
                    Task { await engine.fetchFresh() }
                }
            } else if reader.current && !hasSources {
                warning("No sources enabled for this feed.", button: "Sources…") { reader.panel = .sources }
            }
            if let offer = reader.undoOffer { undoBanner(offer) }
            if !reader.message.isEmpty {
                Text(reader.message).font(.callout).padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading).background(Color.accentColor.opacity(0.1))
            }
            if reader.items.isEmpty {
                empty.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                stories
            }
            Divider()
            footer
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .onChange(of: reader.filters.currentOnly) {
            if !reader.current && reader.filters.changesOnly { reader.filters.changesOnly = false }
        }
    }

    private func undoBanner(_ offer: ReadUndoOffer) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle").foregroundStyle(Color.accentColor).accessibilityHidden(true)
            Text(offer.text).font(.callout)
            Spacer(minLength: 4)
            Button("Undo") { reader.undoOffered() }
                .controlSize(.small).disabled(reader.writing)
                .help("Restore the previous unread stories (⌘Z)")
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(Color.accentColor.opacity(0.1))
    }

    private var lastUsable: String {
        guard let date = engine.lastUsable else { return "Try again or check Sources." }
        return "Last usable check \(date.formatted(date: .abbreviated, time: .shortened))."
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .center, spacing: 9) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(reader.section.title).font(.title.bold())
                        .lineLimit(1).minimumScaleFactor(0.85).accessibilityAddTraits(.isHeader)
                    Text(subtitle).font(.callout).foregroundStyle(Theme.textMed).lineLimit(1)
                }
                Spacer()
                if engine.working || reader.loading {
                    ProgressView().controlSize(.small)
                        .accessibilityLabel(engine.isFetching ? "Refreshing sources" : "Loading stories")
                }
                let canMark = reader.canMarkAll && !reader.writing
                Button { reader.markAllRead() } label: {
                    // A hierarchical secondary style looked disabled beside Filters.
                    Label("Mark All as Read", systemImage: "checkmark.circle")
                        .labelStyle(.iconOnly).font(.title3)
                        .foregroundStyle(canMark ? Color.secondary : Color(nsColor: .tertiaryLabelColor))
                }
                .buttonStyle(.borderless).frame(width: 28, height: 28)
                .disabled(!canMark)
                .help("Mark every story in this view as read (⌘K). Undo with ⌘Z.")
                Button { showFilters.toggle() } label: {
                    Label("Filters", systemImage: reader.filters.active ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                        .labelStyle(.iconOnly).font(.title3).foregroundStyle(reader.filters.active ? Color.accentColor : .secondary)
                }
                .buttonStyle(.borderless).frame(width: 28, height: 28).help("Filter stories")
                .popover(isPresented: $showFilters) { filters }
            }
            if reader.section == .search {
                Picker("Search scope", selection: $reader.filters.currentOnly) {
                    Text("All Retained").tag(false)
                    Text("Current Feed").tag(true)
                }.labelsHidden().pickerStyle(.segmented)
            }
            HStack(spacing: 7) {
                filterToggle("Unread", "circle.fill", $reader.filters.unread)
                if reader.section == .following {
                    filterToggle("Updates", "bell", $reader.filters.onlyUpdates)
                } else if reader.section != .saved {
                    filterToggle("Saved", "bookmark", $reader.filters.saved)
                }
                Spacer(minLength: 0)
                Menu {
                    Toggle("Compact List", isOn: $settings.compactList)
                    Divider()
                    Picker("Sort by", selection: $settings.readerSort) {
                        ForEach(ReaderSort.allCases) { Text($0.rawValue).tag($0) }
                    }
                } label: {
                    Label(settings.readerSort.rawValue, systemImage: "arrow.up.arrow.down")
                }
                .menuStyle(.borderlessButton).fixedSize().font(.callout)
                .accessibilityLabel("Sort stories: \(settings.readerSort.rawValue)")
                .help("Sort order and list density")
            }
            let refinements = reader.filters.refinements
            if !refinements.isEmpty {
                let summary = refinements.joined(separator: " · ")
                HStack(spacing: 8) {
                    Label { Text(verbatim: summary).lineLimit(1) } icon: {
                        Image(systemName: "line.3.horizontal.decrease.circle.fill").foregroundStyle(Color.accentColor)
                    }
                    .help(summary)
                    Spacer(minLength: 2)
                    Button("Clear") { reader.filters.clearRefinements() }
                        .accessibilityLabel("Clear advanced filters")
                        .help("Keep the search text, scope and quick filters")
                }.font(.callout).padding(.horizontal, 9).padding(.vertical, 6)
                    .background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
            }
        }.padding(.horizontal, 16).padding(.vertical, 15)
    }

    private var subtitle: String {
        if engine.isFetching { return "Refreshing sources…" }
        if reader.section == .saved { return ReaderText.quantity(reader.counts.saved, "bookmarked story", "bookmarked stories") }
        if reader.section == .following { return "\(reader.counts.followed) followed · \(ReaderText.quantity(reader.counts.updates, "update"))" }
        if reader.section == .search { return reader.current ? "Current feed on this Mac" : "Retained library on this Mac" }
        return Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day())
    }

    private func filterToggle(_ label: String, _ symbol: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) {
            HStack(spacing: 5) {
                Image(systemName: value.wrappedValue ? "checkmark" : symbol).imageScale(symbol == "circle.fill" && !value.wrappedValue ? .small : .medium)
                    .font(symbol == "circle.fill" ? .caption2 : .caption).accessibilityHidden(true)
                Text(label)
            }
        }.toggleStyle(.button).controlSize(.regular).font(.callout)
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Filter stories").font(.headline)
                Spacer()
                Button("Clear All") { reader.filters = ReaderFilters() }.disabled(!reader.filters.active)
            }
            if reader.section.desk == nil {
                Picker("Desk", selection: $reader.filters.desk) {
                    Text("All desks").tag(Optional<Desk>.none)
                    ForEach(Desk.allCases) { Text($0.title).tag(Optional($0)) }
                }
            }
            TextField("Source name", text: $reader.filters.source)
                .textFieldStyle(.roundedBorder)
                .onChange(of: reader.filters.source) {
                    if reader.filters.source.unicodeScalars.count > 300 {
                        reader.filters.source = LibraryModel.clipped(reader.filters.source, 300)
                    }
                }
            Picker("Period", selection: $reader.filters.range) {
                ForEach(ReaderFilters.Range.allCases) { Text($0.rawValue).tag($0) }
            }
            if reader.filters.range == .custom {
                DatePicker("From", selection: $reader.filters.start, in: ...reader.filters.end, displayedComponents: .date)
                DatePicker("Through", selection: $reader.filters.end, in: reader.filters.start..., displayedComponents: .date)
            }
            if reader.section != .following { Toggle("Following only", isOn: $reader.filters.following) }
            if reader.current {
                Toggle("New or updated on the last refresh", isOn: $reader.filters.changesOnly)
            }
            if reader.section != .following && reader.section != .saved {
                Toggle("Include muted sources", isOn: $reader.filters.includeMuted)
            }
            Text("Dates use publication time, or first observation if unknown. Revisions use the later update time.")
                .font(.callout).foregroundStyle(Theme.textMed).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Done") { showFilters = false }.keyboardShortcut(.defaultAction)
            }
        }.padding(17).frame(width: 300)
    }

    private var stories: some View {
        let groups = StorySection.make(reader.items, sort: settings.readerSort)
        return ScrollViewReader { proxy in
            List(selection: Binding<String?>(get: { reader.selection }, set: { reader.select($0) })) {
                ForEach(groups) { group in
                    Section {
                        ForEach(group.rows) { item in
                            ReaderRow(item: item, compact: settings.compactList, freshness: freshness(of: item))
                                .tag(item.id)
                                .listRowInsets(EdgeInsets(top: 3, leading: 10, bottom: 3, trailing: 10))
                                .contextMenu { ReaderActions(reader: reader, item: item) }
                        }
                    } header: {
                        if groups.count > 1 || group.label != reader.section.title {
                            Text(verbatim: group.label).font(.caption.bold())
                        }
                    }
                }
            }
            .listStyle(.inset)
            .onChange(of: reader.selection, initial: true) {
                if let id = reader.selection { proxy.scrollTo(id) }
            }
            .onChange(of: reader.page) {
                if let id = reader.selection {
                    proxy.scrollTo(id, anchor: id == reader.items.last?.id ? .bottom : .top)
                }
            }
            .onChange(of: reader.items.first?.id) {
                if reader.selection == reader.items.first?.id, let id = reader.selection { proxy.scrollTo(id, anchor: .top) }
            }
        }
    }

    private func freshness(of item: ReaderItem) -> String? {
        guard reader.current else {
            return engine.currentIDs.contains(item.id) ? nil : "Retained"
        }
        if engine.coverageState == "stale" || engine.coverageState == "unavailable" { return nil }
        if engine.carriedIDs.contains(item.id) { return "Carried" }
        switch item.change {
        case "new": return "New"
        case "updated", "corrected", "enriched": return item.change.capitalized
        default: return nil
        }
    }

    @ViewBuilder private var empty: some View {
        if reader.current && engine.isFetching, let progress = engine.fetchProgress {
            VStack(spacing: 12) {
                ProgressView(value: progress.fraction) {
                    Text(engine.lastChecked == nil ? "Getting your first stories…" : "Checking sources…")
                } currentValueLabel: {
                    Text("\(progress.done) of \(ReaderText.quantity(progress.total, "desk"))").monospacedDigit()
                }
                .frame(maxWidth: 260)
                Text("Stories appear as soon as the check finishes.").font(.callout).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, maxHeight: .infinity).padding()
        } else if reader.loading || engine.isRestoring || (reader.current && engine.isFetching) {
            VStack(spacing: 12) {
                ProgressView().controlSize(.small)
                Text(engine.isFetching ? "Checking sources…" : "Opening the library…")
                    .foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !reader.problem.isEmpty {
            ContentUnavailableView("Library unavailable", systemImage: "externaldrive.badge.exclamationmark",
                                   description: Text("The current results couldn’t be read. Retry when storage is available."))
        } else if reader.reviewingUpdates && reader.counts.updates == 0 {
            ContentUnavailableView {
                Label(reader.counts.followed == 0 ? "No followed stories" : "All caught up", systemImage: "star")
            } description: {
                Text(reader.counts.followed == 0 ? "Use Follow on a story to track future revisions." :
                    "No new revisions to review.")
            } actions: {
                if reader.counts.followed == 0 {
                    Button("Browse Today") { reader.navigate(.today) }
                } else {
                    Button("Show All Followed Stories") { reader.filters = ReaderFilters() }
                }
            }
        } else if reader.filters.active {
            ContentUnavailableView {
                Label("No matching stories", systemImage: "magnifyingglass")
            } description: { Text("Try a shorter search or broaden the filters.") }
              actions: {
                  if !reader.filters.refinements.isEmpty && !reader.filters.text.isEmpty {
                      Button("Keep Only Text") { reader.filters = ReaderFilters(text: reader.filters.text) }
                          .help("Search all retained stories with the same text")
                  }
                  Button("Clear All Filters") { reader.filters = ReaderFilters() }
              }
        } else if reader.current {
            ContentUnavailableView {
                Label("No recent stories", systemImage: "newspaper")
            } description: {
                Text("Refresh the current desks or search your retained library for older reports.")
            } actions: {
                if hasSources {
                    Button("Refresh") { Task { await engine.fetchFresh() } }.buttonStyle(.borderedProminent).disabled(engine.working)
                } else {
                    Button("Manage Sources…") { reader.panel = .sources }.buttonStyle(.borderedProminent)
                }
                Button("Search Library") { reader.navigate(.search) }
            }
        } else {
            ContentUnavailableView(emptyTitle, systemImage: reader.section.symbol, description: Text(emptyExplanation))
        }
    }

    private var emptyTitle: String {
        switch reader.section {
        case .following: "No followed stories"
        case .saved: "No saved stories"
        default: "Your library is empty"
        }
    }

    private var emptyExplanation: String {
        switch reader.section {
        case .following: "Follow a story to track new revisions in one place."
        case .saved: "Use the bookmark button or ⌘S to save a story for later."
        default: "Refresh a desk to start your local research history."
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button { showStatus.toggle() } label: {
                HStack(spacing: 5) {
                    Image(systemName: engine.coverageState == "success" ? "checkmark.circle" : "info.circle")
                        .accessibilityHidden(true)
                    Text(coverageLabel).lineLimit(1)
                }
            }.buttonStyle(.plain).help(engine.status)
            .accessibilityHint("Show source coverage details")
            .popover(isPresented: $showStatus) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Source coverage").font(.headline)
                    Text(engine.status).fixedSize(horizontal: false, vertical: true)
                    if let date = engine.lastChecked { Text("Last check · \(date.formatted())") }
                    if let date = engine.lastUsable { Text("Last usable result · \(date.formatted())") }
                    Button("Open Operations…") { showStatus = false; reader.panel = .operations }
                }.padding(16).frame(width: 300)
            }
            Spacer(minLength: 0)
            if reader.page > 1 || reader.next != nil {
                Button { reader.changePage(forward: false) } label: { Image(systemName: "chevron.left") }
                    .disabled(reader.loading || reader.page == 1).accessibilityLabel("Previous page")
                Text("Page \(reader.page)").monospacedDigit()
                Button { reader.changePage(forward: true) } label: { Image(systemName: "chevron.right") }
                    .disabled(reader.loading || reader.next == nil).accessibilityLabel("Next page")
            } else {
                Text("\(reader.items.count) shown").monospacedDigit()
            }
        }.font(.callout).foregroundStyle(Theme.textMed).controlSize(.small)
            .padding(.horizontal, 14).frame(height: 34)
    }

    private var coverageLabel: String {
        let label: String
        switch engine.coverageState {
        case "success": label = "Checked"
        case "partial": label = "Partial coverage"
        case "stale": label = "Cached"
        case "unavailable": label = "Unavailable"
        default: return "Source status"
        }
        guard let date = engine.lastChecked else { return label }
        return label + " · " + date.formatted(date: Calendar.current.isDateInToday(date) ? .omitted : .abbreviated, time: .shortened)
    }

    private func warning(_ text: String, button: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange).accessibilityHidden(true)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(button, action: action).disabled(engine.working).controlSize(.small)
        }.padding(10).background(Color.orange.opacity(0.1))
    }
}

private struct ReaderRow: View {
    let item: ReaderItem
    let compact: Bool
    let freshness: String?
    @Environment(\.backgroundProminence) private var prominence

    @Environment(\.colorSchemeContrast) private var contrast
    private var detailColor: Color {
        prominence == .increased || contrast == .increased ? .primary : Theme.textMed
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Circle().fill(item.unread ? (prominence == .increased ? Color.primary : .accentColor) : .clear)
                .frame(width: 7, height: 7).padding(.top, 5)
                .accessibilityLabel(item.unread ? "Unread" : "Read")
            VStack(alignment: .leading, spacing: compact ? 3 : 6) {
                HStack(spacing: 6) {
                    Text(verbatim: item.article.source).font(.callout.weight(.medium)).lineLimit(1)
                    if item.saved { Image(systemName: "bookmark.fill").accessibilityLabel("Saved") }
                    if item.following { Image(systemName: "star.fill").accessibilityLabel("Following") }
                    Spacer(minLength: 1)
                    TimelineView(.periodic(from: .now, by: 60)) { _ in
                        Text(DateStamp.age(item.time)).monospacedDigit().fixedSize()
                    }
                        .help(item.time.formatted(date: .complete, time: .standard))
                        .accessibilityLabel(item.time.formatted(date: .abbreviated, time: .shortened))
                }.font(.callout).foregroundStyle(detailColor)
                Text(verbatim: item.article.title)
                    .font(.system(size: 14, weight: item.unread ? .semibold : .regular))
                    .lineSpacing(1)
                    .lineLimit(3).fixedSize(horizontal: false, vertical: true)
                if !compact && !item.article.summary.isEmpty && item.article.summary != item.article.title {
                    Text(verbatim: item.article.summary).font(.callout).lineLimit(2)
                        .foregroundStyle(detailColor).fixedSize(horizontal: false, vertical: true)
                }
                if item.updatedSinceRead || item.reportCount > 1 || freshness != nil || item.followUpdate || item.revision > 1 {
                    HStack(spacing: 8) {
                        if item.updatedSinceRead { Text("Updated since read").fontWeight(.medium) }
                        else if item.followUpdate { Text("New revision").fontWeight(.medium) }
                        else if item.revision > 1 { Text("Revision \(item.revision)") }
                        if item.reportCount > 1 { Label("\(item.reportCount) reports", systemImage: "square.stack") }
                        if let freshness { Text(freshness) }
                    }.font(.callout).lineLimit(1).foregroundStyle(detailColor)
                }
            }
        }
        .padding(.vertical, compact ? 6 : 11).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
