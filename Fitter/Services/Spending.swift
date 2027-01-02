import Foundation
import Observation

/// What the AI costs, added up from the usage that comes with every answer. In US dollars, kept on the phone.
@MainActor @Observable final class Spending {
    enum Feature: String, CaseIterable, Identifiable {
        case coach, food, trainer, forecast
        var id: String { rawValue }
        var name: String { switch self { case .coach: "Coach chat"; case .food: "Food estimates"; case .trainer: "Body photo reviews"; case .forecast: "Forecasts" } }
        var symbol: String { switch self { case .coach: "bubble.left.and.text.bubble.right"; case .food: "fork.knife"; case .trainer: "figure"; case .forecast: "chart.line.downtrend.xyaxis" } }
    }

    struct Sum: Codable, Equatable { var calls = 0; var usd = 0.0 }

    /// "2027-01" → feature → what it cost.
    private(set) var months: [String: [String: Sum]] = [:]
    /// The first counted answer. Anything before it is only in the Anthropic account.
    private(set) var since: Date?
    @ObservationIgnored private let store: UserDefaults?

    static let shared: Spending = {
        #if DEBUG
        if CommandLine.arguments.contains("-demo") { return Spending(demo: .now) }
        #endif
        return Spending(store: .standard)
    }()

    init(store: UserDefaults?) {
        self.store = store
        if let d = store?.data(forKey: "aiSpending"), let m = try? JSONDecoder().decode([String: [String: Sum]].self, from: d) { months = m }
        since = store?.object(forKey: "aiSpendingSince") as? Date
    }

    func add(_ feature: Feature, _ answer: Data, now: Date = .now) {
        guard let usd = Self.cost(answer) else { return }
        var s = months[Self.key(now), default: [:]][feature.rawValue] ?? Sum()
        s.calls += 1; s.usd += usd
        months[Self.key(now), default: [:]][feature.rawValue] = s
        if since == nil { since = now; store?.set(now, forKey: "aiSpendingSince") }
        store?.set(try? JSONEncoder().encode(months), forKey: "aiSpending")
    }

    func total(_ month: String) -> Sum { (months[month] ?? [:]).values.reduce(into: Sum()) { $0.calls += $1.calls; $0.usd += $1.usd } }
    func sum(_ f: Feature, _ month: String) -> Sum { months[month]?[f.rawValue] ?? Sum() }

    nonisolated static func key(_ d: Date) -> String { let c = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: d); return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0) }
    nonisolated static func start(_ key: String) -> Date {
        let p = key.split(separator: "-").compactMap { Int($0) }
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: p.first, month: p.last)) ?? .now
    }

    // MARK: Prices

    /// Dollars per million tokens, from Anthropic's price list in December 2026.
    struct Price { var input, output, cacheRead, cacheWrite: Double }
    nonisolated static func price(_ model: String) -> Price {
        switch model {
        case _ where model.hasPrefix("claude-opus-5-5") || model.hasPrefix("claude-opus-5-6"): Price(input: 4, output: 20, cacheRead: 0.2, cacheWrite: 5)
        case _ where model.hasPrefix("claude-opus"): Price(input: 5, output: 25, cacheRead: 0.5, cacheWrite: 6.25)
        case _ where model.hasPrefix("claude-sonnet-5"): Price(input: 2, output: 10, cacheRead: 0.2, cacheWrite: 2.5)
        default: Price(input: 5, output: 25, cacheRead: 0.5, cacheWrite: 6.25)
        }
    }

    /// Nil when the answer doesn't say what it used.
    nonisolated static func cost(_ answer: Data) -> Double? {
        guard let raw = try? JSONSerialization.jsonObject(with: answer) as? [String: Any], let usage = raw["usage"] as? [String: Any] else { return nil }
        let model = raw["model"] as? String ?? FoodAI.model
        // When another model had to step in, each attempt is listed and billed by itself.
        let attempts = usage["iterations"] as? [[String: Any]] ?? []
        var millionths = 0.0
        for u in attempts.isEmpty ? [usage] : attempts {
            let p = price(u["model"] as? String ?? model)
            func tokens(_ k: String) -> Double { (u[k] as? NSNumber)?.doubleValue ?? 0 }
            millionths += tokens("input_tokens") * p.input
            millionths += tokens("output_tokens") * p.output
            millionths += tokens("cache_read_input_tokens") * p.cacheRead
            millionths += tokens("cache_creation_input_tokens") * p.cacheWrite
        }
        return millionths / 1_000_000
    }

    #if DEBUG
    /// Made-up months for screenshots and tests. Nothing is saved.
    convenience init(demo now: Date) {
        self.init(store: nil)
        let sample: [[Feature: Sum]] = [[.coach: Sum(calls: 46, usd: 1.84), .food: Sum(calls: 38, usd: 0.57), .trainer: Sum(calls: 1, usd: 0.05), .forecast: Sum(calls: 2, usd: 0.06)],
                                        [.food: Sum(calls: 61, usd: 0.92), .trainer: Sum(calls: 2, usd: 0.1), .forecast: Sum(calls: 4, usd: 0.12)], [.food: Sum(calls: 22, usd: 0.33)]]
        for (i, m) in sample.enumerated() {
            let d = Calendar.current.date(byAdding: .month, value: -i, to: now)!
            months[Self.key(d)] = Dictionary(uniqueKeysWithValues: m.map { ($0.key.rawValue, $0.value) })
            since = Self.start(Self.key(d))
        }
    }
    #endif
}

extension Double {
    /// Under a cent is still something.
    var dollars: String { self > 0 && self < 0.01 ? "under $0.01" : "$" + formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "en_US"))) }
}
