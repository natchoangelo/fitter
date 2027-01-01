import Foundation
import HealthKit
import Observation
import SwiftData

@MainActor @Observable final class Health {
    var steps: Double?
    var restingHR: Double?
    var vo2max: Double?

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private let demo: Bool

    private static let bpm = HKUnit.count().unitDivided(by: .minute())
    private static let vo2 = HKUnit(from: "ml/kg*min")
    private static let types: Set<HKObjectType> = [
        HKQuantityType(.bodyMass), HKQuantityType(.stepCount), HKQuantityType(.restingHeartRate), HKQuantityType(.vo2Max),
    ]

    init(demo: Bool = false) {
        self.demo = demo
        if demo { steps = 7420; restingHR = 66; vo2max = 36.4 }
    }

    var available: Bool { HKHealthStore.isHealthDataAvailable() }
    /// Apple never tells an app whether reading was allowed, only that we asked.
    var asked: Bool {
        get { UserDefaults.standard.bool(forKey: "healthAsked") }
        set { UserDefaults.standard.set(newValue, forKey: "healthAsked") }
    }

    func connect(_ context: ModelContext) async {
        guard available, !demo else { return }
        try? await store.requestAuthorization(toShare: [], read: Self.types)
        asked = true
        await refresh(context)
    }

    func refresh(_ context: ModelContext) async {
        guard available, asked, !demo else { return }
        steps = await stepsToday()
        restingHR = await samples(.restingHeartRate, days: 30).last?.quantity.doubleValue(for: Self.bpm)
        vo2max = await samples(.vo2Max, days: 180).last?.quantity.doubleValue(for: Self.vo2)
        await importWeights(context)
    }

    private func stepsToday() async -> Double? {
        let start = Calendar.current.startOfDay(for: .now)
        let q = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.stepCount), predicate: HKQuery.predicateForSamples(withStart: start, end: nil)),
            options: .cumulativeSum)
        return try? await q.result(for: store)?.sumQuantity()?.doubleValue(for: .count())
    }

    private func samples(_ id: HKQuantityTypeIdentifier, days: Int) async -> [HKQuantitySample] {
        let start = Calendar.current.date(byAdding: .day, value: -days, to: .now)
        let q = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(id), predicate: HKQuery.predicateForSamples(withStart: start, end: nil))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        return (try? await q.result(for: store)) ?? []
    }

    /// Takes the first weight of each day. Never replaces one you typed or edited.
    private func importWeights(_ context: ModelContext) async {
        let cal = Calendar.current
        let found = await samples(.bodyMass, days: 90)
        let existing = (try? context.fetch(FetchDescriptor<WeighIn>())) ?? []
        var taken = Set(existing.map { cal.startOfDay(for: $0.date) }).union(Self.ignoredDays)
        for s in found {
            let day = cal.startOfDay(for: s.startDate)
            guard taken.insert(day).inserted else { continue }
            context.insert(WeighIn(date: s.startDate, kg: s.quantity.doubleValue(for: .gramUnit(with: .kilo)), fromHealth: true))
        }
    }

    /// Days you deleted, so the import doesn't bring them back.
    static var ignoredDays: Set<Date> {
        get { Set((UserDefaults.standard.array(forKey: "ignoredWeights") as? [Date]) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: "ignoredWeights") }
    }
}
