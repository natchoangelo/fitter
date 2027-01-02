import Foundation
import SwiftData
import Testing
@testable import Fitter

private let cal = Calendar.current
/// May 2026. The 11th is a Monday.
private func at(_ d: Int, _ h: Int = 12, _ m: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 5, day: d, hour: h, minute: m))! }

@MainActor struct RepeatTests {
    private func food(_ name: String, _ d: Int, _ h: Int, kcal: Double = 100) -> FoodEntry { FoodEntry(date: at(d, h), name: name, kcal: kcal, protein: 1) }

    @Test func oftenAndThisTimeOfDayComeFirst() {
        let all = [food("Oats", 10, 8), food("Oats", 11, 8), food("Steak", 11, 20), food("Steak", 12, 20), food("Cake", 12, 15)]
        #expect(Repeats.likely(all, on: at(13), now: at(13, 8)).map(\.name) == ["Oats", "Steak", "Cake"])
        #expect(Repeats.likely(all, on: at(13), now: at(13, 20)).first?.name == "Steak")
    }

    @Test func usesTheNewestNumbersAndSkipsWhatIsListed() {
        let all = [food("Oats", 10, 8, kcal: 300), food("oats ", 12, 8, kcal: 350), food("Tea", 13, 7), food("Old", 1, 8)]
        let r = Repeats.likely(all, on: at(13), now: at(13, 8))
        #expect(r.map(\.kcal).first == 350 && !r.contains { $0.name == "Tea" })
        #expect(Repeats.likely([food("Old", 1, 8)], on: at(13), now: at(13).addingTimeInterval(60 * 86400)).isEmpty)
        #expect(Repeats.likely([], on: at(13), now: at(13)).isEmpty)
    }

    @Test func midnightSnacksAreCloseInTime() {
        let all = [food("Chips", 12, 23), food("Salad", 12, 12)]
        #expect(Repeats.likely(all, on: at(14), now: at(14, 0)).first?.name == "Chips")
    }
}

struct FoodFactsTests {
    @Test func checkDigitCatchesTypingMistakes() {
        for ok in ["3017620422003", "5449000000996", "96385074"] { #expect(FoodFacts.valid(ok)) }
        for bad in ["3017620422004", "0317620422003", "", "0000000000000", "301762042200", "30176204220a3", "٣٠١٧٦٢٠٤٢٢٠٠٣"] { #expect(!FoodFacts.valid(bad), "\(bad)") }
    }

    private func parse(_ product: String) throws -> Product { try FoodFacts.parse(Data(#"{"status":1,"product":\#(product)}"#.utf8)) }

    @Test func readsAProductAndOnePieceOfTen() throws {
        let p = try parse(#"{"product_name":"Biscuits","brands":"A, B","product_quantity":"250","product_quantity_unit":"g","serving_quantity":30,"nutriments":{"energy-kcal_100g":480,"proteins_100g":"8","carbohydrates_100g":60,"fat_100g":22}}"#)
        #expect(p == Product(name: "Biscuits", brand: "A", unit: "g", kcal: 480, protein: 8, carbs: 60, fat: 22, pack: 250, serving: 30))
        #expect(p.share(eaten: 1, of: 10) == 25)
        #expect(p.share(eaten: 1, of: 0) == nil)
        #expect(p.usual == 30)
    }

    @Test func countsTheServingsInAPack() {
        func servings(_ pack: Double?, _ serving: Double?) -> Double? { Product(name: "", brand: "", unit: "g", kcal: 1, pack: pack, serving: serving).servings }
        #expect(servings(400, 57) == 7)
        #expect(servings(250, 25) == 10)
        #expect(servings(400, 30) == nil, "13.3 isn't a number of pieces")
        #expect(servings(330, 330) == nil)
        #expect(servings(nil, 57) == nil && servings(400, nil) == nil)
    }

    @Test func copesWithGaps() throws {
        let p = try parse(#"{"product_name":"","brands":"Cola","product_quantity":330,"product_quantity_unit":"ml","nutriments":{"energy-kj_100g":180}}"#)
        #expect(p.name == "Cola" && p.unit == "ml" && p.kcal.rounded() == 43 && p.protein == nil && p.usual == 100)
        #expect(throws: FoodFactsError.noCalories) { try parse(#"{"product_name":"X","nutriments":{}}"#) }
        #expect(throws: FoodFactsError.noCalories) { try parse(#"{"product_name":"X","nutriments":{"energy-kcal_100g":5000}}"#) }
        #expect(throws: FoodFactsError.unknown) { try FoodFacts.parse(Data(#"{"status":0}"#.utf8)) }
    }
}

@MainActor struct ReminderTests {
    private func coach(_ now: Date, weighed: Date? = nil, ate: Date? = nil, trained: Date? = nil) -> Coach {
        let p = Profile(born: at(1), sex: .male, heightCm: 180, startKg: 95, activity: .light, pace: .steady)
        p.created = at(1)
        return Coach(profile: p, weighIns: weighed.map { [WeighIn(date: $0, kg: 95)] } ?? [], foods: ate.map { [FoodEntry(date: $0, name: "X", kcal: 500, protein: 1)] } ?? [],
                     workouts: trained.map { [WorkoutLog(date: $0, planID: "A", seconds: 600)] } ?? [], measurements: [], now: now)
    }
    private var on: ReminderPrefs { var p = ReminderPrefs(); for k in ReminderPrefs.Kind.allCases { p[k].on = true }; return p }
    private func today(_ c: Coach) -> [ReminderPrefs.Kind] { Reminder.plan(c, on, tone: .brutal, days: 1).map(\.kind) }

    @Test func offUntilYouTurnThemOn() { #expect(Reminder.plan(coach(at(11, 6)), ReminderPrefs(), tone: .brutal).isEmpty) }

    @Test func doneThingsStayQuiet() {
        #expect(today(coach(at(11, 6))) == [.weigh, .train, .dinner])
        #expect(today(coach(at(11, 7), weighed: at(11, 7))) == [.train, .dinner])
        #expect(today(coach(at(11, 17), trained: at(11, 16))) == [.dinner])
        #expect(today(coach(at(11, 19), ate: at(11, 12))) == [.dinner], "Lunch isn't dinner")
        #expect(today(coach(at(11, 19), ate: at(11, 18, 30))).isEmpty)
        #expect(today(coach(at(17, 6))) == [.weigh, .dinner], "Sunday is a rest day")
    }

    @Test func twoWeeksFitWithinTheSystemLimit() {
        let all = Reminder.plan(coach(at(11, 6)), on, tone: .firm)
        #expect(all.count == 14 * 2 + 12 && all.count <= 64)
        #expect(Set(all.map(\.id)).count == all.count && all.allSatisfy { $0.date > at(11, 6) && !$0.text.isEmpty })
    }

    @Test func prefsSurviveSaving() {
        var p = on
        p[.train].minute = 1439; p[.dinner].on = false
        #expect(ReminderPrefs(rawValue: p.rawValue) == p)
        #expect(ReminderPrefs(rawValue: "nonsense,weigh:1:99999") == ReminderPrefs())
    }

    @Test func toneIsRespected() {
        for k in ReminderPrefs.Kind.allCases { for t in Tone.allCases { #expect(!Reminder.lines(k, t, it: "walk").isEmpty) } }
        let calm = ReminderPrefs.Kind.allCases.flatMap { Reminder.lines($0, .off, it: "workout") + Reminder.lines($0, .firm, it: "workout") }.joined().lowercased()
        for w in ["damn", "ass.", "bastard", "shit"] { #expect(!calm.contains(w)) }
    }
}
