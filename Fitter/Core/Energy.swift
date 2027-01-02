import Foundation

/// Burned against eaten, right now. Everything in kcal.
struct EnergyDay: Equatable {
    var steps: Double
    /// Your body at rest since midnight.
    var resting: Double
    /// Moving, on top of resting.
    var active: Double
    /// True when it comes from Apple Health, false when it is worked out from steps.
    var measured: Bool
    var digesting: Double
    var eaten: Double
    /// Movement the plan counts on for the whole day.
    var moveGoal: Double
    /// Burned minus eaten the plan wants by midnight.
    var deficitGoal: Double
    var stepKcal: Double

    var burned: Double { resting + active + digesting }
    var deficit: Double { burned - eaten }
    var moveLeft: Double { max(0, moveGoal - active) }
}

extension Engine {
    /// A step is about 41% of your height.
    static func km(steps: Double, cm: Double) -> Double { steps * cm * 0.414 / 100_000 }

    /// Flat walking on top of resting: 0.5 kcal per kg per km, from the ACSM equation.
    static func stepKcal(steps: Double, kg: Double, cm: Double) -> Double { km(steps: steps, cm: cm) * kg * 0.5 }

    /// Digesting costs about a tenth of what you eat.
    static let digestion = 0.1

    /// Lifting with rests, about 3.5 times resting. Includes the resting part, like `walkKcal`.
    static func strengthKcal(kg: Double, minutes: Double) -> Double { 3.5 * 3.5 * kg / 1000 * 5 * minutes }

    /// A group class like F45: 8.5 times resting on average, measured with breathing masks over whole 44 min classes
    /// with warm-up and cool-down (Willis et al. 2019: 485 kcal at 75 kg). Includes the resting part.
    static func f45Kcal(kg: Double, minutes: Double) -> Double { 8.5 * 3.5 * kg / 1000 * 5 * minutes }

    static func sittingKcal(kg: Double, minutes: Double) -> Double { 3.5 * kg / 1000 * 5 * minutes }
}

extension Coach {
    /// `active` is today's active energy from Apple Health.
    func energy(steps: Double?, active: Double?) -> EnergyDay {
        let day = Calendar.current.dateInterval(of: .day, for: now), passed = day.map { now.timeIntervalSince($0.start) / $0.duration } ?? 1
        let walked = Engine.stepKcal(steps: steps ?? 0, kg: kg, cm: profile.heightCm)
        let trained = done(now).reduce(0) { $0 + max(0, kcal($1) - Engine.sittingKcal(kg: kg, minutes: $1.seconds / 60)) }
        // The Watch already counts steps and workouts, so never add them up. Far too little means it wasn't worn.
        let guess = max(walked, trained), measured = (active ?? 0) > guess * 0.6
        return EnergyDay(steps: steps ?? 0, resting: resting * passed, active: measured ? active! : guess, measured: measured, digesting: eaten * Engine.digestion,
                         eaten: eaten, moveGoal: max(0, burn - resting - target * Engine.digestion), deficitGoal: max(0, burn - target), stepKcal: walked)
    }

    /// Calories of one workout. Strength and F45 are estimates from their length, unless you typed in what your Watch said.
    func kcal(_ w: WorkoutLog) -> Double {
        if w.kcal > 0 { return w.kcal }
        switch w.planID {
        case Plan.walkID: return 0
        case Plan.f45ID: return Engine.f45Kcal(kg: kg, minutes: w.seconds / 60)
        default: return Engine.strengthKcal(kg: kg, minutes: w.seconds / 60)
        }
    }

    func steps(for kcal: Double) -> Double {
        let each = Engine.stepKcal(steps: 1, kg: kg, cm: profile.heightCm)
        return (kcal / each / 100).rounded(.up) * 100
    }

    /// Minutes of your incline walk that burn this much on top of resting.
    func walkMinutes(for kcal: Double) -> Double {
        let l = walkLevel
        let net = Engine.walkKcal(kg: kg, kmh: l.kmh, incline: l.incline, minutes: 1) - Engine.sittingKcal(kg: kg, minutes: 1)
        return (kcal / net).rounded(.up)
    }
}

/// Burned minus eaten, added up since Monday.
struct EnergyWeek: Equatable {
    struct Day: Equatable {
        var date: Date
        var burned: Double
        var eaten: Double
        /// From Apple Health or today's live numbers. Otherwise it's your average day.
        var measured: Bool
        var deficit: Double { burned - eaten }
    }
    /// Only days with enough food logged, so a forgotten dinner doesn't look like a great day.
    var days: [Day]
    /// Finished days that were left out for that reason.
    var skipped: Int
    /// Your target for each day, and for the whole week.
    var dayGoal: Double
    var goal: Double
    var burned: Double { days.reduce(0) { $0 + $1.burned } }
    var eaten: Double { days.reduce(0) { $0 + $1.eaten } }
    var deficit: Double { burned - eaten }
    var fatKg: Double { deficit / Engine.kcalPerKg }
}

extension Coach {
    /// `moved` is the active energy of each day from Apple Health. Today counts as it stands now, once you've logged food.
    func energyWeek(steps: Double?, active: Double?, moved: [Date: Double]) -> EnergyWeek {
        let live = energy(steps: steps, active: active)
        var out: [EnergyWeek.Day] = [], skipped = 0
        for d in weekDays where d >= startDay && d <= today {
            let eaten = kcalByDay[d] ?? 0
            if d == today {
                if eaten > 0 { out.append(.init(date: d, burned: live.burned, eaten: eaten, measured: true)) }
                continue
            }
            guard fullDays[d] != nil else { skipped += 1; continue }
            let trained = done(d).reduce(0) { $0 + max(0, kcal($1) - Engine.sittingKcal(kg: kg, minutes: $1.seconds / 60)) }
            // A Watch that stayed on the charger counts next to nothing. Your average day is a better guess then.
            let move = moved[d] ?? 0, worn = move >= 100 && move > trained * 0.6
            out.append(.init(date: d, burned: worn ? resting + move + eaten * Engine.digestion : burn, eaten: eaten, measured: worn))
        }
        return EnergyWeek(days: out, skipped: skipped, dayGoal: weekDeficitTarget / 7, goal: weekDeficitTarget / 7 * Double(budgetDays))
    }
}
