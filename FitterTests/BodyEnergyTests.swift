import Foundation
import Testing
@testable import Fitter

// Made-up person again.
@MainActor struct BodyEnergyTests {
    let cal = Calendar.current
    /// A Tuesday at noon: the plan says walk.
    var now: Date { cal.date(from: DateComponents(year: 2026, month: 5, day: 12, hour: 12))! }
    private func day(_ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: now)! }

    private func coach(workouts: [WorkoutLog] = [], measurements: [Fitter.Measurement] = [], foods: [FoodEntry] = [], profile p: Profile? = nil) -> Coach {
        let profile = p ?? Profile(born: cal.date(from: DateComponents(year: 1985, month: 1, day: 1))!, sex: .male, heightCm: 180, startKg: 90, activity: .light, pace: .steady)
        return Coach(profile: profile, weighIns: [WeighIn(date: day(-3), kg: 90)], foods: foods, workouts: workouts, measurements: measurements, now: now)
    }

    // MARK: Swaps

    @Test func swapTradesPlacesSoTheWeekKeepsItsBalance() {
        let c = coach(), s = c.swapped(1, to: .strength)
        #expect(c.plannedToday == Plan.walkID)
        #expect(s.plan == ["A", "B", "f45", "walk", "f45", "walk", nil])
        #expect(s.with == 5)
        #expect(c.swapped(1, to: .f45).plan == ["A", "f45", "walk", "walk", "f45", "B", nil])
        let rest = c.swapped(1, to: .rest)
        #expect(rest.plan == ["A", nil, "f45", "walk", "f45", "B", "walk"])
    }

    @Test func swapLeavesFinishedAndPastDaysAlone() {
        // Monday is over. Today is done, so Wednesday can only trade with later days.
        let c = coach(workouts: [WorkoutLog(date: now, planID: "walk", seconds: 1500)])
        #expect(!c.open(0))
        #expect(!c.open(1))
        #expect(c.swapped(2, to: .walk).plan == ["A", "walk", "walk", "f45", "f45", "B", nil])
    }

    @Test func aWalkDayWantsTwoWalksOrOneBiggerWorkout() {
        let walk = { WorkoutLog(date: self.now, planID: Plan.walkID, seconds: 1200, kcal: 150) }
        #expect(!coach().halfway(coach().today))
        let one = coach(workouts: [walk()])
        #expect(one.halfway(one.today) && one.daysTrained == 1)
        let two = coach(workouts: [walk(), walk()])
        #expect(!two.halfway(two.today) && two.daysTrained == 1)
        let f45 = coach(workouts: [WorkoutLog(date: now, planID: Plan.f45ID, seconds: 2700)])
        #expect(!f45.halfway(f45.today) && f45.daysTrained == 1)
    }

    @Test func f45MatchesTheStudyAndYourWatchWins() {
        #expect(abs(Engine.f45Kcal(kg: 75, minutes: 43.9) - 485) < 10)
        let c = coach()
        #expect((580...620).contains(c.kcal(WorkoutLog(date: now, planID: Plan.f45ID, seconds: 2700))), "90 kg")
        #expect(c.kcal(WorkoutLog(date: now, planID: Plan.f45ID, seconds: 2700, kcal: 430)) == 430)
        let e = coach(workouts: [WorkoutLog(date: now, planID: Plan.f45ID, seconds: 2700)]).energy(steps: 1000, active: nil)
        #expect((500...560).contains(e.active), "Counts as movement, without the resting part")
    }

    @Test func swapWithNobodyToTradeTakesTheOldestSession() {
        let p = Profile(born: day(-15000), sex: .male, heightCm: 180, startKg: 90, activity: .light, pace: .steady)
        p.weekStart = coach().weekDays[0]
        p.weekPlan = ["walk", "walk", "walk", "walk", "walk", "walk", ""]
        let c = coach(workouts: [WorkoutLog(date: day(-5), planID: "A", seconds: 1500), WorkoutLog(date: day(-9), planID: "B", seconds: 1500), WorkoutLog(date: day(-7), planID: "C", seconds: 1500)], profile: p)
        #expect(c.swapped(1, to: .strength).plan[1] == "B")
    }

    @Test func swapsEndWithTheWeek() {
        let p = Profile(born: day(-15000), sex: .male, heightCm: 180, startKg: 90, activity: .light, pace: .steady)
        p.weekPlan = ["", "B", "walk", "walk", "C", "walk", "A"]
        p.weekStart = coach().weekDays[0]
        #expect(coach(profile: p).plannedToday == "B")
        p.weekStart = cal.date(byAdding: .day, value: -7, to: coach().weekDays[0])
        #expect(coach(profile: p).plannedToday == "walk")
    }

    // MARK: Energy

    @Test func energyAddsUp() {
        let c = coach(foods: [FoodEntry(date: now, name: "Lunch", kcal: 800, protein: 40)]), e = c.energy(steps: 6000, active: 350)
        #expect(e.measured)
        #expect(abs(e.resting - c.resting / 2) < 1, "Half the day is over")
        #expect(abs(e.burned - (c.resting / 2 + 350 + 80)) < 1)
        #expect(abs(e.deficit - (e.burned - 800)) < 0.01)
        // Eat to target and finish the movement: exactly the planned deficit.
        #expect(abs((c.resting + e.moveGoal + c.target * 0.1 - c.target) - e.deficitGoal) < 0.01)
    }

    @Test func withoutAWatchStepsAreUsed() {
        let c = coach(), e = c.energy(steps: 10000, active: nil)
        #expect(!e.measured)
        #expect((300...380).contains(e.active), "7.5 km at 90 kg")
        #expect(c.energy(steps: 10000, active: 20).active == e.active, "A Watch left on the charger")
        #expect(c.energy(steps: nil, active: nil).active == 0)
        #expect(c.energy(steps: 50000, active: 2000).moveLeft == 0)
        // What it tells you to do really covers what's left.
        #expect(Engine.stepKcal(steps: c.steps(for: 300), kg: c.kg, cm: 180) >= 299.9)
        #expect((20...60).contains(c.walkMinutes(for: 300)))
    }

    // MARK: Body

    private func measured(_ d: Int, waist: Double?, neck: Double? = nil) -> Fitter.Measurement {
        let m = Fitter.Measurement(date: day(d))
        m.waist = waist; m.neck = neck
        return m
    }

    @Test func bodyHistoryCarriesTheNeckForward() {
        let c = coach(measurements: [measured(-1, waist: 94), measured(-20, waist: 98, neck: 40), measured(-10, waist: nil, neck: 39)])
        let h = c.bodyHistory
        #expect(h.count == 2)
        #expect(h[1].fat < h[0].fat)
        #expect(abs(h[0].fatKg + h[0].leanKg - 90) < 0.001)
        #expect(c.change(.waist) == -4)
        #expect(c.change(.calf) == nil)
    }

    @Test func checkIsDueAfterTwoWeeks() {
        #expect(coach().checkupIn == 0)
        #expect(coach(measurements: [measured(-4, waist: 95, neck: 40)]).checkupIn == 10)
        #expect(coach(measurements: [measured(-30, waist: 95, neck: 40)]).checkupIn == 0)
    }

    @Test func bodyFormulas() {
        #expect(abs(Engine.relativeFatMass(sex: .male, cm: 180, waist: 90) - 24) < 0.001)
        #expect(abs(Engine.weight(leanKg: 68, fat: 15) - 80) < 0.001)
        #expect(Engine.frame(sex: .male, cm: 180, wrist: 18) == "Medium")
        #expect(Engine.frame(sex: .male, cm: 180, wrist: 20) == "Large")
        for s in Site.allCases { #expect(Site.tour.contains(s)) }
    }
}
