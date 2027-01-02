import Foundation
import HealthKit
import Observation
import SwiftData

@MainActor @Observable final class Health {
    var steps: Double?
    /// Calories from moving today. Needs an Apple Watch to be any good.
    var active: Double?
    /// The same for each day of the last week, by its midnight.
    var activeByDay: [Date: Double] = [:]
    /// There is something Apple Health hasn't asked you about yet.
    var canAsk = false
    /// Apple's permission sheet is up.
    var asking = false
    var restingHR: Double?
    var vo2max: Double?
    /// Apple Health has at least one weight for us.
    var hasWeight = false

    enum Link: String { case unavailable = "Not available", sample = "Sample data", ask = "Connect", connected = "Connected", empty = "No data yet" }
    /// Apple doesn't say whether you allowed reading, so "connected" means data is really coming in.
    var link: Link {
        if demo { return .sample }
        if !available { return .unavailable }
        if canAsk || !asked { return .ask }
        return steps != nil || active != nil || restingHR != nil || vo2max != nil || hasWeight ? .connected : .empty
    }

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private let demo: Bool

    private static let bpm = HKUnit.count().unitDivided(by: .minute())
    private static let vo2 = HKUnit(from: "ml/kg*min")
    private static let types: Set<HKObjectType> = [
        HKQuantityType(.bodyMass), HKQuantityType(.stepCount), HKQuantityType(.activeEnergyBurned), HKQuantityType(.restingHeartRate), HKQuantityType(.vo2Max),
    ]

    init(demo: Bool = false) {
        self.demo = demo
        if demo { steps = 7420; active = 412; restingHR = 66; vo2max = 36.4
            let today = Calendar.current.startOfDay(for: .now)
            for (n, kcal) in [520.0, 610, 340, 580, 470, 690].enumerated() { activeByDay[Calendar.current.date(byAdding: .day, value: -n - 1, to: today)!] = kcal }
        }
    }

    var available: Bool { HKHealthStore.isHealthDataAvailable() }
    /// Apple never tells an app whether reading was allowed, only that we asked.
    var asked: Bool {
        get { UserDefaults.standard.bool(forKey: "healthAsked") }
        set { UserDefaults.standard.set(newValue, forKey: "healthAsked") }
    }

    func connect(_ context: ModelContext) async {
        guard available, !demo else { return }
        asking = true
        try? await store.requestAuthorization(toShare: [], read: Self.types)
        asked = true
        asking = false
        await refresh(context)
    }

    func refresh(_ context: ModelContext) async {
        guard available, !demo else { return }
        canAsk = (try? await store.statusForAuthorizationRequest(toShare: [], read: Self.types)) == .shouldRequest
        guard asked else { return }
        steps = await today(.stepCount, .count())
        active = await today(.activeEnergyBurned, .kilocalorie())
        activeByDay = await week(.activeEnergyBurned, .kilocalorie())
        restingHR = await samples(.restingHeartRate, days: 30).last?.quantity.doubleValue(for: Self.bpm)
        vo2max = await samples(.vo2Max, days: 180).last?.quantity.doubleValue(for: Self.vo2)
        await importWeights(context)
    }

    /// Adds up iPhone and Watch without counting anything twice.
    private func today(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit) async -> Double? {
        let start = Calendar.current.startOfDay(for: .now)
        let q = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(id), predicate: HKQuery.predicateForSamples(withStart: start, end: nil)),
            options: .cumulativeSum)
        return try? await q.result(for: store)?.sumQuantity()?.doubleValue(for: unit)
    }

    private func week(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit) async -> [Date: Double] {
        let cal = Calendar.current, today = cal.startOfDay(for: .now), start = cal.date(byAdding: .day, value: -7, to: today)!
        let q = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(id), predicate: HKQuery.predicateForSamples(withStart: start, end: nil)),
            options: .cumulativeSum, anchorDate: today, intervalComponents: DateComponents(day: 1))
        guard let found = try? await q.result(for: store) else { return [:] }
        return found.statistics().reduce(into: [:]) { $0[cal.startOfDay(for: $1.startDate)] = $1.sumQuantity()?.doubleValue(for: unit) }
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
        hasWeight = !found.isEmpty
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
