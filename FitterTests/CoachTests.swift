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
        #expect(JSONSerialization.isValidJSONObject(FoodAI.body(jpeg: Data([1, 2, 3]), note: "fried")))
    }
}
