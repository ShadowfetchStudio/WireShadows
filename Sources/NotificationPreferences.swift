import SwiftUI

struct NotificationPreferences: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var notices: ReaderNotices

    var body: some View {
        Form {
            Section("Notification Center") {
                Toggle("Notify me about new matches and followed stories",
                       isOn: Binding(get: { settings.notices.enabled }, set: { on in
                    if on { Task { await notices.enable() } }
                    else { notices.disable() }
                }))
                .disabled(notices.authorizing || (!settings.notices.enabled && notices.processing))
                if notices.authorizing { ProgressView().controlSize(.small) }
                if !notices.status.isEmpty {
                    Text(notices.status).font(.callout).accessibilityLabel("Status. \(notices.status)")
                }
                Text("While WireShadows is running, local notifications show counts only. A notification can appear on the lock screen. Headlines, publisher names and saved searches stay private.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Quiet hours") {
                Toggle("Pause notifications during quiet hours", isOn: $settings.notices.quiet)
                HStack {
                    hourPicker("From", $settings.notices.start, excluding: settings.notices.end)
                    hourPicker("Until", $settings.notices.end, excluding: settings.notices.start)
                    Text("Local time").foregroundStyle(.secondary)
                }
                .disabled(!settings.notices.quiet)
                Text("Updates accumulate silently. The next refresh or library change outside quiet hours checks what is still unseen.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("In the reader") {
                Text("Choose Follow on a story, or use Watch for changes in Research Library. Alerts and Following work even if notifications are off. Opening a notification leaves the updates unseen.")
                    .font(.callout)
            }
        }
        .formStyle(.grouped)
        .onChange(of: settings.notices.quiet) { notices.changed() }
        .onChange(of: settings.notices.start) { notices.changed() }
        .onChange(of: settings.notices.end) { notices.changed() }
    }

    private func hourPicker(_ label: String, _ value: Binding<Int>, excluding other: Int) -> some View {
        Picker(label, selection: value) {
            ForEach(0..<24, id: \.self) { option in
                Text(String(format: "%02d:00", option)).tag(option).disabled(option == other)
            }
        }
        .frame(width: 142)
    }
}
