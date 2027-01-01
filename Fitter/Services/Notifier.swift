import Observation
import UserNotifications

/// Hands the reminders to iOS and remembers which one was tapped. Everything stays on the phone.
@MainActor @Observable final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()
    /// The tab to open after a tap on a reminder.
    var tab: Int?
    /// The next one iOS really has waiting.
    private(set) var next: Date?
    private(set) var blocked = false
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var wanted: [Reminder] = []
    private var center: UNUserNotificationCenter { .current() }

    func start() { center.delegate = self }

    /// True when iOS lets us send them. Asks the first time.
    func allow() async -> Bool {
        let ok = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        blocked = !ok
        // iOS dropped everything that was handed over before you said yes.
        if ok { await schedule(wanted) }
        return ok
    }

    func check() async { blocked = await center.notificationSettings().authorizationStatus == .denied }

    /// Replaces everything that was waiting. One at a time, so an older plan can't land on top of a newer one.
    func schedule(_ all: [Reminder]) async {
        wanted = all
        let before = job
        let now = Task {
            await before?.value
            let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("fitter.") }
            center.removePendingNotificationRequests(withIdentifiers: old)
            for r in all {
                let c = UNMutableNotificationContent()
                c.title = r.kind.name; c.body = r.text; c.sound = .default
                let at = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: r.date)
                try? await center.add(UNNotificationRequest(identifier: r.id, content: c, trigger: UNCalendarNotificationTrigger(dateMatching: at, repeats: false)))
            }
            next = await center.pendingNotificationRequests().compactMap { ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() }.min()
        }
        job = now
        await now.value
    }

    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        let kind = r.notification.request.identifier.split(separator: ".").dropFirst().first.flatMap { ReminderPrefs.Kind(rawValue: String($0)) }
        await MainActor.run { tab = kind?.tab }
    }
}
