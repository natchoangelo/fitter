import Foundation
import SwiftData
import Testing
@testable import Fitter

/// The app as it was before sets could say how many reps were left.
private enum Before {
    struct SetLog: Codable, Hashable { var exercise: String; var kg: Double; var reps: Int }
    @Model final class WorkoutLog {
        var date: Date = Date()
        var planID: String = ""
        var seconds: Double = 0
        var kcal: Double = 0
        var sets: [SetLog] = []
        init(sets: [SetLog]) { self.sets = sets }
    }
}

@MainActor struct ProgressTests {
    private let bench = Exercise.byID["bench"]! // 8–12 reps, from 8 kg, steps of 2
    private let now = Date(timeIntervalSince1970: 1_780_000_000)

    private func session(_ e: Exercise, _ kg: Double, _ reps: [Int], left: Int? = nil, daysAgo: Double = 3) -> Session {
        Session(date: now.addingTimeInterval(-daysAgo * 86400), sets: reps.map { SetLog(exercise: e.id, kg: kg, reps: $0, left: left) })
    }
    private func target(_ e: Exercise, _ past: Session...) -> Target { Progress.target(e, past: past, now: now) }

    @Test func firstTimeStartsLight() {
        let t = target(bench)
        #expect(t.call == .start && t.kg == 8 && t.reps == 8)
    }

    @Test func smallDumbbellsNeedMoreRepsBeforeTheNextStep() {
        #expect(Progress.repsToMoveUp(bench, kg: 8) == 15)
        #expect(Progress.repsToMoveUp(bench, kg: 20) == 12)
        #expect(target(bench, session(bench, 8, [12, 12, 12])).call == .more)
        let up = target(bench, session(bench, 8, [15, 15, 15]))
        #expect(up.call == .up && up.kg == 10 && up.reps == 6)
        #expect(target(bench, session(bench, 8, [12, 12, 12], left: 3)).call == .up, "12 with 3 left counts as 15")
        #expect(target(bench, session(bench, 20, [12, 12, 12])).kg == 22)
        #expect(target(bench, session(bench, 20, [12, 12, 9])).kg == 20, "Every set has to earn it")
        #expect(target(bench, session(bench, 20, [12])).call != .up, "One set is not enough")
    }

    @Test func pushesHarderWhenThereWasPlentyLeft() {
        #expect(target(bench, session(bench, 8, [9, 9, 9], left: 1)).reps == 10)
        #expect(target(bench, session(bench, 8, [9, 9, 9], left: 3)).reps == 11)
    }

    @Test func holdsOnceAfterAnAllOutWorkoutThenPushesAgain() {
        let first = session(bench, 20, [9, 9, 9], left: 0), before = session(bench, 20, [9, 9, 9], left: 0, daysAgo: 10)
        #expect(target(bench, first).call == .same)
        #expect(target(bench, first, before).call == .more)
    }

    @Test func goesLighterWhenTooHeavyOrAfterABreak() {
        #expect(target(bench, session(bench, 20, [5, 5, 4])).kg == 18)
        #expect(target(bench, session(bench, 20, [12, 12, 12], daysAgo: 30)).kg == 18)
        #expect(target(bench, session(bench, 2, [3, 3, 3])).kg == 2, "Never below the lightest")
    }

    @Test func bodyweightAndHoldsGetHarderInsteadOfHeavier() {
        let plank = Exercise.byID["plank"]!, squat = Exercise.byID["squat"]!
        #expect(target(plank, session(plank, 0, [30, 30, 30], left: 1)).reps == 35)
        let up = target(squat, session(squat, 0, [15, 15, 15]))
        #expect(up.call == .up && up.kg == 0 && up.why.contains("dumbbell"))
        for e in Exercise.all where e.startKg == nil { #expect(e.harder != nil, "\(e.id)") }
    }

    @Test func theNextSetFollowsTheLastOne() {
        func next(_ kg: Double, _ reps: Int, _ left: Int?, first: Bool = false) -> Target { Progress.nextSet(bench, after: SetLog(exercise: "bench", kg: kg, reps: reps, left: left), firstTime: first) }
        #expect(next(8, 8, 3, first: true).kg == 10)
        #expect(next(8, 8, 3).kg == 8, "Known weight: more reps first")
        #expect(next(8, 12, 3).kg == 10)
        #expect(next(20, 4, 0).kg == 18)
        #expect(next(20, 10, 1) == next(20, 10, nil))
        #expect(next(20, 10, 0).reps == 9)
    }

    /// Made-up beginners who get 1% stronger each time and lose a rep per set. Following the
    /// advice they must get heavier and never be sent back down.
    @Test(arguments: Exercise.all.filter { $0.startKg != nil }.map(\.id)) func followingTheAdviceClimbsSteadily(_ id: String) {
        let e = Exercise.byID[id]!, body = e.liftsBody ? 60.0 : 0
        for start in [1.35, 1.6, 2.0] {
            var strength = (e.startKg! + body) * start, past: [Session] = [], ups = 0
            for day in 0..<60 {
                let date = now.addingTimeInterval(Double(day) * 7 * 86400)
                let t = Progress.target(e, past: past, now: date)
                #expect(t.call != .down, "\(id), workout \(day), start \(start): \(t)")
                if t.call == .up { ups += 1 }
                let sets = (0..<e.sets).map { n in
                    let most = max(0, Int(30 * (strength / (t.kg + body) - 1)) - n), reps = min(most, t.reps), left = most - reps
                    return SetLog(exercise: id, kg: t.kg, reps: reps, left: left >= 3 ? 3 : min(left, 1))
                }
                past.insert(Session(date: date, sets: sets), at: 0)
                strength *= 1.01
            }
            #expect(ups >= 2, "\(id) moved up \(ups) times")
        }
    }

    @Test func workoutsSavedByTheOldVersionStillOpen() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).store")
        do {
            let old = Schema([Before.WorkoutLog.self])
            let c = ModelContext(try ModelContainer(for: old, configurations: ModelConfiguration(schema: old, url: url, cloudKitDatabase: .none)))
            c.insert(Before.WorkoutLog(sets: [.init(exercise: "bench", kg: 8, reps: 10)]))
            try c.save()
        }
        let c = ModelContext(try ModelContainer(for: Store.schema, configurations: ModelConfiguration(schema: Store.schema, url: url, cloudKitDatabase: .none)))
        let log = try #require(try c.fetch(FetchDescriptor<WorkoutLog>()).first)
        #expect(log.sets == [SetLog(exercise: "bench", kg: 8, reps: 10)])
        log.sets.append(SetLog(exercise: "bench", kg: 8, reps: 9, left: 1))
        try c.save()
        #expect(try ModelContext(c.container).fetch(FetchDescriptor<WorkoutLog>()).first?.sets.map(\.left) == [nil, 1])
    }
}
