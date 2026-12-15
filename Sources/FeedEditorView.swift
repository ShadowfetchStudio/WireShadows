import SwiftUI

struct FeedEditorRequest: Identifiable {
    let id = UUID()
    var existing: CustomFeed?
}

struct SourceSample: Sendable {
    let id: String
    let headlines: [String]
    let warning: String
    let usable: Bool

    static func check(_ source: RegisteredSource, store: FreshnessStore,
                      city: String = "", symbols: String = "", lookback: Double = 12) async -> Self {
        // These adapters return cache and quote *proposals*. Only the engine
        // commits them after journal ingestion. A check just records health.
        let result: DeskResult
        if let feed = source.feed {
            result = await RSSClient.fetch(desk: source.desk, lookbackHours: lookback, maxItems: 3,
                                           store: store, feeds: [feed], preview: true)
        } else {
            switch source.desk {
            case .weather: result = await WeatherClient.fetch(city: city, store: store)
            case .markets: result = await MarketsClient.fetch(symbols: symbols, maxItems: 3, store: store)
            case .polymarket: result = await PolymarketClient.fetch(lookbackHours: lookback, maxItems: 3, store: store)
            case .hackerNews: result = await HNClient.fetch(lookbackHours: lookback, maxItems: 3, store: store)
            default: return Self(id: source.id, headlines: [], warning: "No direct adapter available.", usable: false)
            }
        }
        let state = Coverage.summary(result.coverageChecks)["state"] as? String
        return Self(id: source.id, headlines: result.articles.prefix(3).map(\.title),
                    warning: result.sourceErrors.first ?? "", usable: state == "success" || state == "partial")
    }
}

struct SampleHeadlines: View {
    let sample: SourceSample
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(sample.usable ? "Source responded" : "Couldn’t verify this source",
                  systemImage: sample.usable ? "checkmark.circle" : "exclamationmark.triangle")
                .font(.headline)
            if !sample.warning.isEmpty {
                Text(verbatim: sample.warning).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if sample.usable && sample.headlines.isEmpty {
                Text("No current headlines returned.").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(sample.headlines.indices, id: \.self) { index in
                Text(verbatim: sample.headlines[index]).lineLimit(2).textSelection(.enabled)
            }
        }
    }
}

struct FeedEditorView: View {
    let store: FreshnessStore
    let original: CustomFeed?
    let onSave: (String) -> Void
    @ObservedObject private var settings = SettingsStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var label: String
    @State private var address: String
    @State private var desk: Desk
    @State private var enabled: Bool
    @State private var task: Task<Void, Never>?
    @State private var result: SourceSample?
    @State private var previewed: CustomFeed?
    @State private var problem = ""

    init(store: FreshnessStore, original: CustomFeed?, onSave: @escaping (String) -> Void) {
        self.store = store
        self.original = original
        self.onSave = onSave
        _label = State(initialValue: original?.label ?? "")
        _address = State(initialValue: original?.url ?? "")
        _desk = State(initialValue: original?.desk ?? .world)
        _enabled = State(initialValue: original.map { !SettingsStore.shared.disabledSourceIDs.contains($0.id) } ?? true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(original == nil ? "Add an RSS or Atom feed" : "Edit feed").font(.title2.bold())
            Text("Use a public feed whose terms allow personal reading and local storage. Don’t enter private links or credentials.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Form {
                TextField("Publisher", text: $label, prompt: Text("Source name"))
                TextField("Feed URL", text: $address, prompt: Text("https://publisher.org/feed.xml"))
                    .autocorrectionDisabled()
                Picker("Desk", selection: $desk) {
                    ForEach(CustomFeed.desks) { Text($0.title).tag($0) }
                }
            }.textFieldStyle(.roundedBorder).disabled(task != nil)
            .onChange(of: address) { reset() }
            .onChange(of: label) { reset() }
            .onChange(of: desk) { reset() }
            HStack {
                Button("Preview Feed") { preview() }
                    .disabled(address.isEmpty || label.isEmpty || task != nil)
                if task != nil { ProgressView().controlSize(.small) }
                Text("Checks the server and records health only.").font(.callout).foregroundStyle(.secondary)
            }
            if !problem.isEmpty {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let result {
                ScrollView {
                    SampleHeadlines(sample: result).frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: 155)
            } else {
                ContentUnavailableView("Preview before saving", systemImage: "newspaper",
                    description: Text("Check the source and sample headlines here."))
                    .frame(maxHeight: 155)
            }
            Toggle("Fetch on future refreshes", isOn: $enabled)
            if enabled && !settings.enabledDesks.contains(desk) {
                Text("This desk is off. Enable it in Sources when you want to start receiving stories.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Button("Cancel") { task?.cancel(); dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(original == nil ? "Add Feed" : "Save Changes") { save() }
                    .keyboardShortcut(.defaultAction).disabled(previewed == nil || task != nil)
            }
        }
        .padding(24).frame(width: 520)
        .onDisappear { task?.cancel() }
    }

    private func reset() {
        result = nil
        previewed = nil
        problem = ""
    }

    private func preview() {
        reset()
        do {
            let feed = try CustomFeed(label: label, url: address, desk: desk)
            try CustomFeed.validate(feed, against: settings.customFeeds, replacing: original?.id)
            task = Task {
                let sample = await SourceSample.check(feed.source, store: store)
                guard !Task.isCancelled else { return }
                task = nil
                result = sample
                if sample.usable && !sample.headlines.isEmpty { previewed = feed }
            }
        } catch { problem = error.localizedDescription }
    }

    private func save() {
        do {
            let feed = try CustomFeed(label: label, url: address, desk: desk)
            guard feed == previewed else { throw CustomFeed.Issue.changed }
            try settings.setCustomFeed(feed, replacing: original?.id, enabled: enabled)
            onSave(feed.id)
            dismiss()
        } catch { problem = error.localizedDescription }
    }
}
