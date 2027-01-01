import Foundation

/// What to lift next, and whether to push for more.
struct Target: Equatable {
    enum Call { case start, up, more, same, down }
    var kg: Double
    /// Or seconds, for exercises you hold.
    var reps: Int
    var call: Call
    var why: String
}

/// One workout's sets of one exercise.
struct Session: Identifiable {
    var date: Date
    var sets: [SetLog]
    var id: Date { date }
    /// The weight most sets were done with. On a tie, the heavier one.
    var kg: Double {
        Dictionary(grouping: sets, by: \.kg).max { ($0.value.count, $0.key) < ($1.value.count, $1.key) }?.key ?? 0
    }
    var work: [SetLog] { sets.filter { $0.kg == kg } }
}

/// First more reps, then more weight. All of it can be checked by hand:
/// one-rep max = weight × (1 + reps / 30), turned around to guess the reps at the next weight.
enum Progress {
    /// A longer break than this and you start one step lighter.
    static let breakDays = 21

    /// Reps every set needs before the next weight is realistic. Small dumbbells need more:
    /// from 8 to 10 kg is a 25% jump, from 20 to 22 kg only 10%.
    static func repsToMoveUp(_ e: Exercise, kg: Double) -> Int {
        guard e.startKg != nil, kg > 0, !e.liftsBody else { return e.reps.upperBound }
        let reps = ((kg + e.step) / kg * (1 + Double(lowest(e)) / 30) - 1) * 30
        return min(max(e.reps.upperBound, Int(reps.rounded(.up))), 25)
    }

    /// Right after a step up, two reps under the range is fine.
    private static func lowest(_ e: Exercise) -> Int { max(1, e.reps.lowerBound - (e.hold ? 5 : 2)) }
    private static func unit(_ e: Exercise) -> Int { e.hold ? 5 : 1 }
    private static func could(_ s: SetLog, _ e: Exercise) -> Int { s.reps + (s.left ?? 0) * unit(e) }

    /// The plan for the next workout. `past` is newest first.
    static func target(_ e: Exercise, past: [Session], now: Date = .now) -> Target {
        guard let last = past.first, !last.work.isEmpty else {
            return Target(kg: e.startKg ?? 0, reps: e.reps.lowerBound, call: .start,
                          why: e.startKg == nil ? "First time. Stop while you could still do 2 more." : "First time, so start light. You should have 2 or 3 reps left at the end.")
        }
        let kg = last.kg, work = last.work, low = work.map(\.reps).min()!, lighter = max(e.step, kg - e.step)
        let days = Int(now.timeIntervalSince(last.date) / 86400), name = e.hold ? "seconds" : "reps"
        if days > breakDays, e.startKg != nil, lighter < kg {
            return Target(kg: lighter, reps: e.reps.lowerBound, call: .down, why: "It's been \(days / 7) weeks. Start one step lighter, it comes back fast.")
        }
        if work.filter({ $0.reps < lowest(e) }).count * 2 > work.count {
            guard e.startKg != nil, lighter < kg else { return Target(kg: kg, reps: e.reps.lowerBound, call: .down, why: e.easier) }
            return Target(kg: lighter, reps: e.reps.lowerBound, call: .down, why: "Most sets stayed under \(lowest(e)) \(name) at \(kg.short) kg. Go one step down and build up again.")
        }
        let goal = repsToMoveUp(e, kg: kg), weakest = work.map { could($0, e) }.min()!
        if work.count >= 2, weakest >= goal {
            guard e.startKg != nil else {
                return Target(kg: 0, reps: e.reps.lowerBound, call: .up, why: "You reached \(goal) \(name). " + (e.harder ?? "Lower for 3 seconds on every rep."))
            }
            let next = kg + e.step
            let guess = e.liftsBody ? e.reps.lowerBound : Int(30 * (Engine.oneRepMax(kg: kg, reps: weakest) / next - 1))
            return Target(kg: next, reps: min(max(guess, lowest(e)), e.reps.upperBound), call: .up, why: "You've earned it at \(kg.short) kg. Fewer reps at first is normal.")
        }
        // Everything to the limit: once is enough to hold, then push again.
        func maxed(_ s: Session) -> Bool { s.work.allSatisfy { $0.left == 0 } }
        if maxed(last), !(past.count > 1 && past[1].kg == kg && maxed(past[1])) {
            return Target(kg: kg, reps: low, call: .same, why: "You had nothing left last time. Repeat it, and make it feel easier.")
        }
        let add = ((work.compactMap(\.left).min() ?? 1) >= 3 ? 2 : 1) * unit(e)
        let reps = min(max(low + add, lowest(e)), goal)
        let prize = e.startKg == nil ? "it's time for a harder version" : "you move up to \((kg + e.step).short) kg"
        return Target(kg: kg, reps: reps, call: .more, why: "Your lowest set was \(low). Once every set reaches \(goal), \(prize).")
    }

    /// The next set of the same exercise, from how the last one went.
    static func nextSet(_ e: Exercise, after s: SetLog, firstTime: Bool) -> Target {
        let weighted = e.startKg != nil, lighter = max(e.step, s.kg - e.step)
        if s.reps < lowest(e), s.left == 0 {
            guard weighted, lighter < s.kg else { return Target(kg: s.kg, reps: s.reps, call: .down, why: e.easier) }
            return Target(kg: lighter, reps: e.reps.lowerBound, call: .down, why: "That was too heavy.")
        }
        if weighted, s.left == 3, s.reps >= e.reps.lowerBound, firstTime || could(s, e) >= repsToMoveUp(e, kg: s.kg) {
            return Target(kg: s.kg + e.step, reps: e.reps.lowerBound, call: .up, why: "That was too light.")
        }
        switch s.left {
        case 3: return Target(kg: s.kg, reps: s.reps + 2 * unit(e), call: .more, why: "You had plenty left.")
        case 0: return Target(kg: s.kg, reps: max(1, s.reps - unit(e)), call: .same, why: "That was your limit. One less is fine.")
        default: return Target(kg: s.kg, reps: s.reps, call: .same, why: "Just right. Do the same again.")
        }
    }
}
