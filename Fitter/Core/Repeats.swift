import Foundation

/// Foods you are likely to eat again: often, lately, and around this time of day.
enum Repeats {
    static func likely(_ entries: [FoodEntry], on day: Date, now: Date, limit: Int = 8) -> [FoodItem] {
        let cal = Calendar.current, hour = cal.component(.hour, from: now)
        func key(_ e: FoodEntry) -> String { e.name.trimmingCharacters(in: .whitespaces).lowercased() }
        // What is already on that day's list would be a double.
        let listed = Set(entries.filter { cal.isDate($0.date, inSameDayAs: day) }.map(key))
        var score: [String: Double] = [:], newest: [String: FoodEntry] = [:]
        for e in entries {
            let k = key(e), days = now.timeIntervalSince(e.date) / 86400
            guard !k.isEmpty, !listed.contains(k), days < 60 else { continue }
            let apart = abs(cal.component(.hour, from: e.date) - hour)
            score[k, default: 0] += (min(apart, 24 - apart) <= 2 ? 3 : 1) * pow(0.5, max(0, days) / 14)
            if newest[k].map({ $0.date < e.date }) ?? true { newest[k] = e }
        }
        return score.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(limit).compactMap { newest[$0.key] }
            .map { FoodItem($0.name, $0.kcal, $0.protein, $0.carbs, $0.fat) }
    }
}
