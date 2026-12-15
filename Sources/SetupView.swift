import SwiftUI

/// Tests the currently entered values explicitly; does not save credentials or ingest stories.
struct WorldMonitorConnectionView: View {
    @Binding var base: String
    @Binding var variant: String
    @Binding var key: String
    @State private var result: WorldMonitorClient.Diagnostic?
    @State private var checkedAt: Date?
    @State private var running = false
    @State private var testTask: Task<Void, Never>?
    @State private var generation = UUID()

    var body: some View {
        TextField("Server origin", text: $base)
        Picker("Edition", selection: $variant) {
            ForEach(WorldMonitorClient.variants, id: \.self) { Text($0).tag($0) }
        }
        SecureField("API key (if required)", text: $key)
        Button(running ? "Testing connection…" : "Test World Monitor connection") { test() }
            .disabled(running)
            // Configuration changes immediately invalidate even an in-flight result.
            .onChange(of: base) { invalidate() }
            .onChange(of: variant) { invalidate() }
            .onChange(of: key) { invalidate() }
            .onDisappear { invalidate() }
        Text("Test sends the entered key to this server and reads one digest. It does not save the key or add stories. The server may count this against your API quota.")
            .font(.caption).foregroundStyle(.secondary)
        if let result {
            Label(result.message, systemImage: result.succeeded ? "checkmark.circle" : "exclamationmark.triangle")
                .font(.caption).textSelection(.enabled)
            if let checkedAt {
                Text("Checked \(checkedAt.formatted(date: .abbreviated, time: .standard)) · this configuration only")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }

    }

    private func invalidate() {
        generation = UUID(); testTask?.cancel(); testTask = nil
        result = nil; checkedAt = nil; running = false
    }
    private func test() {
        invalidate()
        let current = generation, origin = base, edition = variant, credential = key
        running = true
        testTask = Task {
            let value = await WorldMonitorClient.test(base: origin, key: credential, variant: edition)
            guard !Task.isCancelled, generation == current, origin == base, edition == variant, credential == key else { return }
            result = value; checkedAt = Date(); running = false
        }
    }
}
