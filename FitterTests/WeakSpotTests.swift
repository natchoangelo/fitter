import Foundation
import Testing
@testable import Fitter

// Made-up food logs.
@MainActor struct WeakSpotTests {
    let cal = Calendar.current
    /// A Friday.
    var today: Date { cal.date(from: DateComponents(year: 2026, month: 5, day: 15))! }
    private func at(_ ago: Int, _ h: Int, _ m: Int = 20) -> Date { cal.date(bySettingHour: h, minute: m, second: 0, of: cal.date(byAdding: .day, value: -ago, to: today)!)! }

    private func food(_ d: Date, _ kcal: Double, _ name: String = "Food", protein: Double = 20, hunger: Int? = nil) -> FoodEntry {
        let e = FoodEntry(date: d, name: name, kcal: kcal, protein: protein); e.hunger = hunger; return e
    }
    private func spots(_ foods: [FoodEntry]) -> WeakSpots {
        let full = foods.reduce(into: [Date: Double]()) { $0[cal.startOfDay(for: $1.date), default: 0] += $1.kcal }.filter { $0.key < today && $0.value > 1000 }
        return WeakSpots(foods: foods, full: full, target: 2000, today: today)
    }
    /// Three meals a day. `dinner` gets the number of days ago.
    private func weeks(_ days: Int, dinner: (Int) -> Double, dinnerHour: Int = 19) -> [FoodEntry] {
        var out: [FoodEntry] = []
        for d in 1...days {
            let breakfast: Double = 400 + Double(d % 3) * 20
            let lunch: Double = 700 - Double(d % 4) * 20
            let evening: Double = dinner(d) + Double(d % 5) * 15
            out += [food(at(d, 8), breakfast), food(at(d, 13), lunch), food(at(d, dinnerHour), evening)]
        }
        return out
    }

    @Test func findsFridayEvenings() {
        let s = spots(weeks(42) { $0 % 7 == 0 ? 1700 : 800 })
        #expect(s.spot == .init(weekdays: [6], part: .evening))
        #expect(s.spot?.name == "Friday evenings")
        #expect(s.evidence.first?.1 == "6 of 6")
        #expect(s.spot?.covers(today) == true && s.spot?.covers(at(1, 9)) == false)
    }

    @Test func findsWeekends() {
        let s = spots(weeks(42) { [5, 6].contains($0 % 7) ? 1700 : 800 }) // 15 May minus 5 and 6 is Sunday and Saturday
        #expect(s.spot?.weekdays == [1, 7])
        #expect(s.spot?.name == "Weekend evenings")
    }

    @Test func aTimeWithoutAWeekday() {
        let s = spots(weeks(40) { $0 % 5 == 0 ? 1700 : 800 })
        #expect(s.spot == .init(weekdays: [], part: .evening))
        #expect(s.spot?.name == "Evenings")
    }

    @Test func saysNothingTooEarlyOrWithoutAPattern() {
        #expect(spots(weeks(10) { $0 % 2 == 0 ? 1700 : 800 }).spot == nil)
        #expect(spots(weeks(42) { _ in 800 }).spot == nil)
        // Over on two days in six weeks.
        #expect(spots(weeks(42) { [7, 14].contains($0) ? 1700 : 800 }).spot == nil)
        #expect(spots([]).spot == nil)
    }

    /// Random eating must hardly ever look like a weekday pattern.
    @Test func chanceRarelyLooksLikeAWeekday() {
        var seed: UInt64 = 7
        func random() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 33) / Double(1 << 31) }
        let runs = 300
        let wrong = (0..<runs).filter { _ in !(spots((1...42).map { food(at($0, 12, 0), random() < 0.3 ? 2500 : 1800) }).spot?.weekdays.isEmpty ?? true) }.count
        #expect(Double(wrong) / Double(runs) < 0.05, "\(wrong) of \(runs)")
    }

    @Test func foodAddedLaterHasNoTime() {
        // Everything stamped noon: the weekday is known, the time isn't.
        let s = spots((1...42).map { food(at($0, 12, 0), $0 % 7 == 0 ? 2800 : 1800) })
        #expect(s.spot == .init(weekdays: [6], part: nil))
        #expect(s.spot?.name == "Fridays")
    }

    @Test func hungerFacts() {
        // Skyr mornings lead to a calm lunch. Starving dinners are bigger.
        var foods: [FoodEntry] = []
        for d in 1...40 {
            let skyr = d % 2 == 0, starving = d % 3 == 0
            let lunch: Double = 700 + Double(d % 4) * 10
            let dinner: Double = (starving ? 1000 : 700) + Double(d % 5) * 10
            foods.append(food(at(d, 8), 400, skyr ? "Skyr" : "Croissant", protein: skyr ? 35 : 8, hunger: 1))
            foods.append(food(at(d, 13), lunch, "Lunch", hunger: skyr ? 1 : 2 + d % 4 / 3))
            foods.append(food(at(d, 19), dinner, "Dinner", hunger: starving ? 3 : 2))
        }
        let f = spots(foods).facts
        #expect(f.map(\.title) == ["Starving costs you", "Protein works for you", "Keeps you full"])
        #expect(f.last?.text.hasPrefix("Skyr") == true)
        // Dinner is always bigger and hungrier than breakfast. That alone says nothing.
        let plain = (1...40).flatMap { [food(at($0, 8), 300, "Breakfast", protein: 40, hunger: 1), food(at($0, 19), 1200, "Dinner", hunger: 3)] }
        #expect(!spots(plain).facts.contains { $0.title != "Keeps you full" })
    }

    @Test func asksOncePerMeal() {
        let now = today.addingTimeInterval(13.5 * 3600)
        func t(_ h: Double) -> Date { today.addingTimeInterval(h * 3600) }
        #expect(Meal.open([food(t(13), 500), food(t(13.3), 90)], now: now)?.entries.count == 2)
        #expect(Meal.open([food(t(13), 500, hunger: 2), food(t(13.3), 90)], now: now) == nil, "Dessert belongs to lunch")
        #expect(Meal.open([food(t(13), 500, hunger: 0)], now: now) == nil, "Skipped")
        #expect(Meal.open([food(t(8), 500)], now: now) == nil, "Too long ago")
        #expect(Meal.open([food(at(1, 13), 500)], now: now) == nil)
    }

    @Test func warnsOnlyBeforeTheWeakSpot() {
        let p = Profile(born: cal.date(from: DateComponents(year: 1985, month: 1, day: 1))!, sex: .male, heightCm: 180, startKg: 95, activity: .light, pace: .steady)
        p.created = at(42, 8)
        let c = Coach(profile: p, weighIns: [], foods: weeks(42) { $0 % 7 == 0 ? 2400 : 800 }, workouts: [], measurements: [], now: today.addingTimeInterval(9 * 3600))
        let plan = c.spots.spot?.plans.first ?? ""
        #expect(c.riskyToday)
        var on = ReminderPrefs(); on[.spot] = .init(on: true, minute: 17 * 60)
        let all = Reminder.plan(c, on, tone: .brutal, spotPlan: plan)
        #expect(all.map { cal.component(.weekday, from: $0.date) } == [6, 6])
        #expect(all.first?.text.hasSuffix(plan) == true)
        #expect(Reminder.plan(c, on, tone: .brutal).isEmpty, "No plan, no warning")
        #expect(c.spots.progress(c.spots.spot!, since: at(10, 9)).after == (1, 1))
        #expect(c.spots.progress(c.spots.spot!, since: at(10, 9)).before == (5, 5))
    }
}
