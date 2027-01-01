import Foundation
import Testing
@testable import Fitter

// Uses a made-up person, not real data.
struct EngineTests {
    let cal = Calendar(identifier: .gregorian)
    let day0 = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 1, day: 5))!
    func day(_ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: day0)! }

    @Test func restingBurnMatchesFormula() {
        #expect(Engine.restingBurn(kg: 90, cm: 180, age: 40, sex: .male) == 1830)
        #expect(Engine.restingBurn(kg: 70, cm: 165, age: 30, sex: .female) == 1420.25)
    }

    @Test func targetAndExpectedLossAgree() {
        let target = Engine.calorieTarget(burn: 2750, kgPerWeek: 0.5, sex: .male)
        #expect(target == 2200)
        #expect(abs(Engine.kgPerWeek(burn: 2750, intake: target) - 0.5) < 0.001)
    }

    @Test func targetNeverGoesUnderFloor() {
        #expect(Engine.calorieTarget(burn: 1900, kgPerWeek: 0.75, sex: .male) == 1700)
        #expect(Engine.calorieTarget(burn: 1500, kgPerWeek: 0.75, sex: .female) == 1400)
    }

    @Test func inclineAboutDoublesWalkingBurn() {
        let flat = Engine.walkKcal(kg: 100, kmh: 5, incline: 0, minutes: 30)
        let hill = Engine.walkKcal(kg: 100, kmh: 5, incline: 10, minutes: 30)
        #expect(abs(flat - 177.5) < 0.1)
        #expect(abs(hill - 402.5) < 0.1)
    }

    @Test func trendIgnoresOneDaySpike() {
        let t = Engine.trend([DayValue(day: day(0), value: 90), DayValue(day: day(1), value: 92)], calendar: cal)
        #expect(abs(t.last!.value - 90.3) < 0.001)
    }

    @Test func measuredBurnRecoversTheTruth() throws {
        // Eats 2200, loses 0.07 kg a day, so really burns 2200 + 539.
        let w = (0...28).map { DayValue(day: day($0), value: 95 - 0.07 * Double($0)) }
        let f = (0...28).map { DayValue(day: day($0), value: 2200) }
        let burn = try #require(Engine.measuredBurn(weights: w, intake: f, formula: 2600, resting: 1800, calendar: cal))
        #expect(abs(burn - 2739) < 1)
    }

    @Test func measuredBurnWaitsForEnoughData() {
        let w = (0...10).map { DayValue(day: day($0), value: 95) }
        let f = (0...10).map { DayValue(day: day($0), value: 2200) }
        #expect(Engine.measuredBurn(weights: w, intake: f, formula: 2600, resting: 1800, calendar: cal) == nil)
        // Long enough, but most days are half logged.
        let w2 = (0...28).map { DayValue(day: day($0), value: 95) }
        let f2 = (0...28).map { DayValue(day: day($0), value: 400) }
        #expect(Engine.measuredBurn(weights: w2, intake: f2, formula: 2600, resting: 1800, calendar: cal) == nil)
    }

    @Test func projectionSlowsDownAsWeightFalls() throws {
        let burn: (Double) -> Double = { Engine.restingBurn(kg: $0, cm: 180, age: 40, sex: .male) * 1.45 }
        let days = try #require(Engine.days(from: 100, to: 85, intake: 2200, burnAt: burn))
        let straightLine = 15 * 7700 / (burn(100) - 2200)
        #expect(Double(days) > straightLine)
        #expect(Engine.days(from: 85, to: 60, intake: 2200, burnAt: burn) == nil)
    }

    @Test func bodyFatIsPlausible() throws {
        let bf = try #require(Engine.bodyFat(sex: .male, cm: 180, waist: 90, neck: 40, hips: nil))
        #expect((17...20).contains(bf))
        #expect(Engine.bodyFat(sex: .male, cm: 180, waist: 38, neck: 40, hips: nil) == nil)
    }

    @Test func streakAllowsTodayToBeOpen() {
        let days: Set<Date> = [1, 2, 3].map { cal.startOfDay(for: day($0)) }.reduce(into: []) { $0.insert($1) }
        #expect(Engine.streak(days, today: day(3), calendar: cal) == 3)
        #expect(Engine.streak(days, today: day(4), calendar: cal) == 3)
        #expect(Engine.streak(days, today: day(5), calendar: cal) == 0)
    }

    @Test func weightGoesUpOnlyWhenEarned() {
        let full = Array(repeating: SetLog(exercise: "x", kg: 10, reps: 12), count: 3)
        #expect(Engine.nextWeight(last: full, topReps: 12, sets: 3, step: 2) == 12)
        var missed = full
        missed[2].reps = 9
        #expect(Engine.nextWeight(last: missed, topReps: 12, sets: 3, step: 2) == 10)
        #expect(Engine.nextWeight(last: [], topReps: 12, sets: 3, step: 2) == nil)
    }

    @Test func everyPlannedExerciseExists() {
        for s in Plan.strength {
            for id in s.gym + s.home { #expect(Exercise.byID[id] != nil, "\(id)") }
        }
    }

    @Test func mealIdeasHaveConsistentMacros() {
        for m in MealIdea.all {
            for i in m.items {
                let fromMacros = i.protein * 4 + i.carbs * 4 + i.fat * 9
                #expect(abs(fromMacros - i.kcal) <= max(25, i.kcal * 0.15), "\(m.name): \(i.name)")
            }
        }
    }
}
