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
                    Text("Burned vs eaten today").font(.headline)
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
                        Text("Movement today")
                        Spacer()
                        Text("\(e.active.whole) of \(e.moveGoal.whole) kcal").fontWeight(.semibold).monospacedDigit().foregroundStyle(Color.primary)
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
                Text("Move \(e.moveLeft.whole) kcal more today").font(.subheadline.bold())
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
        let ahead = e.deficit < 0
        return Insight(
            title: "Burned vs eaten today", value: "\(abs(e.deficit).whole) kcal \(ahead ? "ahead" : "deficit")", summary: todo(e),
            parts: [
                .init(value: "\(e.burned.whole) kcal", name: "Burned", text: "All your body has used since midnight: staying alive, moving and digesting. It keeps rising, even while you sit.", tint: .brand),
                .init(value: "\(e.eaten.whole) kcal", name: "Eaten", text: "The food you've logged today.", tint: .food),
                .init(value: "\(abs(e.deficit).whole) kcal", name: ahead ? "Ahead on food" : "Deficit",
                      text: ahead ? "You've eaten more than you've burned so far. That's normal early in the day, because your body keeps burning until midnight."
                          : "Burned minus eaten. This is what makes you lose fat." + (e.deficitGoal > 0 ? " The plan is about \(e.deficitGoal.whole) kcal by midnight." : "")),
                .init(value: "\(e.active.whole) of \(e.moveGoal.whole) kcal", name: "Movement", text: "Burned by moving only: steps, walks and workouts. Your \(e.steps.whole) steps alone are about \(e.stepKcal.whole) kcal.", tint: .brand),
                e.moveLeft >= 10
                    ? .init(value: "\(e.moveLeft.whole) kcal", name: "Still to move", text: "About \(steps(for: e.moveLeft).whole) steps or a \(walkMinutes(for: e.moveLeft).whole) min incline walk. One of them is enough.", tint: .brand)
                    : .init(value: "Done", name: "Still to move", text: "You've moved enough for today.", tint: .brand),
            ],
            steps: [("Body at rest since midnight", "\(e.resting.whole) kcal"),
                    (e.measured ? "Moving, from Apple Health" : "Moving, guessed from steps", "+ \(e.active.whole) kcal"),
                    ("Digesting food", "+ \(e.digesting.whole) kcal"), ("Burned", "\(e.burned.whole) kcal"), ("Eaten", "− \(e.eaten.whole) kcal"),
                    (ahead ? "Ahead on food" : "Deficit", "\(abs(e.deficit).whole) kcal")],
            note: "Moving more doesn't mean you can eat more: your food target already counts on this movement. Watches can be off by 20% or more, so the weekly scale trend has the last word.")
    }

    private func todo(_ e: EnergyDay) -> String {
        guard e.deficitGoal > 0 else { return "You're holding your weight, so burned and eaten should end up about equal by midnight." }
        return "You have two jobs today: eat up to your target, and finish your movement. Your body burns the rest by itself."
    }
}
