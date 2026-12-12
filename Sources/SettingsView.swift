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

    private var credentialsDirty: Bool {
        (originalCredentials["worldmonitor"] != nil && worldMonitorKey != originalCredentials["worldmonitor"])
            || (originalCredentials["hermes-api"] != nil && hermesToken != originalCredentials["hermes-api"])
            || (originalCredentials["openclaw"] != nil && openClawToken != originalCredentials["openclaw"])
    }
    private var hermesTokenDirty: Bool {
        originalCredentials["hermes-api"] != nil && hermesToken != originalCredentials["hermes-api"]
    }

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("General", systemImage: "gearshape") }

            desksTab
                .tabItem { Label("Desks", systemImage: "newspaper") }

            agentsBridgeTab
                .tabItem { Label("Agents & Bridge", systemImage: "network") }

            worldMonitorTab
                .tabItem { Label("World Monitor", systemImage: "globe") }

            credentialsTab
                .tabItem { Label("Credentials", systemImage: "key") }
        }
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
        .onAppear {
            originalCredentials = [:]
            settings.credentialError = ""
            for account in ["worldmonitor", "hermes-api", "openclaw"] {
                do { originalCredentials[account] = try Keychain.get(account) ?? "" }
                catch { settings.credentialError += "\(account): \(error.localizedDescription)\n" }
            }
            worldMonitorKey = originalCredentials["worldmonitor"] ?? ""
            hermesToken = originalCredentials["hermes-api"] ?? ""
            openClawToken = originalCredentials["openclaw"] ?? ""
        }
        .onDisappear {
            settings.save()
            engine.applyBridgeSettings()
            engine.configureAutomaticRefresh()
            Task { await engine.refreshAgents() }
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
                Text("New stories, added sources, and changed reports appear inside the lookback window. Markets appear on meaningful moves; weather appears on forecast changes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Weather & Markets") {
                TextField("Weather city", text: $settings.weatherCity)
                TextField("Yahoo symbols", text: $settings.marketSymbols, axis: .vertical)
                    .lineLimit(2...4)
            }
            Section("Status") {
                Label(settings.setupCompleted ? "Source setup saved" : "First-run setup pending", systemImage: settings.setupCompleted ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(settings.setupCompleted ? Theme.success : Theme.textMed)
                Label(engine.bridgeReady ? "Local bridge listening (\(engine.bridge.endpoint))" : "Bridge offline — check Agents & Bridge", systemImage: engine.bridgeReady ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(engine.bridgeReady ? Theme.success : Theme.warning)
                Text("Coverage: \(engine.coverageState). Open Operations from the toolbar to inspect individual source health.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var desksTab: some View {
        Form {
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
                HStack {
                    Text("Listen 127.0.0.1:")
                    TextField("Port", value: $settings.bridgePort, format: .number.grouping(.never))
                        .frame(width: 78)
                        .textFieldStyle(.roundedBorder)
                    Stepper("", value: $settings.bridgePort, in: 1025...64999, step: 1)
                        .labelsHidden()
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
                    Text(engine.skillInstallMessage).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
                HStack {
                    Button("Reload Credential") { engine.reloadBridgeCredential() }
                    Button("Rotate Bridge Credential…") { confirmRotation = true }.disabled(engine.bridgeToken.isEmpty)
                }
                if !engine.bridgeCredentialError.isEmpty {
                    Text(engine.bridgeCredentialError).foregroundStyle(.red).textSelection(.enabled)
                }
                Text("Loopback only. Install creates missing skill files; Update replaces existing files with the current \(APIContract.appVersion) contract.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Hermes") {
                Toggle("Prefer `hermes chat` CLI", isOn: $settings.hermesUseCLI)
                TextField("API base URL", text: $settings.hermesAPIURL)
                TextField("API model name", text: $settings.hermesModel)
                SecureField("API bearer token (optional)", text: $hermesToken)
                HStack {
                    Button("Test Hermes Reply") { Task { await engine.testAgent(.hermes) } }
                        .disabled(engine.agentTestRunning || hermesTokenDirty)
                    Button("Check Connections") { Task { await engine.refreshAgents() } }
                        .disabled(engine.agentTestRunning)
                }
                if hermesTokenDirty {
                    Text("Save credential changes in the Credentials tab before testing Hermes with the new token.")
                        .font(.caption).foregroundStyle(.orange)
                }
                Text(engine.hermes.detail).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Section("OpenClaw") {
                TextField("Gateway URL", text: $settings.openClawURL)
                SecureField("Gateway token (optional)", text: $openClawToken)
                Button("Test OpenClaw Reply") { Task { await engine.testAgent(.openclaw) } }
                    .disabled(engine.agentTestRunning)
                Text(engine.openclaw.detail).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        .formStyle(.grouped)
    }

    private var worldMonitorTab: some View {
        Form {
            Section("World Monitor (Optional)") {
                Toggle("Enable World Monitor", isOn: $settings.worldMonitorEnabled)
                WorldMonitorConnectionView(base: $settings.worldMonitorURL, variant: $settings.worldMonitorVariant, key: $worldMonitorKey)
                Text("Connect your own server or a licensed hosted API. Existing news sources work independently. HTTP is accepted only on loopback; use HTTPS for remote servers.")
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
                try Keychain.set(value, account: account)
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
