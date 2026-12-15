import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct FeedListMenu: View {
    @ObservedObject private var settings = SettingsStore.shared
    @State private var list: FeedList?
    @State private var working = false
    @State private var problem = ""
    let select: (String) -> Void

    var body: some View {
        Menu {
            Button("Import OPML…") { read() }
                .disabled(settings.customFeeds.count == CustomFeed.maximum)
            Button("Export Custom Feeds…") { write() }.disabled(settings.customFeeds.isEmpty)
        } label: {
            Label(working ? "Reading…" : "Feed Lists", systemImage: "tray.full")
        }
        .fixedSize().disabled(working)
        .sheet(item: $list) { value in
            FeedListReview(list: value, remaining: CustomFeed.maximum - settings.customFeeds.count) { feeds in
                try settings.importPaused(feeds)
                if let first = feeds.first { select(first.id) }
            }
        }
        .alert("Feed list unavailable", isPresented: Binding(
            get: { !problem.isEmpty }, set: { if !$0 { problem = "" } })) {
            Button("OK") { problem = "" }
        } message: { Text(verbatim: problem) }
    }

    private func read() {
        let panel = NSOpenPanel()
        panel.title = "Choose an OPML feed list"
        panel.message = "Review feeds before adding them. No connections will be made."
        panel.allowedContentTypes = [UTType(filenameExtension: "opml") ?? .xml, .xml]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = false
        panel.prompt = "Review"
        guard panel.runModal() == .OK, let file = panel.url else { return }
        let current = settings.customFeeds
        working = true
        Task {
            defer { working = false }
            do {
                list = try await Task.detached(priority: .userInitiated) {
                    try FeedList.read(file, excluding: current)
                }.value
            } catch { problem = error.localizedDescription }
        }
    }

    private func write() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "WireShadows Feeds.opml"
        panel.allowedContentTypes = [UTType(filenameExtension: "opml") ?? .xml]
        panel.message = "Save names, desks and URLs for \(ReaderText.quantity(settings.customFeeds.count, "custom feed")). Paused feeds are included. Choose a new file name."
        guard panel.runModal() == .OK, let file = panel.url else { return }
        let feeds = settings.customFeeds
        working = true
        Task {
            defer { working = false }
            do {
                try await Task.detached(priority: .userInitiated) { try FeedList.save(feeds, to: file) }.value
                NSWorkspace.shared.activateFileViewerSelecting([file])
            } catch { problem = error.localizedDescription }
        }
    }
}

struct FeedListReview: View {
    let list: FeedList
    let remaining: Int
    let apply: ([CustomFeed]) throws -> Void
    @State private var selection: Set<String>
    @State private var desks: [String: Desk] = [:]
    @State private var problem = ""
    @Environment(\.dismiss) private var dismiss

    init(list: FeedList, remaining: Int, apply: @escaping ([CustomFeed]) throws -> Void) {
        self.list = list
        self.remaining = max(0, remaining)
        self.apply = apply
        _selection = State(initialValue: Set(list.feeds.prefix(max(0, remaining)).map(\.url)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Review imported feeds", systemImage: "tray.and.arrow.down")
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text("All imported feeds start paused. Check the addresses, choose desks and enable feeds individually in Sources.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("\(list.feeds.count) available · \(list.duplicates) \(list.duplicates == 1 ? "duplicate" : "duplicates") · \(list.invalid) invalid")
                    .font(.callout)
                Spacer()
                Button("Select First \(min(remaining, list.feeds.count))") {
                    selection = Set(list.feeds.prefix(remaining).map(\.url))
                }.disabled(list.feeds.isEmpty)
                Button("Clear") { selection.removeAll() }.disabled(selection.isEmpty)
            }
            if list.feeds.isEmpty {
                ContentUnavailableView("No new feeds", systemImage: "tray",
                    description: Text("Choose a list containing public HTTPS RSS or Atom addresses you haven’t already added."))
            } else {
                List(list.feeds, id: \.url) { feed in
                    HStack(alignment: .center, spacing: 12) {
                        Toggle(isOn: Binding(get: { selection.contains(feed.url) }, set: { checked in
                            if checked { selection.insert(feed.url) } else { selection.remove(feed.url) }
                        })) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: feed.label).font(.headline)
                                Text(verbatim: feed.url).font(.callout).lineLimit(2)
                                    .foregroundStyle(.secondary).help(feed.url).textSelection(.enabled)
                            }
                        }
                        .toggleStyle(.checkbox)
                        .disabled(!selection.contains(feed.url) && selection.count >= remaining)
                        Spacer()
                        Picker("Desk for \(feed.label)", selection: Binding(
                            get: { desks[feed.url] ?? feed.desk }, set: { desks[feed.url] = $0 })) {
                            ForEach(CustomFeed.desks) { Text($0.title).tag($0) }
                        }.labelsHidden().frame(width: 145).disabled(!selection.contains(feed.url))
                    }.padding(.vertical, 4)
                }.listStyle(.bordered)
            }
            if !problem.isEmpty { Text(verbatim: problem).foregroundStyle(.orange) }
            HStack {
                Text("\(selection.count) selected · \(remaining) \(remaining == 1 ? "space" : "spaces") available").foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add Paused Feeds") { save() }.buttonStyle(.borderedProminent)
                    .disabled(selection.isEmpty || selection.count > remaining)
            }
        }.padding(22).frame(width: 680, height: 482)
    }

    private func save() {
        do {
            let chosen = try list.feeds.filter { selection.contains($0.url) }.map {
                try CustomFeed(label: $0.label, url: $0.url, desk: desks[$0.url] ?? $0.desk)
            }
            try apply(chosen)
            dismiss()
        } catch { problem = error.localizedDescription }
    }
}
