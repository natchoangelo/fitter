import Foundation
import Testing
import UIKit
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

    @Test func everyPlannedExerciseExists() {
        for s in Plan.strength {
            for id in s.gym + s.home { #expect(Exercise.byID[id] != nil, "\(id)") }
        }
    }

    @Test func mealIdeasHaveConsistentMacros() {
        for m in MealIdea.all {
            for i in m.items.map(\.item) {
                let fromMacros = i.protein * 4 + i.carbs * 4 + i.fat * 9
                #expect(abs(fromMacros - i.kcal) <= max(25, i.kcal * 0.15), "\(m.name): \(i.name)")
            }
        }
    }

    @Test func recipesAreComplete() {
        for m in MealIdea.all {
            #expect(UIImage(named: m.photo) != nil, "\(m.name) has no photo")
            #expect(m.minutes <= 15 && m.steps.count >= 2, "\(m.name)")
            #expect(Set(m.items.map(\.name)).count == m.items.count, "\(m.name)")
            // Every weight also has a measure without a scale.
            for i in m.items where i.amount.hasSuffix(" g") || i.amount.hasSuffix(" ml") { #expect(i.hand != nil, "\(m.name): \(i.name)") }
        }
        for h in Hand.allCases { #expect(UIImage(named: h.photo) != nil, "\(h)") }
    }

    @Test func handMeasures() {
        #expect(Hand.size("Cooked chicken", grams: 150) == "1½ palms")
        #expect(Hand.size("Chicken breast, raw", grams: 135) == "1 palm")
        #expect(Hand.size("Cooked rice", grams: 160) == "1 fist")
        #expect(Hand.size("Rice", grams: 125) == "a bit under 1 fist")
        #expect(Hand.size("Peanut butter", grams: 16) == "1 thumb", "Not butter, not nuts")
        #expect(Hand.size("Cottage cheese", grams: 220) == "1 fist", "Not cheese")
        #expect(Hand.size("Green beans", grams: 125) == "1 fist")
        #expect(Hand.size("Almonds", grams: 30) == "½ handful")
        #expect(Hand.size("Boiled potatoes", grams: 440) == "2 fists")
        // A hand says nothing useful about these.
        for name in ["Chicken soup", "Rice cakes", "Coconut milk", "Eggplant", "Chocolate", "Chicken with rice"] { #expect(Hand.size(name, grams: 150) == nil, "\(name)") }
        #expect(Hand.size("Cooked rice", grams: 10) == nil)
        #expect(Hand.size("Cooked rice", grams: 4000) == nil)
    }

    /// Published weights: portion guides for palm and thumb, USDA grams per cup for a fist.
    @Test(arguments: [
        ("Cooked chicken", 85.0...115), ("Tofu", 85...115), ("Cheddar", 14...15), ("Olive oil", 14...14), ("Cooked rice", 158...158), ("Cooked pasta", 140...140),
        ("Cooked lentils", 198...198), ("Cooked spinach", 180...180), ("Cherry tomatoes", 149...149), ("Mango", 165...165), ("Blueberries", 145...148),
        ("Yogurt", 227...245), ("Cottage cheese", 226...226), ("Baked potato", 220...220), ("Oats", 40...41),
    ]) func handWeightsMatchPublishedOnes(name: String, grams: ClosedRange<Double>) throws {
        let ours = try #require(Hand.food(name)).grams
        #expect(ours >= grams.lowerBound * 0.9 && ours <= grams.upperBound * 1.1, "\(name): \(ours)")
    }

    @Test func everyFoodInTheGuideFindsItself() {
        for f in Hand.foods { for w in f.words { #expect(Hand.food(w) == f, "\(w)") } }
    }
}
