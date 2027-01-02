import SwiftUI

/// Three switches in Settings.
struct ReminderSection: View {
    @AppStorage("reminders") private var prefs = ReminderPrefs()
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    private var notifier: Notifier { .shared }
    private var any: Bool { ReminderPrefs.Kind.allCases.contains { prefs[$0].on } }

    var body: some View {
        Section {
            ForEach(ReminderPrefs.Kind.inSettings) { k in
                Toggle(k.name, isOn: Binding { prefs[k].on } set: { turn(k, $0) })
                if prefs[k].on { DatePicker("\(k.name) at", selection: time(k), displayedComponents: .hourAndMinute).foregroundStyle(.secondary) }
            }
            if notifier.blocked {
                Button("Allow notifications in iPhone Settings") { openURL(URL(string: UIApplication.openNotificationSettingsURLString)!) }
            }
        } header: { Text("Reminders") } footer: {
            if any, !notifier.blocked, let next = notifier.next {
                Text("Next: \(next.formatted(.dateTime.weekday(.wide).hour().minute())). Skipped once it's done. They use your motivation tone, and can show on the lock screen.")
            } else {
                Text("Skipped once it's done. They use your motivation tone, and can show on the lock screen.")
            }
        }
        .task(id: phase) { await notifier.check() }
    }

    private func turn(_ k: ReminderPrefs.Kind, _ on: Bool) {
        withAnimation { prefs[k].on = on }
        if on { Task { if await !notifier.allow() { withAnimation { prefs[k].on = false } } } }
    }

    private func time(_ k: ReminderPrefs.Kind) -> Binding<Date> {
        let cal = Calendar.current
        return Binding {
            cal.date(bySettingHour: prefs[k].minute / 60, minute: prefs[k].minute % 60, second: 0, of: .now) ?? .now
        } set: { prefs[k].minute = cal.component(.hour, from: $0) * 60 + cal.component(.minute, from: $0) }
    }
}
