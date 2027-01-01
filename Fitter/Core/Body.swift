import Foundation

/// Everywhere the tape goes.
enum Site: String, CaseIterable, Identifiable {
    case waist, neck, shoulders, chest, hips, arm, forearm, wrist, thigh, calf
    var id: String { rawValue }
    var name: String { rawValue.capitalized }

    /// Top to bottom, so the tape only travels once.
    static let tour: [Site] = [.neck, .shoulders, .chest, .waist, .hips, .arm, .forearm, .wrist, .thigh, .calf]

    var key: ReferenceWritableKeyPath<Measurement, Double?> {
        switch self {
        case .waist: \.waist
        case .neck: \.neck
        case .shoulders: \.shoulders
        case .chest: \.chest
        case .hips: \.hips
        case .arm: \.arm
        case .forearm: \.forearm
        case .wrist: \.wrist
        case .thigh: \.thigh
        case .calf: \.calf
        }
    }

    var tip: String {
        switch self {
        case .waist: "Belly-button height, breathe out"
        case .neck: "Just under the Adam's apple"
        case .shoulders: "Widest point, arms down"
        case .chest: "Across the nipples"
        case .hips: "Widest part of your bum"
        case .arm: "Flexed, thickest part"
        case .forearm: "Thickest part, fist closed"
        case .wrist: "Just above the wrist bone"
        case .thigh: "Thickest part, standing"
        case .calf: "Thickest part, standing"
        }
    }

    /// Anything outside this is a typing mistake, or inches.
    var range: ClosedRange<Double> {
        switch self {
        case .waist: 45...220
        case .neck: 25...65
        case .shoulders: 75...190
        case .chest: 60...190
        case .hips: 60...220
        case .arm: 17...70
        case .forearm: 15...50
        case .wrist: 11...27
        case .thigh: 30...110
        case .calf: 20...75
        }
    }
}

/// Body make-up on one day.
struct BodyPoint: Equatable {
    var day: Date
    var kg: Double
    /// In percent.
    var fat: Double
    var fatKg: Double { kg * fat / 100 }
    var leanKg: Double { kg - fatKg }
}

extension Engine {
    /// Relative Fat Mass (Woolcott and Bergman, 2018). Only needs height and waist, so it checks the Navy method.
    static func relativeFatMass(sex: Sex, cm: Double, waist: Double) -> Double {
        (sex == .male ? 64 : 76) - 20 * cm / waist
    }

    /// Lean kg per square metre: how much muscle you carry for your height.
    static func leanIndex(leanKg: Double, cm: Double) -> Double { leanKg / pow(cm / 100, 2) }

    /// The World Health Organization's line for higher health risk.
    static func waistHipLimit(_ sex: Sex) -> Double { sex == .male ? 0.90 : 0.85 }

    /// A lean but easy to live with body fat level.
    static func leanGoal(_ sex: Sex) -> Double { sex == .male ? 15 : 23 }

    /// What you would weigh at that body fat if you kept all your muscle.
    static func weight(leanKg: Double, fat: Double) -> Double { leanKg / (1 - fat / 100) }

    /// Bone frame from height ÷ wrist.
    static func frame(sex: Sex, cm: Double, wrist: Double) -> String {
        let r = cm / wrist, (large, small) = sex == .male ? (9.6, 10.4) : (10.1, 11.0)
        return r < large ? "Large" : r > small ? "Small" : "Medium"
    }
}

extension Coach {
    static let checkupDays = 14

    /// One point for every day you measured your waist, using the trend weight of that day.
    var bodyHistory: [BodyPoint] {
        let cal = Calendar.current
        var neck: Double?, hips: Double?, out: [BodyPoint] = []
        for m in measurements {
            neck = m.neck ?? neck
            hips = m.hips ?? hips
            guard let waist = m.waist, let neck, let fat = Engine.bodyFat(sex: profile.sex, cm: profile.heightCm, waist: waist, neck: neck, hips: hips) else { continue }
            let day = cal.startOfDay(for: m.date)
            out.append(BodyPoint(day: day, kg: trend.last { $0.day <= day }?.value ?? trend.first?.value ?? profile.startKg, fat: fat))
        }
        return out
    }

    /// Today's make-up: your newest tape numbers with today's trend weight.
    var composition: BodyPoint? { bodyFat.map { BodyPoint(day: today, kg: kg, fat: $0) } }

    /// Days until the next body check, 0 when it's due.
    var checkupIn: Int {
        guard let last = measurements.last(where: { $0.waist != nil && $0.neck != nil }) else { return 0 }
        let gone = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: last.date), to: today).day ?? 0
        return max(0, Self.checkupDays - gone)
    }

    /// Change since the first time you measured it. Nil until there are two.
    func change(_ s: Site) -> Double? {
        let all = measurements.compactMap { $0[keyPath: s.key] }
        guard all.count > 1 else { return nil }
        return all.last! - all.first!
    }
}
