import Foundation

/// The nudges, each with its own switch and time.
struct ReminderPrefs: Equatable, RawRepresentable {
    enum Kind: String, CaseIterable, Identifiable {
        case weigh, train, dinner, spot
        /// The weak spot is switched on in its own screen, where its plan is.
        static let inSettings: [Kind] = [.weigh, .train, .dinner]
        var id: String { rawValue }
        var name: String { switch self { case .weigh: "Weigh in"; case .train: "Train"; case .dinner: "Log dinner"; case .spot: "Weak spot" } }
        /// Minutes after midnight.
        var usual: Int { switch self { case .weigh: 7 * 60 + 30; case .train: 18 * 60; case .dinner: 20 * 60 + 30; case .spot: 17 * 60 } }
        /// The tab a tap opens.
        var tab: Int { switch self { case .weigh: 0; case .train: 3; case .dinner: 1; case .spot: 0 } }
    }
    struct Slot: Equatable { var on = false; var minute: Int }
    var slots: [Kind: Slot] = Dictionary(uniqueKeysWithValues: Kind.allCases.map { ($0, Slot(minute: $0.usual)) })

    init() {}
    /// "weigh:1:450,train:0:1080"
    init?(rawValue: String) {
        for part in rawValue.split(separator: ",") {
            let p = part.split(separator: ":")
            if p.count == 3, let k = Kind(rawValue: String(p[0])), let m = Int(p[2]), (0..<1440).contains(m) { slots[k] = Slot(on: p[1] == "1", minute: m) }
        }
    }
    var rawValue: String { Kind.allCases.map { "\($0.rawValue):\(self[$0].on ? 1 : 0):\(self[$0].minute)" }.joined(separator: ",") }
    subscript(k: Kind) -> Slot {
        get { slots[k] ?? Slot(minute: k.usual) }
        set { slots[k] = newValue }
    }
}

struct Reminder: Equatable {
    var kind: ReminderPrefs.Kind
    var date: Date
    var text: String
    var id: String { "fitter.\(kind.rawValue).\(Int(date.timeIntervalSince1970))" }

    /// The next two weeks. Made again whenever something changes, so what you've done today stays quiet.
    static func plan(_ c: Coach, _ prefs: ReminderPrefs, tone: Tone, spotPlan: String = "", days: Int = 14) -> [Reminder] {
        let cal = Calendar.current
        return (0..<days).flatMap { n -> [Reminder] in
            guard let day = cal.date(byAdding: .day, value: n, to: c.today) else { return [] }
            return ReminderPrefs.Kind.allCases.compactMap { k in
                let s = prefs[k]
                guard s.on, let at = cal.date(bySettingHour: s.minute / 60, minute: s.minute % 60, second: 0, of: day), at > c.now else { return nil }
                var plan: String?
                switch k {
                case .weigh: if n == 0, c.todayKg != nil { return nil }
                case .dinner: if n == 0, let last = c.lastFood, last >= day.addingTimeInterval(17 * 3600) { return nil }
                case .spot:
                    guard let s = c.spots.spot, s.covers(day), s.plans.contains(spotPlan) else { return nil }
                    return Reminder(kind: k, date: at, text: lines(k, tone, walk: false)[0] + " Your plan: " + spotPlan)
                case .train:
                    plan = c.weekDays.firstIndex(of: day).map { c.weekPlan[$0] } ?? Plan.week[(cal.component(.weekday, from: day) + 5) % 7]
                    if plan == nil || !c.done(day).isEmpty { return nil }
                }
                let all = lines(k, tone, walk: plan == Plan.walkID)
                return Reminder(kind: k, date: at, text: all[(cal.ordinality(of: .day, in: .era, for: day) ?? 0) % all.count])
            }
        }
    }

    /// About doing the thing, never about eating less.
    static func lines(_ k: ReminderPrefs.Kind, _ tone: Tone, walk: Bool) -> [String] {
        let it = walk ? "walk" : "workout"
        switch (k, tone) {
        case (.weigh, .brutal): return ["Get on the damn scale.", "The scale won't bite. Get on it, coward.", "10 seconds on the scale. Even you can manage that.", "Scale. Now. Before breakfast."]
        case (.weigh, .firm): return ["Time to weigh in. Before breakfast is best.", "One more point for your trend line."]
        case (.weigh, .off): return ["Time to weigh in."]
        case (.train, .brutal): return ["Get off your ass. Your \(it) is waiting.", "No \(it) yet, you lazy bastard. Shoes on.", "Stop bullshitting. Go do the \(it).", "One \(it). Less whining. Go."]
        case (.train, .firm): return ["Your \(it) is waiting. 20 minutes is enough.", "The day isn't over. Time for your \(it)."]
        case (.train, .off): return ["Today's \(it) is still open."]
        case (.dinner, .brutal): return ["What did you eat? Be honest, you sneaky bastard.", "Log your damn dinner.", "If you ate it, log it. All of it.", "Dinner doesn't count itself. Log it."]
        case (.dinner, .firm): return ["Log your dinner while you still remember it.", "One minute to finish today's food log."]
        case (.dinner, .off): return ["Time to log dinner."]
        case (.spot, .brutal): return ["Danger zone. Don't screw this one up."]
        case (.spot, .firm): return ["This is your tricky moment. You've got a plan."]
        case (.spot, .off): return ["A tricky moment is coming up."]
        }
    }
}
