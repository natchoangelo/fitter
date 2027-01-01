import Foundation

enum Sex: String, CaseIterable, Identifiable, Codable {
    case male, female
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum Activity: Double, CaseIterable, Identifiable {
    case low = 1.3, light = 1.45, active = 1.6
    var id: Double { rawValue }
    var label: String {
        switch self {
        case .low: "Mostly sitting"
        case .light: "Sitting + training"
        case .active: "On my feet"
        }
    }
}

enum Pace: Double, CaseIterable, Identifiable {
    case gentle = 0.3, steady = 0.55, fast = 0.75
    var id: Double { rawValue }
    var label: String {
        switch self {
        case .gentle: "Gentle"
        case .steady: "Steady"
        case .fast: "Fast"
        }
    }
}

struct DayValue: Equatable {
    var day: Date
    var value: Double
}

/// All the maths in the app. Pure functions, no storage, no UI.
enum Engine {
    /// Energy in 1 kg of body fat.
    static let kcalPerKg = 7700.0
    static let healthyBMI = 25.0

    // MARK: Energy

    /// Mifflin-St Jeor: calories burned in 24 h of complete rest.
    static func restingBurn(kg: Double, cm: Double, age: Int, sex: Sex) -> Double {
        10 * kg + 6.25 * cm - 5 * Double(age) + (sex == .male ? 5 : -161)
    }

    static func calorieFloor(_ sex: Sex) -> Double { sex == .male ? 1700 : 1400 }

    /// Daily calories for a weekly loss, rounded to 50 and never under a safe floor.
    static func calorieTarget(burn: Double, kgPerWeek: Double, sex: Sex) -> Double {
        let raw = burn - kgPerWeek * kcalPerKg / 7
        return max((raw / 50).rounded() * 50, calorieFloor(sex))
    }

    static func kgPerWeek(burn: Double, intake: Double) -> Double {
        (burn - intake) * 7 / kcalPerKg
    }

    /// 1.9 g per kg, using the top healthy weight for your height if you are above it.
    static func proteinTarget(kg: Double, cm: Double) -> Double {
        let reference = min(kg, weight(bmi: healthyBMI, cm: cm))
        return (reference * 1.9 / 5).rounded() * 5
    }

    static func bmi(kg: Double, cm: Double) -> Double { kg / pow(cm / 100, 2) }
    static func weight(bmi: Double, cm: Double) -> Double { bmi * pow(cm / 100, 2) }

    // MARK: Walking

    /// ACSM walking equation. Total calories, including what you would burn sitting.
    static func walkKcal(kg: Double, kmh: Double, incline: Double, minutes: Double) -> Double {
        let speed = kmh * 1000 / 60
        let vo2 = 0.1 * speed + 1.8 * speed * (incline / 100) + 3.5
        return vo2 * kg / 1000 * 5 * minutes
    }

    // MARK: Weight trend

    /// Smooths daily water swings. Each day moves the trend 15% towards the scale.
    static func trend(_ points: [DayValue], calendar: Calendar = .current) -> [DayValue] {
        let sorted = points.sorted { $0.day < $1.day }
        guard var last = sorted.first else { return [] }
        var out = [last]
        for p in sorted.dropFirst() {
            let gap = max(1, calendar.dateComponents([.day], from: last.day, to: p.day).day ?? 1)
            let pull = 1 - pow(0.85, Double(gap))
            last = DayValue(day: p.day, value: last.value + (p.value - last.value) * pull)
            out.append(last)
        }
        return out
    }

    /// Least-squares slope in units per day.
    static func slope(_ points: [DayValue]) -> Double? {
        guard points.count > 1, let first = points.map(\.day).min() else { return nil }
        let xs = points.map { $0.day.timeIntervalSince(first) / 86400 }
        let ys = points.map(\.value)
        let n = Double(points.count)
        let mx = xs.reduce(0, +) / n, my = ys.reduce(0, +) / n
        let sxx = xs.reduce(0) { $0 + ($1 - mx) * ($1 - mx) }
        guard sxx > 0 else { return nil }
        return zip(xs, ys).reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) } / sxx
    }

    /// Your real daily burn, worked out from food eaten and weight change.
    /// Skips the first week (mostly water) and needs two more weeks of good data.
    static func measuredBurn(weights: [DayValue], intake: [DayValue], formula: Double, resting: Double,
                             calendar: Calendar = .current) -> Double? {
        let sorted = weights.sorted { $0.day < $1.day }
        guard let first = sorted.first?.day, let last = sorted.last?.day else { return nil }
        let afterWater = calendar.date(byAdding: .day, value: 7, to: first)!
        let window = calendar.date(byAdding: .day, value: -28, to: last)!
        let start = max(afterWater, window)
        let used = sorted.filter { $0.day >= start }
        let span = calendar.dateComponents([.day], from: start, to: last).day ?? 0
        guard span >= 14, used.count >= 10, let slope = slope(used) else { return nil }
        // Half-logged days would fake a low intake, so leave them out.
        let food = intake.filter { $0.day >= start && $0.day <= last && $0.value >= resting * 0.6 }
        guard Double(food.count) >= Double(span) * 0.8 else { return nil }
        let eaten = food.reduce(0) { $0 + $1.value } / Double(food.count)
        let burn = eaten - slope * kcalPerKg
        return min(max(burn, formula * 0.75), formula * 1.25)
    }

    /// Days to reach a weight when intake stays the same. Burn falls as weight falls.
    static func days(from kg: Double, to goal: Double, intake: Double, burnAt: (Double) -> Double) -> Int? {
        guard goal < kg else { return 0 }
        var w = kg
        for day in 1...1500 {
            let gap = burnAt(w) - intake
            if gap < 50 { return nil }
            w -= gap / kcalPerKg
            if w <= goal { return day }
        }
        return nil
    }

    // MARK: Body

    /// Waist should stay under half of height.
    static func waistGoal(cm: Double) -> Double { cm / 2 }

    /// US Navy tape method. Usually within 3 to 4 points.
    static func bodyFat(sex: Sex, cm: Double, waist: Double, neck: Double, hips: Double?) -> Double? {
        let result: Double
        switch sex {
        case .male:
            guard waist > neck else { return nil }
            result = 495 / (1.0324 - 0.19077 * log10(waist - neck) + 0.15456 * log10(cm)) - 450
        case .female:
            guard let hips, waist + hips > neck else { return nil }
            result = 495 / (1.29579 - 0.35004 * log10(waist + hips - neck) + 0.22100 * log10(cm)) - 450
        }
        return (3...60).contains(result) ? result : nil
    }

    // MARK: Streaks and training

    /// Days in a row ending today, or yesterday if today is still open.
    static func streak(_ days: Set<Date>, today: Date, calendar: Calendar = .current) -> Int {
        var day = calendar.startOfDay(for: today)
        if !days.contains(day) { day = calendar.date(byAdding: .day, value: -1, to: day)! }
        var n = 0
        while days.contains(day) {
            n += 1
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        return n
    }

    /// Epley estimate of the most you could lift once. Lets sets with different reps be compared.
    static func oneRepMax(kg: Double, reps: Int) -> Double {
        reps <= 1 ? kg : kg * (1 + Double(reps) / 30)
    }

    /// Add weight once every set reached the top of the rep range.
    static func nextWeight(last: [SetLog], topReps: Int, sets: Int, step: Double) -> Double? {
        guard let kg = last.map(\.kg).max() else { return nil }
        let earned = last.count >= sets && last.allSatisfy { $0.reps >= topReps && $0.kg == kg }
        return earned ? kg + step : kg
    }

    static func age(born: Date, on date: Date, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.year], from: born, to: date).year ?? 0
    }
}

struct SetLog: Codable, Hashable {
    var exercise: String
    var kg: Double
    var reps: Int
}
