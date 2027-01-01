import Foundation
import Testing
@testable import Fitter

@MainActor struct MotivationTests {
    private func coach(waist: Double? = 101, kg: Double = 95, eaten: Double = 500, trained: Bool = false, hour: Int = 9) -> Coach {
        let cal = Calendar.current, now = cal.date(from: DateComponents(year: 2026, month: 5, day: 15, hour: hour))! // a Friday, strength C
        let p = Profile(born: cal.date(from: DateComponents(year: 1985, month: 1, day: 1))!, sex: .male, heightCm: 180, startKg: kg, activity: .light, pace: .steady)
        p.created = now
        let m = Measurement(date: now)
        m.waist = waist
        return Coach(profile: p, weighIns: [WeighIn(date: now, kg: kg)], foods: [FoodEntry(date: now, name: "x", kcal: eaten, protein: 1)],
                     workouts: trained ? [WorkoutLog(date: now, planID: "C", seconds: 1500)] : [], measurements: [m], now: now)
    }

    @Test func followsWhatYouDid() {
        #expect(Motivation.mood(coach()) == .fat)
        #expect(Motivation.mood(coach(hour: 19)) == .late)
        #expect(Motivation.mood(coach(eaten: 4000)) == .over)
        #expect(Motivation.mood(coach(eaten: 4000, trained: true)) == .trained)
        #expect(Motivation.mood(coach(waist: 88)) == .lean)
        #expect(Motivation.mood(coach(waist: nil, kg: 75)) == .lean)
    }

    @Test func insultsStopOnceLeanAndOffIsSilent() {
        let c = coach(waist: 88)
        for word in ["loser", "fatso", "bastard", "fat ass"] { #expect(!Motivation.lines(.lean, c, .brutal).contains { $0.contains(word) }) }
        for m in Motivation.Mood.allCases { for word in ["shit", "fuck", "damn", "bastard", "ass "] { #expect(!Motivation.lines(m, c, .firm).contains { $0.contains(word) }) } }
        #expect(Motivation.line(coach(), tone: .off) == nil)
        #expect(Motivation.lines(.fat, coach(), .brutal).contains { $0.contains("still fat, loser") })
        for m in Motivation.Mood.allCases { #expect(Motivation.lines(m, c, .firm).count > 1 && Motivation.lines(m, c, .brutal).count > 1) }
    }

    @Test func sameLineAllDay() {
        #expect(Motivation.line(coach(hour: 8), tone: .brutal) == Motivation.line(coach(hour: 15), tone: .brutal))
    }
}
