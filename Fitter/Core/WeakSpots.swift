import Foundation

/// How hungry you were before eating. 0 is saved when you skip the question.
enum Hunger: Int, CaseIterable, Identifiable {
    case fine = 1, hungry, starving
    var id: Int { rawValue }
    var name: String { switch self { case .fine: "Fine"; case .hungry: "Hungry"; case .starving: "Starving" } }
}

enum DayPart: Int, CaseIterable {
    case morning, noon, afternoon, evening, night
    init(hour: Int) { self = switch hour { case 4..<11: .morning; case 11..<15: .noon; case 15..<18: .afternoon; case 18..<22: .evening; default: .night } }
    var name: String { switch self { case .morning: "morning"; case .noon: "lunchtime"; case .afternoon: "afternoon"; case .evening: "evening"; case .night: "late night" } }
    /// Minutes after midnight, an hour before it starts.
    var warnAt: Int { switch self { case .morning: 7 * 60; case .noon: 10 * 60; case .afternoon: 14 * 60; case .evening: 17 * 60; case .night: 21 * 60 } }
    /// The hour it is over.
    var ends: Int { switch self { case .morning: 11; case .noon: 15; case .afternoon: 18; case .evening: 22; case .night: 24 } }
}

/// Everything logged within 45 minutes of each other.
struct Meal {
    var entries: [FoodEntry]
    var date: Date { entries[0].date }
    var kcal: Double { entries.reduce(0) { $0 + $1.kcal } }
    var protein: Double { entries.reduce(0) { $0 + $1.protein } }
    var hunger: Hunger? { entries.lazy.compactMap { $0.hunger.flatMap(Hunger.init) }.first }
    var asked: Bool { entries.contains { $0.hunger != nil } }
    var name: String { entries.max { $0.kcal < $1.kcal }?.name ?? "" }
    var part: DayPart { DayPart(hour: Calendar.current.component(.hour, from: date)) }

    /// Food added to an earlier day is stamped exactly noon, so nobody knows when it was eaten.
    static func timed(_ d: Date) -> Bool {
        let c = Calendar.current.dateComponents([.hour, .minute, .second], from: d)
        return !(c.hour == 12 && c.minute == 0 && c.second == 0)
    }

    static func group(_ foods: [FoodEntry]) -> [Meal] {
        var out: [Meal] = []
        for f in foods.sorted(by: { $0.date < $1.date }) where timed(f.date) {
            if let last = out.last?.entries.last, f.date.timeIntervalSince(last.date) <= 45 * 60, Calendar.current.isDate(f.date, inSameDayAs: last.date) { out[out.count - 1].entries.append(f) } else { out.append(Meal(entries: [f])) }
        }
        return out
    }

    /// The meal to ask about: eaten in the last three hours, and not asked yet.
    static func open(_ foods: [FoodEntry], now: Date) -> Meal? {
        guard let m = group(foods.filter { Calendar.current.isDate($0.date, inSameDayAs: now) && $0.date <= now }).last, !m.asked,
              now.timeIntervalSince(m.entries.last!.date) < 3 * 3600 else { return nil }
        return m
    }
}

/// When you eat over your target, and what hunger has to do with it. Worked out on the phone.
struct WeakSpots {
    static let window = 56, minDays = 14, minOver = 3

    struct Spot: Equatable {
        /// Calendar weekdays, 1 is Sunday. Empty means any day.
        var weekdays: Set<Int>
        var part: DayPart?
        func covers(_ day: Date) -> Bool { weekdays.isEmpty || weekdays.contains(Calendar.current.component(.weekday, from: day)) }

        var name: String {
            let day = weekdays.count == 2 ? "weekend" : weekdays.first.map { Calendar.current.weekdaySymbols[$0 - 1] }
            switch (day, part) {
            case (let d?, .night?): return d == "weekend" ? "Late on weekends" : "Late on \(d)s"
            case (let d?, let p?): return "\(d.prefix(1).uppercased() + d.dropFirst()) \(p.name)s"
            case (let d?, nil): return "\(d.prefix(1).uppercased() + d.dropFirst())s"
            case (nil, .night?): return "Late nights"
            case (nil, let p?): return "\(p.name.prefix(1).uppercased() + p.name.dropFirst())s"
            case (nil, nil): return ""
            }
        }
        /// What to do about it. Never eating less earlier: that makes it worse.
        var plans: [String] {
            switch part {
            case .evening, .night: ["Eat 30 g of protein at lunch and again at dinner.", "If I want more after dinner, I have skyr first.", "I plan one treat of 300 kcal, on a plate, not from the pack."]
            case .afternoon: ["Eat 30 g of protein at lunch.", "I have a protein shake ready at 3 pm.", "If I want a snack, I eat fruit and skyr first."]
            case .morning, .noon: ["I decide what I eat the evening before.", "Start with 30 g of protein.", "Eat at a table, not on the go."]
            case nil: ["Eat 30 g of protein at every meal.", "I pick the meals for that day the evening before.", "I plan one treat of 300 kcal, on a plate, not from the pack."]
            }
        }
    }

    struct Fact: Equatable { var title: String; var text: String }

    /// Finished days with enough food logged to judge them.
    let days: [Date: Double]
    let limit: Double
    let taps: Int
    let spot: Spot?
    let evidence: [(String, String)]
    let facts: [Fact]

    var over: Set<Date> { Set(days.filter { $0.value > limit }.keys) }
    var enough: Bool { days.count >= Self.minDays }

    init(foods: [FoodEntry], full: [Date: Double], target: Double, today: Date) {
        let cal = Calendar.current
        let first = cal.date(byAdding: .day, value: -Self.window, to: today)!
        let days = full.filter { $0.key >= first && $0.key < today }
        self.days = days
        // 10% is within the error of any food log.
        limit = target * 1.1
        let over = Set(days.filter { $0.value > target * 1.1 }.keys)
        let recent = foods.filter { $0.date >= first && $0.date < today.addingTimeInterval(86400) }
        let meals = Meal.group(recent)
        taps = meals.filter { $0.hunger != nil }.count

        var weekdays: Set<Int> = [], part: DayPart?, evidence: [(String, String)] = []
        if days.count >= Self.minDays, over.count >= Self.minOver, days.count - over.count >= 5 {
            // Which days? One weekday or the weekend, if it's very unlikely to be chance.
            func weekday(_ d: Date) -> Int { cal.component(.weekday, from: d) }
            typealias Group = (set: Set<Int>, hit: Int, n: Int, p: Double)
            var groups: [Group] = []
            for set in (1...7).map({ Set([$0]) }) + [Set([1, 7])] {
                let n = days.keys.filter { set.contains(weekday($0)) }.count, hit = over.filter { set.contains(weekday($0)) }.count
                if n >= 3, Double(hit) / Double(n) >= 0.6 { groups.append((set, hit, n, Stats.chance(hit: hit, of: n, allHits: over.count, all: days.count))) }
            }
            let best = groups.min { ($0.p, $0.set.count) < ($1.p, $1.set.count) }
            if let b = best, b.p < 0.01 {
                weekdays = b.set
                evidence += [("Over on \(b.set.count == 2 ? "weekend days" : cal.weekdaySymbols[b.set.first! - 1] + "s")", "\(b.hit) of \(b.n)"), ("Over on other days", "\(over.count - b.hit) of \(days.count - b.n)")]
            }
            // What time? Where the extra calories are, next to days that went fine.
            let unknown = Set(recent.filter { !Meal.timed($0.date) }.map { cal.startOfDay(for: $0.date) })
            let known = days.keys.filter { !unknown.contains($0) }
            var sums: [Date: [DayPart: Double]] = [:]
            for m in meals { sums[cal.startOfDay(for: m.date), default: [:]][m.part, default: 0] += m.kcal }
            func kcal(_ p: DayPart, _ bad: Bool) -> [Double] { known.filter { over.contains($0) == bad }.map { sums[$0]?[p] ?? 0 } }
            let gaps = DayPart.allCases.map { p -> (part: DayPart, gap: Double, t: Double) in
                let a = kcal(p, true), b = kcal(p, false)
                return (p, Stats.mean(a) - Stats.mean(b), Stats.t(a, b))
            }
            let total = gaps.reduce(0) { $0 + max(0, $1.gap) }
            if known.filter(over.contains).count >= Self.minOver, known.filter({ !over.contains($0) }).count >= 5,
               let g = gaps.max(by: { $0.gap < $1.gap }), g.gap >= 150, g.gap >= total * 0.5, g.t >= 2.5 {
                part = g.part
                evidence += [("\(g.part.name.prefix(1).uppercased() + g.part.name.dropFirst()), days over", "\(Stats.mean(kcal(g.part, true)).whole) kcal"), ("The same on other days", "\(Stats.mean(kcal(g.part, false)).whole) kcal")]
            }
        }
        spot = weekdays.isEmpty && part == nil ? nil : Spot(weekdays: weekdays, part: part)
        self.evidence = evidence
        facts = Self.facts(meals.filter { $0.date < today })
    }

    /// Dinner is bigger and comes after a longer wait, so meals are only compared with meals at the same time of day.
    private static func facts(_ meals: [Meal]) -> [Fact] {
        func level(_ rows: [(part: DayPart, yes: Bool, value: Double)]) -> (gap: Double, sure: Bool) {
            let usual = Dictionary(grouping: rows, by: \.part).mapValues { Stats.mean($0.map(\.value)) }
            let a = rows.filter(\.yes).map { $0.value - usual[$0.part]! }, b = rows.filter { !$0.yes }.map { $0.value - usual[$0.part]! }
            return (Stats.mean(a) - Stats.mean(b), a.count >= 5 && b.count >= 5 && abs(Stats.t(a, b)) >= 2.5)
        }
        var out: [Fact] = []
        let rated = meals.compactMap { m in m.hunger.map { (m, $0) } }
        let size = level(rated.map { ($0.0.part, $0.1 == .starving, $0.0.kcal) })
        if size.sure, size.gap >= 150 { out.append(Fact(title: "Starving costs you", text: "You eat about \(((size.gap / 10).rounded() * 10).whole) kcal more in a meal when you start it starving.")) }

        // How hungry you are at the next meal shows how long this one lasted.
        let pairs = zip(meals, meals.dropFirst()).compactMap { a, b -> (meal: Meal, next: Double)? in
            guard let h = b.hunger, Calendar.current.isDate(a.date, inSameDayAs: b.date), (2...9).contains(b.date.timeIntervalSince(a.date) / 3600) else { return nil }
            return (a, Double(h.rawValue))
        }
        let filling = level(pairs.map { ($0.meal.part, $0.meal.protein >= 30, $0.next) })
        if filling.sure, filling.gap <= -0.4 { out.append(Fact(title: "Protein works for you", text: "After a meal with 30 g of protein or more, you're clearly less hungry at the next one.")) }
        let usual = Stats.mean(pairs.map(\.next))
        let best = Dictionary(grouping: pairs) { $0.meal.name }.filter { $0.value.count >= 4 }.map { ($0.key, $0.value.count, Stats.mean($0.value.map(\.next))) }.min { ($0.2, $0.0) < ($1.2, $1.0) }
        if let b = best, b.2 <= usual - 0.4 { out.append(Fact(title: "Keeps you full", text: "\(b.0), so far. You were less hungry than usual after it, \(b.1) times.")) }
        return out
    }

    /// Days over in the weak spot before and since you chose a plan.
    func progress(_ spot: Spot, since: Date) -> (before: (Int, Int), after: (Int, Int)) {
        func count(_ d: [Date]) -> (Int, Int) { (d.filter(over.contains).count, d.count) }
        let all = days.keys.filter(spot.covers), start = Calendar.current.startOfDay(for: since)
        return (count(all.filter { $0 < start }), count(all.filter { $0 >= start }))
    }
}

enum Stats {
    static func mean(_ v: [Double]) -> Double { v.isEmpty ? 0 : v.reduce(0, +) / Double(v.count) }
    private static func spread(_ v: [Double]) -> Double { let m = mean(v); return v.count < 2 ? 0 : v.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(v.count - 1) / Double(v.count) }
    /// How many times its own noise a difference is (Welch).
    static func t(_ a: [Double], _ b: [Double]) -> Double {
        guard a.count > 1, b.count > 1 else { return 0 }
        let gap = mean(a) - mean(b), noise = (spread(a) + spread(b)).squareRoot()
        return noise > 0 ? gap / noise : gap == 0 ? 0 : gap > 0 ? 99 : -99
    }
    /// The chance of at least this many hits in one group if they were spread at random (Fisher).
    static func chance(hit: Int, of n: Int, allHits: Int, all: Int) -> Double {
        func c(_ n: Int, _ k: Int) -> Double { k < 0 || k > n ? -.infinity : lgamma(Double(n + 1)) - lgamma(Double(k + 1)) - lgamma(Double(n - k + 1)) }
        guard hit <= min(n, allHits) else { return 0 }
        return (hit...min(n, allHits)).reduce(0) { $0 + exp(c(allHits, $1) + c(all - allHits, n - $1) - c(all, n)) }
    }
}
