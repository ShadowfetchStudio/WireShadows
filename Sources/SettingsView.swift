import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var engine: NewsEngine
    @ObservedObject private var settings = SettingsStore.shared
    @State private var hermesToken = ""
    @State private var openClawToken = ""
    @State private var worldMonitorKey = ""
    @State private var originalCredentials: [String: String] = [:]
    @State private var credentialMessage = ""
    @State private var confirmRotation = false
    @State private var confirmSkillOverwrite = false
    @State private var showBridgeToken = false
    @State private var copiedToken = false
    @State private var confirmClear = false
    @State private var historyMessage = ""
    @State private var advanced = 0
    @State private var showSources = false

    private var credentialsDirty: Bool {
        (originalCredentials["worldmonitor"] != nil && worldMonitorKey != originalCredentials["worldmonitor"])
            || (originalCredentials["hermes-api"] != nil && hermesToken != originalCredentials["hermes-api"])
            || (originalCredentials["openclaw"] != nil && openClawToken != originalCredentials["openclaw"])
    }
    private var hermesTokenDirty: Bool {
        originalCredentials["hermes-api"] != nil && hermesToken != originalCredentials["hermes-api"]
    }

    var body: some View {
        connectionSettings
        .onDisappear {
            settings.save()
            engine.applyBridgeSettings()
            engine.configureAutomaticRefresh()
            Task { await engine.refreshAgents() }
        }
    }

    private var connectionSettings: some View {
        readerSettings
        .onChange(of: settings.hermesAPIURL) { engine.invalidateAgent(.hermes) }
        .onChange(of: settings.hermesModel) { engine.invalidateAgent(.hermes) }
        .onChange(of: settings.hermesUseCLI) { engine.invalidateAgent(.hermes) }
        .onChange(of: settings.openClawURL) { engine.invalidateAgent(.openclaw) }
        .confirmationDialog("Replace the bridge credential? Existing clients must reload the token file.", isPresented: $confirmRotation) {
            Button("Rotate credential", role: .destructive) { engine.rotateBridgeCredential() }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Replace existing agent SKILL.md files with the current \(APIContract.appVersion) version?", isPresented: $confirmSkillOverwrite) {
            Button("Update skills", role: .destructive) { engine.installAgentSkills(overwrite: true) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var readerSettings: some View {
        settingsTabs
        .sheet(isPresented: $showSources) { SourceManagerView(engine: engine) }
        .onChange(of: settings.showMenuExtra) { engine.refreshHeadlines() }
        .onChange(of: settings.menuHeadlines) { engine.refreshHeadlines() }
        .onChange(of: settings.enabledDesks) { engine.refreshHeadlines() }
        .onChange(of: settings.readerSort) { engine.refreshHeadlines() }
        .onChange(of: settings.bridgeEnabled) { engine.applyBridgeSettings(); settings.save() }
        .onChange(of: settings.agentsEnabled) {
            engine.invalidateAgent(.hermes)
            engine.invalidateAgent(.openclaw)
            settings.save()
            if settings.agentsEnabled { Task { await engine.refreshAgents() } }
        }
        .confirmationDialog("Clear read history for every story?", isPresented: $confirmClear) {
            Button("Clear Read History", role: .destructive) { clearHistory() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All stories will appear unread. Bookmarks, follows, drafts, saved searches, alerts and delivery positions stay in place.")
        }
    }

    private var settingsTabs: some View {
        TabView {
            generalTab
                .tabItem { Label("General", systemImage: "gearshape") }

            readingTab
                .tabItem { Label("Reading", systemImage: "textformat.size") }
            desksTab
                .tabItem { Label("Desks", systemImage: "newspaper") }
            NotificationPreferences(settings: settings, notices: engine.notices)
                .tabItem { Label("Alerts", systemImage: "bell") }
            privacyTab
                .tabItem { Label("Privacy & Storage", systemImage: "internaldrive") }
            advancedTab
                .tabItem { Label("Advanced", systemImage: "gearshape.2") }
        }
    }

    private var advancedTab: some View {
        VStack(spacing: 0) {
            Picker("Connection", selection: $advanced) {
                Text("Agents & Bridge").tag(0)
                Text("World Monitor").tag(1)
                Text("Credentials").tag(2)
            }.pickerStyle(.segmented).labelsHidden().padding(.horizontal, 22).padding(.top, 14)
            switch advanced {
            case 0: agentsBridgeTab
            case 1: worldMonitorTab
            default: credentialsTab
            }
            if credentialsDirty && advanced != 2 {
                HStack {
                    Text("Credential changes are unsaved.").foregroundStyle(.secondary)
                    Spacer()
                    Button("Save Credential Changes") { saveCredentials() }
                }.padding(14)
            }
        }
        .onAppear { loadCredentials() }
    }

    private func loadCredentials() {
        guard originalCredentials.isEmpty else { return }
        originalCredentials = [:]
        settings.credentialError = ""
        for account in ["worldmonitor", "hermes-api", "openclaw"] {
            do { originalCredentials[account] = try Keychain.get(settings.credentialAccount(account)) ?? "" }
            catch { settings.credentialError += "\(account): \(error.localizedDescription)\n" }
        }
        worldMonitorKey = originalCredentials["worldmonitor"] ?? ""
        hermesToken = originalCredentials["hermes-api"] ?? ""
        openClawToken = originalCredentials["openclaw"] ?? ""
    }

    private var readingTab: some View {
        Form {
            Section("Story list") {
                Picker("Default order", selection: $settings.readerSort) {
                    ForEach(ReaderSort.allCases) { Text($0.rawValue).tag($0) }
                }
                Toggle("Compact list without excerpts", isOn: $settings.compactList)
                Toggle("Mark stories read when selected", isOn: $settings.markOnSelection)
                Text("Marking is manual by default. When enabled, a selection must stay open briefly. The Unread filter always uses manual marking so the story stays in view.")
                    .font(.callout).foregroundStyle(Theme.textMed)
            }
            Section("Reader") {
                ReadingControls(settings: settings)
                Text("Read an excerpt and compare the original reports as the story develops.")
                    .font(settings.readingFont)
                    .lineSpacing(5).padding(.vertical, 10)
            }
        }.formStyle(.grouped)
    }

    private var privacyTab: some View {
        Form {
            Section("Local library") {
                Text(AppPaths.profile.path).font(.callout).textSelection(.enabled)
                HStack {
                    Button("Show in Finder") { NSWorkspace.shared.open(AppPaths.profile) }
                    Button("Show Exports") { engine.revealExports() }
                    if let guide = Bundle.main.url(forResource: "APPLICATION_RECOVERY", withExtension: "md") {
                        Button("Backup Instructions") { NSWorkspace.shared.open(guide) }
                    }
                }
                Text("Use File → Back Up Research for a live SQLite copy. To include settings and exports, quit the app and follow the backup instructions. Recovery needs Python 3.10 or later.")
                    .font(.callout).foregroundStyle(Theme.textMed)
            }
            Section("Reading activity") {
                Button("Clear Read History…") { confirmClear = true }
                if !historyMessage.isEmpty { Text(historyMessage).font(.callout) }
                Text("Read flags are stored on this Mac. Search terms stay in memory unless you save a search in Research Library.")
                    .font(.callout).foregroundStyle(Theme.textMed)
            }
            Section("Connections") {
                Text("Refreshing contacts enabled publishers and providers. Weather and market requests use your configured city and symbols. Opening an original takes you to its publisher. WireShadows has no account, sync or analytics service.")
                Text("You control whether to enable the local bridge, World Monitor and agent connections in Advanced.")
            }
        }.formStyle(.grouped)
    }

    private func clearHistory() {
        let journal = engine.stories
        Task {
            do {
                try await Task.detached { try journal.clearReadingHistory() }.value
                engine.libraryChanged()
                historyMessage = "Read history cleared."
            } catch { historyMessage = "Couldn’t clear read history. Check storage in Operations." }
        }
    }

    private var generalTab: some View {
        Form {
            Section("Appearance") {
                Picker("Theme", selection: $settings.appearance) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
            }
            Section {
                Toggle("Show WireShadows in the menu bar", isOn: $settings.showMenuExtra)
                Toggle("Include the first five headlines from Today", isOn: $settings.menuHeadlines)
                    .disabled(!settings.showMenuExtra)
                    .help("Uses your list order and publisher mutes. Excludes Saved and Search filters.")
            }
            Section("Freshness & Refresh") {
                Toggle("Refresh automatically while running", isOn: $settings.autoRefresh)
                Stepper("Refresh every \(settings.refreshMinutes) minutes", value: $settings.refreshMinutes, in: 5...120, step: 5)
                    .disabled(!settings.autoRefresh)
                Stepper(value: $settings.lookbackHours, in: 2...48, step: 1) {
                    Text("Lookback \(Int(settings.lookbackHours)) hours")
                }
                Stepper(value: $settings.maxPerDesk, in: 5...50, step: 5) {
                    Text("Max \(settings.maxPerDesk) stories per desk")
                }
                Text("New stories, added sources, and changed reports appear inside the lookback window. Markets appear on meaningful moves. Weather appears on forecast changes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Weather & Markets") {
                TextField("Weather city", text: $settings.weatherCity)
                TextField("Yahoo symbols", text: $settings.marketSymbols, axis: .vertical)
                    .lineLimit(2...4)
            }
            Section("Status") {
                Text("Coverage · \(engine.coverageState.capitalized). Open Operations in the sidebar to inspect individual source checks.")
                    .font(.callout).foregroundStyle(Theme.textMed)
            }
        }
        .formStyle(.grouped)
    }

    private var desksTab: some View {
        Form {
            Section {
                Button("Manage Sources…") { showSources = true }
                Text("Desk and source changes apply to future refreshes. Existing research stays in the library.")
                    .font(.callout).foregroundStyle(Theme.textMed)
            }
            Section("Enabled Desks (\(settings.enabledDesks.count) of \(Desk.allCases.count))") {
                ForEach(Desk.allCases) { desk in
                    Toggle(isOn: Binding(
                        get: { settings.enabledDesks.contains(desk) },
                        set: { on in
                            if on { settings.enabledDesks.insert(desk) }
                            else if settings.enabledDesks.count > 1 { settings.enabledDesks.remove(desk) }
                        }
                    )) {
                        Label(desk.title, systemImage: desk.systemImage)
                    }
                    .disabled(settings.enabledDesks.count == 1 && settings.enabledDesks.contains(desk))
                }
                HStack {
                    Button("Enable All") { settings.enabledDesks = Set(Desk.allCases) }
                    Spacer()
                    Text("At least one desk must remain enabled.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var agentsBridgeTab: some View {
        Form {
            Section("Local HTTP Bridge") {
                Toggle("Enable authenticated loopback API", isOn: $settings.bridgeEnabled)
                if settings.bridgeEnabled {
                    if engine.bridgeReady {
                        Label(engine.bridge.endpoint, systemImage: "checkmark.circle").textSelection(.enabled)
                    }
                    HStack {
                        Text("Listen 127.0.0.1:")
                        TextField("Port", value: $settings.bridgePort, format: .number.grouping(.never))
                            .frame(width: 78)
                            .textFieldStyle(.roundedBorder)
                        Stepper("", value: $settings.bridgePort, in: 1025...64999, step: 1).labelsHidden()
                        Button("Apply Port") { engine.applyBridgeSettings() }
                            .disabled(!(1025...64999).contains(settings.bridgePort))
                    }
                    LabeledContent("Bearer token") {
                        HStack(spacing: 6) {
                            if showBridgeToken {
                                Text(engine.bridgeToken)
                                    .font(.system(.caption, design: .monospaced))
                                    .textSelection(.enabled)
                            } else {
                                Text(engine.bridgeToken.isEmpty ? "Unavailable" : String(repeating: "•", count: 16) + String(engine.bridgeToken.suffix(6)))
                                    .font(.system(.caption, design: .monospaced))
                            }
                            Button(showBridgeToken ? "Hide" : "Reveal") { showBridgeToken.toggle() }
                                .disabled(engine.bridgeToken.isEmpty)
                            Button(copiedToken ? "Copied" : "Copy") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(engine.bridgeToken, forType: .string)
                                copiedToken = true
                                Task {
                                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                                    copiedToken = false
                                }
                            }
                            .disabled(engine.bridgeToken.isEmpty)
                        }
                    }
                    HStack {
                        Button("Install Agent Skills") { engine.installAgentSkills(overwrite: false) }
                        Button("Update Existing Skills…") { confirmSkillOverwrite = true }
                    }
                    if !engine.skillInstallMessage.isEmpty {
                        Text(engine.skillInstallMessage).font(.callout).foregroundStyle(Theme.textMed).textSelection(.enabled)
                    }
                    HStack {
                        Button("Reload Credential") { engine.reloadBridgeCredential() }
                        Button("Rotate Bridge Credential…") { confirmRotation = true }.disabled(engine.bridgeToken.isEmpty)
                    }
                    if !engine.bridgeCredentialError.isEmpty {
                        Text(engine.bridgeCredentialError).foregroundStyle(.red).textSelection(.enabled)
                    }
                    Text("Loopback only. Install creates missing skill files. Update replaces existing files with the current \(APIContract.appVersion) contract.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Off. Existing clients need the new WireShadows token after import. Reconcile their checkpoints before reconnecting.")
                        .font(.callout).foregroundStyle(Theme.textMed)
                }
            }
            Section("Agent connections") {
                Toggle("Enable Hermes and OpenClaw discovery", isOn: $settings.agentsEnabled)
                Text("Discovery checks your configured endpoints. Testing a reply can use paid model capacity. Story handoffs require a separate confirmation.")
                    .font(.callout).foregroundStyle(Theme.textMed)
            }
            if settings.agentsEnabled {
                Section("Hermes") {
                    Toggle("Prefer `hermes chat` CLI", isOn: $settings.hermesUseCLI)
                    TextField("API base URL", text: $settings.hermesAPIURL)
                    TextField("API model name", text: $settings.hermesModel)
                    SecureField("API bearer token (optional)", text: $hermesToken)
                    HStack {
                        Button("Test Hermes Reply") { Task { await engine.testAgent(.hermes) } }
                            .disabled(engine.sending || engine.agentTestRunning || hermesTokenDirty)
                        Button("Check Connections") { Task { await engine.refreshAgents() } }
                            .disabled(engine.sending || engine.agentTestRunning)
                    }
                    if hermesTokenDirty {
                        Text("Save credential changes in the Credentials tab before testing Hermes with the new token.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    Text(engine.hermes.detail).font(.callout).foregroundStyle(Theme.textMed).textSelection(.enabled)
                }
                Section("OpenClaw") {
                    TextField("Gateway URL", text: $settings.openClawURL)
                    SecureField("Gateway token (optional)", text: $openClawToken)
                    Button("Test OpenClaw Reply") { Task { await engine.testAgent(.openclaw) } }
                        .disabled(engine.sending || engine.agentTestRunning)
                    Text("Handoffs and reply tests use the openclaw CLI and its own configuration. Gateway checks only test reachability. The optional gateway token is stored for compatibility.")
                        .font(.callout).foregroundStyle(Theme.textMed)
                    Text(engine.openclaw.detail).font(.callout).foregroundStyle(Theme.textMed).textSelection(.enabled)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var worldMonitorTab: some View {
        Form {
            Section("World Monitor (Optional)") {
                Toggle("Enable World Monitor", isOn: $settings.worldMonitorEnabled)
                WorldMonitorConnectionView(base: $settings.worldMonitorURL, variant: $settings.worldMonitorVariant, key: $worldMonitorKey)
                Text("Connect your own server or a licensed hosted API. Existing news sources work independently. HTTP is accepted only on loopback. Use HTTPS for remote servers.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var credentialsTab: some View {
        Form {
            Section("Keychain Credentials") {
                if credentialsDirty {
                    Label("You have unsaved credential changes.", systemImage: "exclamationmark.triangle.fill")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(Theme.warning)
                }
                Button("Save Credential Changes") { saveCredentials() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!credentialsDirty)
                Text("Credentials are stored in macOS Keychain and saved only when you click Save Credential Changes. Clearing a loaded field removes that credential. Closing Settings does not alter saved credentials.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if !credentialMessage.isEmpty {
                    Text(credentialMessage).font(.callout).textSelection(.enabled)
                }
                if !settings.credentialError.isEmpty {
                    Text(settings.credentialError).foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func saveCredentials() {
        var messages: [String] = []
        for (account, value) in [("worldmonitor", worldMonitorKey), ("hermes-api", hermesToken), ("openclaw", openClawToken)] {
            guard let original = originalCredentials[account] else {
                messages.append("\(account): unchanged because the existing credential could not be read.")
                continue
            }
            guard value != original else { continue }
            do {
                try Keychain.set(value, account: settings.credentialAccount(account))
                if account == "hermes-api" { engine.invalidateAgent(.hermes) }
                if account == "openclaw" { engine.invalidateAgent(.openclaw) }
                originalCredentials[account] = value
                messages.append("\(account): saved.")
            } catch {
                messages.append("\(account): \(error.localizedDescription). Previous credential preserved if update failed.")
            }
        }
        credentialMessage = messages.isEmpty ? "No credential changes." : messages.joined(separator: "\n")
    }
}

struct ReadingControls: View {
    @ObservedObject var settings: SettingsStore

    var body: some View {
        Picker("Typeface", selection: $settings.systemTypeface) {
            Text("Serif").tag(false)
            Text("System").tag(true)
        }.pickerStyle(.segmented)
        HStack {
            Stepper("Text size · \(settings.readerSize) pt", value: Binding(
                get: { settings.readerSize },
                set: { settings.adjustReaderSize(by: $0 - settings.readerSize) }
            ), in: SettingsStore.readerSizes)
            Button("Reset") { settings.adjustReaderSize(by: nil) }
                .disabled(settings.readerSize == SettingsStore.defaultReaderSize)
                .help("Use the default text size (⌘0)")
        }
    }
}
