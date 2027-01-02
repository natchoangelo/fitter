import SwiftData
import SwiftUI

extension Session {
    /// "8 kg × 10, 9, 9", with a new part whenever the weight changed.
    func line(hold: Bool) -> String {
        var parts: [(kg: Double, reps: [Int])] = []
        for set in sets { if parts.last?.kg == set.kg { parts[parts.count - 1].reps.append(set.reps) } else { parts.append((set.kg, [set.reps])) } }
        return parts.map { p in (p.kg > 0 ? "\(p.kg.short) kg × " : "") + p.reps.map(String.init).joined(separator: ", ") + (p.kg > 0 ? "" : hold ? " sec" : " reps") }.joined(separator: "\n")
    }
}

extension WorkoutLog {
    var minutes: Int { Int((seconds / 60).rounded()) }
    var symbol: String { Plan.symbol(planID) }
    /// Every exercise in the order you did it.
    var exercises: [(id: String, session: Session)] {
        var order: [String] = []
        for s in sets where !order.contains(s.exercise) { order.append(s.exercise) }
        return order.map { id in (id, Session(date: date, sets: sets.filter { $0.exercise == id })) }
    }
}

/// One finished workout in a list.
struct WorkoutRow: View {
    var log: WorkoutLog
    var coach: Coach
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: log.symbol).foregroundStyle(Color.brand).frame(width: 38, height: 38).background(Color.brand.opacity(0.14), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(Plan.name(log.planID)).font(.headline).foregroundStyle(Color.primary)
                Text(log.date.formatted(.dateTime.weekday().day().month(.abbreviated).hour().minute())).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(log.minutes) min").font(.system(.body, design: .rounded, weight: .semibold)).foregroundStyle(Color.primary)
                Text(log.sets.isEmpty ? "\(coach.kcal(log).whole) kcal" : "\(log.sets.count) sets").font(.footnote).foregroundStyle(.secondary)
            }
            .monospacedDigit()
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// The newest workouts on the Train tab.
struct WorkoutLogCard: View {
    var coach: Coach
    @State private var open: WorkoutLog?
    @State private var all = false
    @State private var logging = false
    var body: some View {
        let logs = coach.workouts.sorted { $0.date > $1.date }
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Workout log").font(.headline)
                Spacer()
                if logs.count > 3 { Button("All \(logs.count)") { all = true }.font(.subheadline.weight(.semibold)) }
            }
            Button { logging = true } label: { Label("Log an F45 session", systemImage: "plus.circle.fill").font(.subheadline.weight(.semibold)) }
            if logs.isEmpty { Text("Every workout you save lands here.").font(.subheadline).foregroundStyle(.secondary) }
            ForEach(logs.prefix(3)) { l in
                Divider()
                Button { open = l } label: { WorkoutRow(log: l, coach: coach) }.buttonStyle(.plain)
            }
        }
        .card()
        .sheet(item: $open) { WorkoutDetail(log: $0, coach: coach) }
        .sheet(isPresented: $logging) { F45Sheet(coach: coach) }
        .sheet(isPresented: $all) { WorkoutHistory(coach: coach) }
    }
}

struct WorkoutHistory: View {
    var coach: Coach
    @Environment(\.dismiss) private var dismiss
    @State private var open: WorkoutLog?
    var body: some View {
        let months = Dictionary(grouping: coach.workouts) { Calendar.current.dateInterval(of: .month, for: $0.date)?.start ?? $0.date }.sorted { $0.key > $1.key }
        NavigationStack {
            List {
                ForEach(months, id: \.key) { month, logs in
                    Section {
                        ForEach(logs.sorted { $0.date > $1.date }) { l in Button { open = l } label: { WorkoutRow(log: l, coach: coach) }.buttonStyle(.plain) }
                    } header: {
                        HStack {
                            Text(month.formatted(.dateTime.month(.wide).year()))
                            Spacer()
                            Text("\(logs.count) \(logs.count == 1 ? "workout" : "workouts"), \(Duration.seconds(logs.reduce(0) { $0 + $1.seconds }).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))")
                        }
                    }
                }
            }
            .navigationTitle("Workout log").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .sheet(item: $open) { WorkoutDetail(log: $0, coach: coach) }
        }
    }
}

struct WorkoutDetail: View {
    var log: WorkoutLog
    var coach: Coach
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var asking = false
    var body: some View {
        let lifted = log.sets.reduce(0) { $0 + $1.kg * Double($1.reps) }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(log.date.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute())).foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        StatBox(value: "\(log.minutes)", unit: "min")
                        StatBox(value: (log.kcal > 0 ? "" : "≈ ") + coach.kcal(log).whole, unit: "kcal")
                        if !log.sets.isEmpty { StatBox(value: "\(log.sets.count)", unit: "sets") }
                    }
                    if !log.sets.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(Array(log.exercises.enumerated()), id: \.offset) { i, e in
                                if i > 0 { Divider() }
                                HStack(alignment: .firstTextBaseline) {
                                    Text(Exercise.byID[e.id]?.name ?? e.id)
                                    Spacer(minLength: 16)
                                    Text(e.session.line(hold: Exercise.byID[e.id]?.hold ?? false)).bold().monospacedDigit().multilineTextAlignment(.trailing)
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                        .card()
                        if lifted > 0 { Text("You moved \(lifted.whole) kg in total.").font(.footnote).foregroundStyle(.secondary) }
                    }
                    Button("Delete workout", role: .destructive) { asking = true }.frame(maxWidth: .infinity).padding(.top, 8)
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(Plan.name(log.planID)).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .confirmationDialog("Delete this workout for good?", isPresented: $asking, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { dismiss(); context.delete(log); try? context.save() }
            }
        }
    }
}

struct StatBox: View {
    var value: String
    var unit: String
    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(.system(.title3, design: .rounded, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(unit).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 6).padding(.vertical, 12).frame(maxWidth: .infinity)
        .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }
}
