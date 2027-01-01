import Foundation
import Testing
@testable import Fitter

// Made-up person: 30 days of logs, eating 2,200 and losing 0.07 kg a day.
@MainActor struct CoachTests {
    let cal = Calendar.current
    /// A Friday, so the week has started.
    var now: Date { cal.date(from: DateComponents(year: 2026, month: 5, day: 15, hour: 9))! }

    private func coach(todayKg: Double? = nil) -> Coach {
        let profile = Profile(born: cal.date(from: DateComponents(year: 1985, month: 1, day: 1))!, sex: .male, heightCm: 180, startKg: 95, activity: .light, pace: .steady)
        profile.created = cal.date(byAdding: .day, value: -30, to: now)!
        var weights: [WeighIn] = [], foods: [FoodEntry] = []
        for n in 1...30 {
            let day = cal.date(byAdding: .day, value: n - 31, to: now)!
            weights.append(WeighIn(date: day, kg: 95 - 0.07 * Double(n)))
            foods.append(FoodEntry(date: day, name: "Food", kcal: 2200, protein: 150))
        }
        if let todayKg { weights.append(WeighIn(date: now, kg: todayKg)) }
        return Coach(profile: profile, weighIns: weights, foods: foods, workouts: [], measurements: [], now: now)
    }

    @Test func oneOddWeighInMovesNeitherTargetNorPaper() {
        let normal = coach(), odd = coach(todayKg: 97)
        #expect(normal.measuredBurn != nil)
        #expect(odd.kg > normal.kg)
        #expect(odd.target == normal.target)
        #expect(odd.banked == normal.banked)
    }

    @Test func paperUsesTheFormulaAndNotTheScale() {
        let c = coach()
        // Formula burn stays between its value at the lightest and heaviest weight.
        let low = (Engine.restingBurn(kg: 92, cm: 180, age: 41, sex: .male) * Activity.light.rawValue - 2200) * 30
        let high = (Engine.restingBurn(kg: 95, cm: 180, age: 41, sex: .male) * Activity.light.rawValue - 2200) * 30
        #expect((low...high).contains(c.banked))
    }

    // MARK: First week

    /// Someone who set up the app at 9 pm, `now` being that same evening unless told otherwise.
    private func starter(_ day: Int, now: Int? = nil, weighIns: [Int] = []) -> Coach {
        func at(_ d: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 5, day: d, hour: 21))! }
        let p = Profile(born: cal.date(from: DateComponents(year: 1985, month: 1, day: 1))!, sex: .male, heightCm: 180, startKg: 95, activity: .light, pace: .steady)
        p.created = at(day)
        return Coach(profile: p, weighIns: weighIns.map { WeighIn(date: at($0), kg: 95) }, foods: [], workouts: [], measurements: [], now: at(now ?? day))
    }
    private func goals(_ c: Coach) -> [String: Int] { Dictionary(uniqueKeysWithValues: c.challenges.map { ($0.name, $0.goal) }) }

    // 11 May 2026 is a Monday.
    @Test func firstWeekGoalsFitTheDaysLeft() {
        let full = ["Train": 6, "Protein": 5, "Weigh in": 6, "Log food": 6]
        #expect(goals(starter(11)) == full, "Started on Monday: a normal week")
        #expect(goals(starter(13)) == ["Train": 4, "Protein": 4, "Weigh in": 4, "Log food": 4])
        #expect(goals(starter(15)) == ["Train": 2, "Protein": 2, "Weigh in": 3, "Log food": 3])
        #expect(goals(starter(17)) == ["Protein": 1, "Weigh in": 1, "Log food": 1], "Sunday is a rest day")
        #expect(goals(starter(15, now: 17)) == goals(starter(15)), "The goal stays put all week")
        #expect(goals(starter(15, now: 18)) == full, "Full goals from Monday")
        #expect(goals(coach()) == full)
    }

    @Test func firstWeekIsAlwaysPossibleAndCountsFromTheStart() {
        for d in 11...17 {
            let c = starter(d)
            #expect(c.challenges.allSatisfy { $0.goal <= c.budgetDays })
            #expect(c.weekBudget == c.target * Double(18 - d))
        }
        // Apple Health can bring in weigh-ins from before you started.
        let c = starter(15, weighIns: [12, 13, 14, 15])
        #expect(c.challenges.first { $0.name == "Weigh in" }?.done == 1)
    }
}

struct FoodAITests {
    private func reply(_ text: String, stop: String = "end_turn") throws -> Data {
        try JSONSerialization.data(withJSONObject: ["stop_reason": stop, "content": [["type": "thinking", "thinking": ""], ["type": "text", "text": text]]])
    }
    private let meal = #"{"is_food":true,"hidden":"cooking oil","items":[{"name":"Rice","grams":200,"kcal":260,"protein_g":5,"carbs_g":56,"fat_g":1},{"name":"Bad","grams":0,"kcal":10,"protein_g":0,"carbs_g":0,"fat_g":0}]}"#

    @Test func readsAnEstimateAndDropsImpossibleItems() throws {
        let r = try FoodAI.parse(reply(meal))
        #expect(r.items.map(\.name) == ["Rice"])
        #expect(r.hidden == "cooking oil")
    }

    @Test func refusedOrCutOffRepliesAreErrors() throws {
        #expect(throws: FoodAIError.self) { try FoodAI.parse(reply("", stop: "refusal")) }
        #expect(throws: FoodAIError.self) { try FoodAI.parse(reply(meal, stop: "max_tokens")) }
        #expect(throws: FoodAIError.self) { try FoodAI.parse(reply("not json")) }
    }

    @Test func requestIsValidJSON() {
        #expect(JSONSerialization.isValidJSONObject(FoodAI.body(photos: [Data([1, 2, 3]), Data([4])], note: "fried")))
    }
}
