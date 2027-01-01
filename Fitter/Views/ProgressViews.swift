import Charts
import SwiftUI

extension Target {
    func title(_ e: Exercise) -> String {
        switch call {
        case .start: "Start here"
        case .up: e.startKg == nil ? "Make it harder" : "Push for more weight"
        case .more: e.hold ? "Push for longer" : "Push for more reps"
        case .same: "Hold steady"
        case .down: e.startKg == nil ? "Make it easier" : "Go lighter"
        }
    }
    var symbol: String {
        switch call {
        case .start: "flag.fill"
        case .up: "arrow.up"
        case .more: "arrow.up.right"
        case .same: "equal"
        case .down: "arrow.down"
        }
    }
    var tint: Color {
        switch call {
        case .up, .more, .start: .brand
        case .same: .secondary
        case .down: .food
        }
    }
    /// "10 kg × 8", "12 reps" or "30 sec".
    func text(_ e: Exercise) -> String { kg > 0 ? "\(kg.short) kg × \(reps)" : "\(reps) \(e.hold ? "sec" : "reps")" }
}

/// The suggestion and its reason.
struct TargetLine: View {
    var target: Target
    var exercise: Exercise
    var lead: String?
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: target.symbol).bold().foregroundStyle(target.tint).frame(width: 38, height: 38).background(target.tint.opacity(0.15), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(target.title(exercise)).font(.subheadline.bold()).foregroundStyle(target.tint == .secondary ? Color.primary : target.tint)
                    Spacer()
                    Text(target.text(exercise)).font(.system(.title3, design: .rounded, weight: .bold)).monospacedDigit()
                }
                Text((lead.map { "\($0): " } ?? "") + target.why).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14).background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }
}

/// Every set ever recorded for one exercise.
struct ExerciseHistory: View {
    var exercise: Exercise
    var coach: Coach
    @State private var all = false

    var body: some View {
        let sessions = coach.sessions(exercise.id), best = coach.best(exercise.id)
        VStack(alignment: .leading, spacing: 12) {
            Text("Your record").font(.headline)
            if sessions.isEmpty { Text("Every set you do will show up here.").foregroundStyle(.secondary) }
            if let best { Text("Strongest: ≈ \(best.one) kg for one rep, worked out from your best set.").font(.subheadline).foregroundStyle(.secondary) }
            if sessions.count > 1 {
                Chart(sessions) { s in
                    let y = best == nil ? Double(s.sets.map(\.reps).max() ?? 0) : s.sets.map { Engine.oneRepMax(kg: $0.kg, reps: $0.reps) }.max() ?? 0
                    LineMark(x: .value("Day", s.date), y: .value("Strength", y)).interpolationMethod(.monotone).lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                    PointMark(x: .value("Day", s.date), y: .value("Strength", y)).symbolSize(40)
                }
                .foregroundStyle(Color.brand)
                .chartYScale(domain: .automatic(includesZero: false))
                .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)) } }
                .frame(height: 120)
                .accessibilityLabel(best == nil ? "Best set by workout" : "Estimated one-rep strength by workout")
            }
            ForEach(all ? sessions : Array(sessions.prefix(5))) { s in
                Divider()
                HStack {
                    Text(s.date.formatted(.dateTime.day().month(.abbreviated))).foregroundStyle(.secondary)
                    Spacer()
                    Text(line(s)).monospacedDigit().multilineTextAlignment(.trailing)
                }
                .font(.subheadline).accessibilityElement(children: .combine)
            }
            if sessions.count > 5, !all { Button("Show all \(sessions.count)") { withAnimation { all = true } }.font(.subheadline.weight(.semibold)) }
        }
    }

    /// "8 kg × 10, 9, 9", with a new part whenever the weight changed.
    private func line(_ s: Session) -> String {
        var parts: [(kg: Double, reps: [Int])] = []
        for set in s.sets { if parts.last?.kg == set.kg { parts[parts.count - 1].reps.append(set.reps) } else { parts.append((set.kg, [set.reps])) } }
        return parts.map { p in (p.kg > 0 ? "\(p.kg.short) kg × " : "") + p.reps.map(String.init).joined(separator: ", ") + (p.kg > 0 ? "" : exercise.hold ? " sec" : " reps") }.joined(separator: "\n")
    }
}
