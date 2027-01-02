import Foundation
import Testing
@testable import Fitter

@MainActor struct SpendingTests {
    private func answer(_ usage: [String: Any]?, model: String = "claude-opus-5-6") -> Data {
        var d: [String: Any] = ["model": model]; d["usage"] = usage
        return try! JSONSerialization.data(withJSONObject: d)
    }
    private func near(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) < 1e-9 } ?? false }

    @Test func addsUpEveryKindOfToken() {
        // 1,000 × $4 + 500 × $20 + 10,000 × $0.20 + 2,000 × $5, per million
        #expect(near(Spending.cost(answer(["input_tokens": 1000, "output_tokens": 500, "cache_read_input_tokens": 10000, "cache_creation_input_tokens": 2000])), 0.026))
        #expect(near(Spending.cost(answer(["input_tokens": 1000, "output_tokens": 0], model: "claude-opus-4-8")), 0.005))
        #expect(Spending.cost(answer(nil)) == nil && Spending.cost(Data("x".utf8)) == nil)
    }

    @Test func everyAttemptCountsOnce() {
        let u: [String: Any] = ["input_tokens": 1000, "output_tokens": 100, "iterations": [
            ["type": "message", "model": "claude-opus-5-6", "input_tokens": 1000, "output_tokens": 0], ["type": "fallback_message", "model": "claude-opus-4-8", "input_tokens": 1000, "output_tokens": 100],
        ]]
        #expect(near(Spending.cost(answer(u, model: "claude-opus-4-8")), 0.004 + 0.0075))
    }

    @Test func splitsByMonthAndFeatureAndSurvivesRestart() throws {
        let name = "spending-\(UUID().uuidString)", store = try #require(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        let jan = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 31, hour: 23))!, a = answer(["input_tokens": 1_000_000, "output_tokens": 0])
        let s = Spending(store: store)
        s.add(.food, a, now: jan); s.add(.food, a, now: jan); s.add(.coach, a, now: jan); s.add(.coach, a, now: jan.addingTimeInterval(7200))
        s.add(.coach, answer(nil), now: jan)
        let again = Spending(store: store)
        #expect(again.months == s.months && again.since == jan)
        #expect(again.total("2027-01") == .init(calls: 3, usd: 12) && again.sum(.food, "2027-01").usd == 8 && again.total("2027-02").usd == 4)
        #expect(again.total("2026-12") == .init())
    }

    @Test func dollars() { #expect([0, 0.004, 1.5, 1234.5].map(\.dollars) == ["$0.00", "under $0.01", "$1.50", "$1,234.50"]) }
}
