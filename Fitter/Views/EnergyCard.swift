import SwiftUI

/// Burned − eaten = deficit, live, and how much moving is left today.
struct EnergyCard: View {
    var coach: Coach
    @Environment(Health.self) private var health
    @Environment(\.modelContext) private var context

    var body: some View {
        let e = coach.energy(steps: health.steps, active: health.active)
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Burned vs eaten").font(.headline)
                    Spacer()
                    if health.steps != nil { Label("\(e.steps.whole) steps", systemImage: "shoeprints.fill").font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary) }
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    number(e.burned, "Burned", .brand)
                    sign("−")
                    number(e.eaten, "Eaten", .food)
                    sign("=")
                    number(abs(e.deficit), e.deficit >= 0 ? "Deficit" : "Ahead on food", .primary)
                }
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("Movement")
                        Spacer()
                        Text("\(e.active.whole) / \(e.moveGoal.whole) kcal").fontWeight(.semibold).monospacedDigit().foregroundStyle(Color.primary)
                    }
                    .font(.footnote).foregroundStyle(.secondary)
                    Bar(fraction: e.active / max(e.moveGoal, 1), tint: .brand)
                }
                left(e)
            }
            .accessibilityElement(children: .combine)
            .explains(coach.energyInsight(e))
            if health.link == .ask {
                Button { Task { await health.connect(context) } } label: { Label("Use Apple Watch calories", systemImage: "applewatch").frame(maxWidth: .infinity).padding(.vertical, 4) }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule)
            }
        }
        .card()
    }

    @ViewBuilder private func left(_ e: EnergyDay) -> some View {
        if e.moveLeft >= 10 {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(e.moveLeft.whole) kcal left to burn").font(.subheadline.bold())
                Text("≈ \(coach.steps(for: e.moveLeft).whole) steps or \(coach.walkMinutes(for: e.moveLeft).whole) min incline walk").font(.footnote).foregroundStyle(.secondary)
            }
        } else {
            Label("Movement done for today", systemImage: "checkmark.circle.fill").font(.subheadline.bold()).foregroundStyle(.tint)
        }
    }

    private func sign(_ s: String) -> some View { Text(s).font(.title3.weight(.semibold)).foregroundStyle(.tertiary) }

    private func number(_ v: Double, _ label: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v.whole).font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit().foregroundStyle(tint).contentTransition(.numericText())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Coach {
    func energyInsight(_ e: EnergyDay) -> Insight {
        Insight(title: e.deficit >= 0 ? "Deficit so far" : "Ahead on food", value: "\(abs(e.deficit).whole) kcal",
                summary: deficitGoalText(e),
                steps: [("Body at rest since midnight", "\(e.resting.whole) kcal"),
                        (e.measured ? "Moving, from Apple Health" : "Moving, guessed from steps", "+ \(e.active.whole) kcal"),
                        ("Digesting food", "+ \(e.digesting.whole) kcal"), ("Burned", "\(e.burned.whole) kcal"), ("Eaten", "− \(e.eaten.whole) kcal"),
                        ("Your \(e.steps.whole) steps alone", "≈ \(e.stepKcal.whole) kcal"),
                        ("Movement for the whole day", "\(e.moveGoal.whole) kcal"), ("Left to burn", "\(e.moveLeft.whole) kcal")],
                note: "Your food target already counts on this movement, so burning more doesn't mean eating more. Watches can be off by 20% or more, which is why the weekly scale trend has the last word.")
    }

    private func deficitGoalText(_ e: EnergyDay) -> String {
        guard e.deficitGoal > 0 else { return "You're holding your weight, so burned and eaten should end up about equal by midnight." }
        return "The plan is about \(e.deficitGoal.whole) kcal by midnight. Two things get you there: eat up to your target, and finish today's movement. Your body burns the rest by itself."
    }
}
