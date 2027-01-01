import Foundation
import SwiftData
import Testing
@testable import Fitter

@MainActor struct TrainerTests {
    private func advice(_ areas: [String], usable: Bool = true) throws -> Advice {
        let points = areas.map { #"{"area":"\#($0)","seen":"s","how":"h"}"# }.joined(separator: ",")
        let text = #"{"usable":\#(usable),"problem":"","summary":"s","strengths":[],"body_fat_low":20,"body_fat_high":25,"focus":[\#(points)]}"#
        return try Trainer.parse(JSONSerialization.data(withJSONObject: ["stop_reason": "end_turn", "content": [["type": "text", "text": text]]]))
    }

    private func coach(_ reviews: [TrainerReview]) -> Coach {
        let p = Profile(born: Calendar.current.date(from: DateComponents(year: 1985, month: 1, day: 1))!, sex: .male, heightCm: 180, startKg: 95, activity: .light, pace: .steady)
        let m = Measurement()
        m.waist = 101; m.neck = 40
        return Coach(profile: p, weighIns: [WeighIn(date: .now, kg: 94)], foods: [FoodEntry(name: "Private lunch", kcal: 500, protein: 20)], workouts: [], measurements: [m], reviews: reviews)
    }

    @Test func everyMuscleGroupHasGymAndHomeExercises() {
        for f in Focus.allCases where f != .fat {
            #expect(f.exercises.allSatisfy { Exercise.byID[$0] != nil })
            #expect(Plan.strength.contains { !f.exercises.isDisjoint(with: $0.gym) }, "\(f) in the gym")
            #expect(Plan.strength.contains { !f.exercises.isDisjoint(with: $0.home) }, "\(f) at home")
        }
        // Every exercise belongs to exactly one group.
        for e in Exercise.all { #expect(Focus.allCases.filter { $0.exercises.contains(e.id) }.count == 1, "\(e.id)") }
    }

    @Test func focusAddsOneSetAndSessionsStayUnder40Minutes() {
        for day in Plan.strength {
            for home in [false, true] {
                let plain = Plan.exercises(day, home: home)
                #expect(plain.map(\.sets) == (home ? day.home : day.gym).map { Exercise.byID[$0]!.sets })
                for a in Focus.allCases { for b in Focus.allCases {
                    let more = Plan.exercises(day, home: home, focus: [a, b])
                    #expect(more.map(\.id) == plain.map(\.id))
                    #expect(zip(more, plain).allSatisfy { $0.sets - $1.sets == (a.exercises.union(b.exercises).contains($0.id) ? 1 : 0) })
                    #expect(Plan.minutes(more) <= 40, "\(day.id) \(a) \(b)")
                } }
            }
        }
    }

    @Test func onlyTheReviewYouAddedChangesThePlan() throws {
        let old = TrainerReview(date: .now.addingTimeInterval(-86400 * 30), advice: try advice(["chest"]))
        let new = TrainerReview(advice: try advice(["fat", "back", "core", "arms"]))
        #expect(coach([old, new]).focus.isEmpty)
        old.inPlan = true
        #expect(coach([old, new]).focus == [.chest])
        new.inPlan = true
        #expect(coach([old, new]).focus == [.back, .core], "Fat loss adds no sets, and two groups at most")
    }

    @Test func oddAnswersAreHandled() throws {
        #expect(try advice(["back", "back", "core"]).focus.map(\.area) == [.back, .core])
        #expect(throws: FoodAIError.self) { try advice([]) }
        #expect(throws: FoodAIError.self) { try advice(["ego"]) }
        #expect(try advice([], usable: false).usable == false)
        var a = try advice(["back"])
        #expect(a.bodyFat == 20...25)
        a.body_fat_low = 30
        #expect(a.bodyFat == nil)
        a.body_fat_low = 0; a.body_fat_high = 0
        #expect(a.bodyFat == nil)
    }

    @Test func theRequestHasDatedPhotosAndNoFood() throws {
        let day = Date(timeIntervalSince1970: 1_780_000_000)
        let facts = Trainer.facts(coach([]))
        #expect(facts.contains("Waist 101 cm, goal under 90 cm"))
        #expect(!facts.contains("lunch") && !facts.contains("1985"))
        let body = Trainer.body(photos: [.init(date: day, jpeg: Data([2])), .init(date: day.addingTimeInterval(-86400 * 9), jpeg: Data([1]))], facts: facts)
        #expect(JSONSerialization.isValidJSONObject(body))
        let content = try #require((body["messages"] as? [[String: Any]])?.first?["content"] as? [[String: Any]])
        #expect(content.map { $0["type"] as? String } == ["text", "image", "text", "image", "text"])
        #expect((content[1]["source"] as? [String: Any])?["data"] as? String == Data([1]).base64EncodedString(), "Oldest first")
    }

    /// Data saved before the trainer existed still opens.
    @Test func olderDatabaseOpens() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).store")
        do {
            let old = Schema([Profile.self, WeighIn.self, FoodEntry.self, BodyShot.self, Measurement.self, WorkoutLog.self])
            let c = ModelContext(try ModelContainer(for: old, configurations: ModelConfiguration(schema: old, url: url, cloudKitDatabase: .none)))
            c.insert(FoodEntry(name: "Soup", kcal: 300, protein: 10))
            try c.save()
        }
        let c = ModelContext(try ModelContainer(for: Store.schema, configurations: ModelConfiguration(schema: Store.schema, url: url, cloudKitDatabase: .none)))
        #expect(try c.fetch(FetchDescriptor<FoodEntry>()).map(\.name) == ["Soup"])
        c.insert(TrainerReview(advice: try advice(["back"])))
        try c.save()
        #expect(try c.fetch(FetchDescriptor<TrainerReview>()).first?.advice?.focus.first?.area == .back)
    }
}
