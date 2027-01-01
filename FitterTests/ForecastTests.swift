import Foundation
import SwiftData
import Testing
@testable import Fitter

@MainActor struct ForecastTests {
    private let cal = Calendar.current
    private var now: Date { cal.date(from: DateComponents(year: 2026, month: 5, day: 15, hour: 12))! }

    private func foods(_ days: Int, kcal: Double = 2100) -> [FoodEntry] {
        (0...days).map { FoodEntry(date: cal.date(byAdding: .day, value: -$0, to: now)!, name: $0 == 0 ? "Today's snack" : "Pasta", kcal: $0 == 0 ? 300 : kcal, protein: 100) }
    }
    private func coach(_ foods: [FoodEntry], weighIns: Int = 20) -> Coach {
        let p = Profile(born: cal.date(from: DateComponents(year: 1985, month: 1, day: 1))!, sex: .male, heightCm: 180, startKg: 95, activity: .light, pace: .steady)
        let w = (0..<weighIns).map { WeighIn(date: cal.date(byAdding: .day, value: -$0, to: now)!, kg: 94) }
        return Coach(profile: p, weighIns: w, foods: foods, workouts: [WorkoutLog(date: cal.date(byAdding: .day, value: -1, to: now)!, planID: Plan.walkID, seconds: 1800)], measurements: [], now: now)
    }
    private func answer(_ points: [(Int, Double, Double, Double)], change: Double = 88) throws -> Forecast {
        let p = points.map { #"{"weeks":\#($0.0),"kg":\#($0.1),"low":\#($0.2),"high":\#($0.3)}"# }.joined(separator: ",")
        let text = #"{"headline":"h","points":[\#(p)],"reasons":["a","b","c","d"],"change":"x","change_kg":\#(change)}"#
        return try Forecaster.parse(JSONSerialization.data(withJSONObject: ["stop_reason": "end_turn", "content": [["type": "text", "text": text]]]), kg: 94)
    }

    @Test func mathsFollowsWhatYouEat() throws {
        let c = coach(foods(20))
        #expect(c.habit == 2100, "Today isn't finished, so it doesn't count")
        let less = try #require(c.projected(intake: 1900, days: 84)), same = try #require(c.projected(intake: c.burn, days: 84)), more = try #require(c.projected(intake: 3200, days: 84))
        #expect(less < same && same < more && more > c.kg)
        // Slower than a straight line, because the burn falls along the way.
        let first = try #require(c.projected(intake: 1900, days: 1))
        #expect(c.kg - less < (c.kg - first) * 84)
    }

    @Test func waitsForEnoughData() {
        #expect(coach(foods(20)).forecastNeeds == nil)
        #expect(coach(foods(4), weighIns: 3).forecastNeeds == "Needs 1 more full day of food and 1 more weigh-in")
        #expect(coach(foods(3)).habit == nil)
    }

    @Test func impossibleAnswersAreTurnedDown() throws {
        let good = try answer([(12, 89, 87, 91), (4, 92, 91, 93), (8, 90.5, 89, 92)])
        #expect(good.points.map(\.weeks) == [4, 8, 12] && good.reasons.count == 3)
        #expect(throws: FoodAIError.self) { try answer([(4, 92, 91, 93)]) }
        #expect(throws: FoodAIError.self) { try answer([(4, 80, 79, 81), (8, 78, 77, 79), (12, 76, 75, 77)]) }
        #expect(throws: FoodAIError.self) { try answer([(4, 92, 93, 94), (8, 90, 89, 92), (12, 89, 87, 91)]) }
        #expect(try answer([(4, 92, 91, 93), (8, 90, 89, 92), (12, 89, 87, 91)], change: 40).change.isEmpty)
    }

    @Test func oldForecastsCanBeChecked() throws {
        let f = try answer([(4, 92, 91, 93), (8, 90, 89, 92), (12, 89, 87, 91)])
        #expect(f.kg(after: 14, from: 94) == 93)
        #expect(f.kg(after: 42, from: 94) == 91)
        #expect(f.kg(after: 100, from: 94) == nil)
    }

    @Test func theDiaryIsCompleteAndNamesNobody() {
        let f = foods(20), c = coach(f), facts = Forecaster.facts(c, foods: f)
        #expect(facts.contains("2026-05-14 Thu: 2100 kcal, 100 g protein; scale 94.0 kg; walk 30 min"))
        #expect(facts.contains("2026-04-17 Fri: no food logged"))
        #expect(facts.contains("Pasta: 20 times, 42000 kcal in all"))
        #expect(!facts.contains("snack") && !facts.contains("1985") && !facts.contains("2026-05-15 Fri:"))
        #expect(JSONSerialization.isValidJSONObject(Forecaster.body(facts: facts)))
    }

    @Test func olderDatabaseOpens() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).store")
        do {
            let old = Schema([Profile.self, WeighIn.self, FoodEntry.self, BodyShot.self, Measurement.self, WorkoutLog.self, TrainerReview.self])
            let c = ModelContext(try ModelContainer(for: old, configurations: ModelConfiguration(schema: old, url: url, cloudKitDatabase: .none)))
            c.insert(WeighIn(date: now, kg: 94))
            try c.save()
        }
        let c = ModelContext(try ModelContainer(for: Store.schema, configurations: ModelConfiguration(schema: Store.schema, url: url, cloudKitDatabase: .none)))
        #expect(try c.fetch(FetchDescriptor<WeighIn>()).map(\.kg) == [94])
        c.insert(ForecastLog(date: now, kg: 94, forecast: try answer([(4, 92, 91, 93), (8, 90, 89, 92), (12, 89, 87, 91)])))
        try c.save()
        #expect(try c.fetch(FetchDescriptor<ForecastLog>()).first?.forecast?.points.last?.kg == 89)
    }
}
