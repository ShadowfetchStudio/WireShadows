import SwiftUI

/// A frozen set of reports. A refresh while the sheet is open must not change
/// the reviewed text, the recipient, or the order of the selected stories.
struct ReaderHandoff: Identifiable {
    static let limit = 12
    let id = UUID()
    let stories: [ReaderItem]
    let agent: AgentKind
    let identity: String
    let cli: String?
    let destination: String
    let initial: Set<String>
    var name: String { agent == .hermes ? "Hermes" : "OpenClaw" }

    @MainActor
    init?(stories: [ReaderItem], agent: AgentKind, engine: NewsEngine, selection: String? = nil) {
        guard engine.settings.agentsEnabled else { return nil }
        var unique = Set<String>()
        let eligible = stories.filter { $0.safeLinks && unique.insert($0.id).inserted }
        guard !eligible.isEmpty else { return nil }
        self.stories = eligible
        self.agent = agent
        if let selection {
            guard unique.contains(selection) else { return nil }
            initial = [selection]
        } else {
            initial = Set(eligible.prefix(8).map(\.id))
        }
        let settings = engine.settings
        let path = agent == .openclaw ? HermesClient.which("openclaw") :
            (settings.hermesUseCLI ? HermesClient.which("hermes") : nil)
        if let path {
            destination = "CLI · " + path
        } else {
            guard agent == .hermes, let parts = URLComponents(string: settings.hermesAPIURL),
                  let scheme = parts.scheme, let host = parts.host, !host.isEmpty,
                  parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil
            else { return nil }
            let origin = scheme + "://" + host + (parts.port.map { ":\($0)" } ?? "")
            destination = "API · " + origin + " · " + settings.hermesModel
        }
        self.cli = path
        identity = engine.agentIdentity(agent)
    }

    func prompt(_ ids: Set<String>) -> String? {
        guard (1...Self.limit).contains(ids.count) else { return nil }
        let chosen = stories.filter { ids.contains($0.id) }
        guard chosen.count == ids.count, chosen.allSatisfy({ $0.safeLinks && $0.link != nil }) else { return nil }
        return HermesClient.brief(chosen.map(\.article))
    }
}

struct HandoffView: View {
    @ObservedObject var reader: ReaderModel
    @ObservedObject var engine: NewsEngine
    @ObservedObject private var settings = SettingsStore.shared
    let review: ReaderHandoff
    @State private var selected: Set<String>

    init(reader: ReaderModel, review: ReaderHandoff) {
        self.reader = reader
        self.engine = reader.engine
        self.review = review
        _selected = State(initialValue: review.initial)
    }

    var body: some View {
        let prompt = review.prompt(selected)
        VStack(alignment: .leading, spacing: 13) {
            Label("Review handoff to \(review.name)", systemImage: "paperplane")
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(verbatim: review.destination).textSelection(.enabled).lineLimit(2)
            Text("Only the message shown here will be sent for drafting. Your agent may use a paid or remote service. Review source text and links before sharing.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 15) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("\(selected.count) selected · max \(ReaderHandoff.limit)").font(.headline)
                        Spacer()
                        Button("Clear") { selected.removeAll() }.disabled(selected.isEmpty)
                    }
                    List(review.stories) { story in
                        Toggle(isOn: Binding(get: { selected.contains(story.id) }, set: { checked in
                            if checked { selected.insert(story.id) } else { selected.remove(story.id) }
                        })) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: story.article.title).lineLimit(3)
                                Text(verbatim: story.article.source).font(.caption).foregroundStyle(.secondary)
                            }
                        }.toggleStyle(.checkbox)
                            .disabled(!selected.contains(story.id) && selected.count >= ReaderHandoff.limit)
                            .padding(.vertical, 4)
                    }.listStyle(.bordered)
                }.frame(width: 265)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Message preview").font(.headline).frame(height: 22)
                    ScrollView {
                        Text(verbatim: prompt ?? "Select at least one story.")
                            .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                    }.frame(maxWidth: .infinity).background(.background, in: RoundedRectangle(cornerRadius: 8))
                }
            }
            HStack {
                if !settings.agentsEnabled || !engine.canHandoff(review.agent) {
                    Text("Check the agent connection in Settings.").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") { reader.panel = nil }.keyboardShortcut(.cancelAction)
                Button("Send to \(review.name)") { reader.send(review, selected: selected) }
                    .buttonStyle(.borderedProminent).disabled(prompt == nil || !engine.canHandoff(review.agent))
            }
        }.padding(23).frame(width: 760, height: 520)
    }
}

/// Shared by the Reader menu, the toolbar, and the list context menu.
struct HandoffCommands: View {
    @ObservedObject var reader: ReaderModel
    @ObservedObject var engine: NewsEngine
    @ObservedObject private var settings = SettingsStore.shared
    let item: ReaderItem

    var body: some View {
        if settings.agentsEnabled {
            Divider()
            Button("Send Selection to Hermes…") { reader.review(.hermes, item: item) }
                .keyboardShortcut("h", modifiers: [.command, .shift])
                .disabled(!item.safeLinks || !engine.canHandoff(.hermes))
            Button("Send Selection to OpenClaw…") { reader.review(.openclaw, item: item) }
                .disabled(!item.safeLinks || !engine.canHandoff(.openclaw))
            Menu("Choose Stories from This Page") {
                Button("Hermes…") { reader.review(.hermes) }.disabled(!engine.canHandoff(.hermes))
                Button("OpenClaw…") { reader.review(.openclaw) }.disabled(!engine.canHandoff(.openclaw))
            }.disabled(reader.loading || !reader.items.contains(where: \.safeLinks))
        }
    }
}
