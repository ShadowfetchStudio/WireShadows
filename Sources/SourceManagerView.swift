import SwiftUI

struct SourceManagerView: View {
    @ObservedObject var engine: NewsEngine
    @ObservedObject private var settings = SettingsStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var term = ""
    @State private var selection: String? = FeedRegistry.builtIns.first?.id
    @State private var history: [String: [String: Any]] = [:]
    @State private var muted: Set<String> = []
    @State private var message = ""
    @State private var saving = false
    @State private var refresh = 0
    @State private var editor: FeedEditorRequest?
    @State private var removal: CustomFeed?
    @State private var checkTask: Task<Void, Never>?
    @State private var sample: SourceSample?
    @State private var checkingID: String?

    private var sources: [RegisteredSource] { settings.sources }
    private var matches: [RegisteredSource] {
        sources.filter { item in
            term.isEmpty || [item.name, item.host, item.desk.title].contains { $0.localizedCaseInsensitiveContains(term) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Sources").font(.title2.bold())
                Text(ReaderText.quantity(sources.count, "connection")).foregroundStyle(.secondary)
                Spacer()
                FeedListMenu { id in
                    term = ""
                    selection = id
                    sample = nil
                    refresh += 1
                }.disabled(checkTask != nil || saving)
                Button { editor = FeedEditorRequest() } label: {
                    Label("Add Feed…", systemImage: "plus")
                }.disabled(settings.customFeeds.count >= CustomFeed.maximum || checkTask != nil)
                Button("Reload Status") { refresh += 1 }
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(18)
            Divider()
            HSplitView {
                VStack(spacing: 0) {
                    TextField("Find a source or desk", text: $term).textFieldStyle(.roundedBorder).padding(12)
                    List(selection: $selection) {
                        ForEach(Desk.allCases) { desk in
                            let rows = matches.filter { $0.desk == desk }
                            if !rows.isEmpty {
                                Section(desk.title) {
                                    ForEach(rows) { source in
                                        HStack {
                                            Text(verbatim: source.name).lineLimit(2)
                                            if source.userAdded {
                                                Image(systemName: "person.crop.circle").help("Custom feed").accessibilityLabel("Custom feed")
                                            }
                                            Spacer()
                                            if !settings.enabledDesks.contains(desk) || settings.disabledSourceIDs.contains(source.id) {
                                                Text("Off").font(.callout).foregroundStyle(Theme.textMed)
                                            }
                                            if muted.contains(source.name) { Image(systemName: "speaker.slash").help("Muted") }
                                        }.tag(source.id)
                                    }
                                }
                            }
                        }
                    }.listStyle(.inset)
                }.frame(minWidth: 215, idealWidth: 260, maxWidth: 320)
                Group {
                    if let source = matches.first(where: { $0.id == selection }) {
                        detail(source)
                    } else {
                        ContentUnavailableView("Select a source", systemImage: "dot.radiowaves.left.and.right")
                    }
                }.frame(minWidth: 405, maxWidth: .infinity, maxHeight: .infinity)
            }
            if !message.isEmpty { Text(message).foregroundStyle(.orange).padding(10) }
        }
        .frame(width: 800, height: 580)
        .task(id: refresh) { await load() }
        .sheet(item: $editor, onDismiss: { refresh += 1 }) { request in
            FeedEditorView(store: engine.store, original: request.existing) { id in
                term = ""
                selection = id
                sample = nil
            }
        }
        .confirmationDialog("Remove this custom feed?", isPresented: Binding(
            get: { removal != nil }, set: { if !$0 { removal = nil } }), presenting: removal) { item in
                Button("Remove Feed", role: .destructive) {
                    do {
                        try settings.removeCustomFeed(item.id)
                        selection = matches.first?.id
                        sample = nil
                    } catch { message = error.localizedDescription }
                }
                Button("Cancel", role: .cancel) {}
            } message: { item in
                Text("Future refreshes will skip \(item.label). Existing reports, health records, cached data and bookmarks stay on this Mac.")
            }
        .onDisappear { checkTask?.cancel() }
        .onChange(of: term) {
            if !matches.contains(where: { $0.id == selection }) { selection = matches.first?.id }
        }
    }

    private func detail(_ item: RegisteredSource) -> some View {
        let row = history[item.healthID(city: settings.weatherCity, symbols: settings.marketSymbols)] ?? [:]
        let isMuted = muted.contains(item.name)
        return Form {
            Section {
                Label(item.name, systemImage: item.desk.systemImage).font(.title2.bold())
                Text("\(item.desk.title) · \(item.rss ? "RSS / Atom" : "Direct provider")")
                    .foregroundStyle(.secondary)
                Text(verbatim: item.address).textSelection(.enabled).font(.callout)
                if let feed = settings.customFeeds.first(where: { $0.id == item.id }) {
                    HStack {
                        Button("Edit Feed…") { editor = FeedEditorRequest(existing: feed) }
                        Button("Remove Feed…", role: .destructive) { removal = feed }
                    }.disabled(checkTask != nil)
                }
            }
            Section("Preferences") {
                Toggle("Fetch from this source", isOn: Binding(get: {
                    !settings.disabledSourceIDs.contains(item.id)
                }, set: { value in
                    if value { settings.disabledSourceIDs.remove(item.id) }
                    else { settings.disabledSourceIDs.insert(item.id) }
                    settings.save()
                }))
                if !settings.enabledDesks.contains(item.desk) {
                    Button("Enable \(item.desk.title) desk") {
                        settings.enabledDesks.insert(item.desk)
                        settings.save()
                    }
                }
                if item.supportsSourceMute {
                    Button(isMuted ? "Unmute \(item.name)" : "Mute \(item.name)") { mute(item.name, enabled: !isMuted) }
                        .disabled(saving)
                }
                Text("Disabling takes effect at the next refresh. Muting hides stories with no other visible publisher. Both keep the research history.")
                    .font(.callout).foregroundStyle(Theme.textMed)
            }
            Section("Health") {
                HStack {
                    Button("Test Source") { check(item) }.disabled(checkTask != nil || engine.working)
                    if checkingID == item.id { ProgressView().controlSize(.small) }
                }
                Text("Testing contacts the source and updates its health. It adds no stories, deliveries or alerts.")
                    .font(.callout).foregroundStyle(Theme.textMed)
                if let sample, sample.id == item.id { SampleHeadlines(sample: sample) }
                LabeledContent("Last result", value: (row["last_state"] as? String)?.capitalized ?? "Not checked")
                LabeledContent("Last attempt", value: date(row["last_attempt"]))
                LabeledContent("Last success", value: date(row["last_success"]))
                if let error = row["last_error"] as? String, !error.isEmpty {
                    LabeledContent("Last error", value: error)
                }
                if let time = row["next_retry"] as? Double, time > Date().timeIntervalSince1970 {
                    LabeledContent("Retry after", value: date(time))
                }
            }
            Section("Source use") {
                Text("Keep attribution and open the original for complete coverage. Review the publisher’s terms before sharing or reusing material.")
                    .font(.callout).foregroundStyle(Theme.textMed)
            }
        }.formStyle(.grouped)
    }

    private func check(_ source: RegisteredSource) {
        guard checkTask == nil else { return }
        sample = nil
        checkingID = source.id
        checkTask = Task {
            let result = await SourceSample.check(source, store: engine.store, city: settings.weatherCity,
                                                  symbols: settings.marketSymbols, lookback: settings.lookbackHours)
            defer { checkingID = nil; checkTask = nil }
            guard !Task.isCancelled else { return }
            sample = result
            refresh += 1
        }
    }

    private func date(_ value: Any?) -> String {
        guard let seconds = value as? Double, seconds > 0 else { return "Never" }
        return Date(timeIntervalSince1970: seconds).formatted(date: .abbreviated, time: .shortened)
    }

    private func load() async {
        let health = engine.store.health, store = engine.stories
        do {
            let (data, labels) = try await Task.detached(priority: .userInitiated) {
                let preferences = try store.librarySettings()["preferences"] as? [[String: Any]] ?? []
                let labels = preferences.compactMap { $0["kind"] as? String == "mute" ? $0["name"] as? String : nil }
                return (try JSONSerialization.data(withJSONObject: health.list()), Set(labels))
            }.value
            guard !Task.isCancelled else { return }
            let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] ?? []
            history = Dictionary(rows.compactMap { row in (row["id"] as? String).map { ($0, row) } },
                                 uniquingKeysWith: { _, latest in latest })
            muted = labels
            message = ""
        } catch { message = "Couldn’t read source status. Check Operations." }
    }

    private func mute(_ name: String, enabled: Bool) {
        let store = engine.stories
        saving = true
        Task {
            defer { saving = false }
            do {
                try await Task.detached {
                    _ = try store.librarySettings(kind: "mute", name: name, value: enabled ? true : nil, write: true)
                }.value
                engine.libraryChanged()
                refresh += 1
            } catch { message = "Couldn’t change the source mute. Try again." }
        }
    }
}
