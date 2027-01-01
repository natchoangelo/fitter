import SwiftUI

/// The "tell me more" behind a number.
struct Insight: Identifiable {
    var id: String { title }
    var title: String
    var value: String
    var summary: String
    /// The sum, line by line.
    var steps: [(String, String)] = []
    var note: String?
}

struct InsightSheet: View {
    var insight: Insight
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(insight.title).font(.headline).foregroundStyle(.secondary)
                    Text(insight.value).font(.system(size: 44, weight: .bold, design: .rounded)).minimumScaleFactor(0.5).lineLimit(1)
                }
                Text(insight.summary).font(.body)
                if !insight.steps.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(insight.steps.enumerated()), id: \.offset) { i, step in
                            if i > 0 { Divider() }
                            HStack(alignment: .firstTextBaseline) {
                                Text(step.0).foregroundStyle(.secondary)
                                Spacer(minLength: 16)
                                Text(step.1).fontWeight(.semibold).monospacedDigit().multilineTextAlignment(.trailing)
                            }
                            .padding(.vertical, 12)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.horizontal, 16)
                    .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18))
                }
                if let note = insight.note { Text(note).font(.footnote).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
            .padding(.top, 8)
        }
        .background(Color(.systemGroupedBackground))
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

private struct Explains: ViewModifier {
    var insight: Insight
    @State private var shown = false
    func body(content: Content) -> some View {
        Button { shown = true } label: { content.contentShape(.rect) }
            .buttonStyle(PressStyle())
            .accessibilityHint("Shows how this is worked out")
            .sheet(isPresented: $shown) { InsightSheet(insight: insight) }
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

extension View {
    func explains(_ insight: Insight) -> some View { modifier(Explains(insight: insight)) }
    func card() -> some View {
        padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24))
    }
}

struct Tile: View {
    var label: String
    var value: String
    var unit = ""
    var symbol: String
    var tint: Color = .brand
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(value).font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
                    Text(unit).font(.footnote).foregroundStyle(.secondary)
                }
                .lineLimit(1).minimumScaleFactor(0.7)
                Text(label).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .card()
        .accessibilityElement(children: .combine)
    }
}

struct Bar: View {
    var fraction: Double
    var tint: Color
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(tint.opacity(0.18))
                Capsule().fill(tint).frame(width: g.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

extension Double {
    var whole: String { formatted(.number.precision(.fractionLength(0))) }
    var one: String { formatted(.number.precision(.fractionLength(1))) }
    var two: String { formatted(.number.precision(.fractionLength(2))) }
    var short: String { formatted(.number.precision(.fractionLength(0...1))) }
    var signed: String { formatted(.number.precision(.fractionLength(1)).sign(strategy: .always(includingZero: false))) }
}

extension Color {
    static let brand = Color("AccentColor")
    static let food = Color.orange
    static let protein = Color.blue
}

// MARK: - The explanations

extension Coach {
    private var burnSteps: [(String, String)] {
        if let m = measuredBurn {
            return [("Formula guess", "\(formulaBurn.whole) kcal"), ("Measured from your data", "\(m.whole) kcal")]
        }
        return [("Body at rest", "\(resting.whole) kcal"), ("Moving and training", "× \(profile.activityRaw.formatted())"), ("You burn", "\(burn.whole) kcal")]
    }

    var caloriesInsight: Insight {
        Insight(title: "Calories left today", value: "\(left.whole) kcal",
                summary: left >= 0 ? "Eat up to this and you stay on track." : "You are over today. One day changes little: look at the week instead, and don't skip meals tomorrow.",
                steps: burnSteps + [("Cut for fat loss", "− \((burn - target).whole) kcal"), ("Target", "\(target.whole) kcal"), ("Eaten", "− \(eaten.whole) kcal")],
                note: measuredBurn == nil ? "Training is already included, so don't add it again. After about 3 weeks of weigh-ins and food logs, the guess is replaced by your measured burn." : "Training is already included, so don't add it again. Your target updates every Monday.")
    }

    var weekInsight: Insight {
        Insight(title: "This week", value: "\((weekBudget - weekEaten).whole) kcal left",
                summary: "Your body counts weeks, not meals. A big dinner fits if the week still adds up.",
                steps: [("Daily target", "\(target.whole) kcal"), ("Days counted", "× \(budgetDays)"), ("Week budget", "\(weekBudget.whole) kcal"), ("Eaten", "− \(weekEaten.whole) kcal")],
                note: firstWeek ? "You started on \(startDay.formatted(.dateTime.weekday(.wide))), so only the days since then count this week." : nil)
    }

    var proteinInsight: Insight {
        Insight(title: "Protein target", value: "\(protein.whole) g",
                summary: "Protein keeps you full and protects muscle, so the weight you lose is mostly fat.",
                steps: [("Healthy weight for your height", "\(min(kg, Engine.weight(bmi: Engine.healthyBMI, cm: profile.heightCm)).one) kg"), ("Protein per kg", "× 1.9 g"), ("Target", "\(protein.whole) g")],
                note: "For scale: 250 g of skyr has 27 g, a scoop of whey 24 g.")
    }

    var weightInsight: Insight {
        Insight(title: "Trend weight", value: "\(kg.one) kg",
                summary: "Water, salt and food can move the scale by 1 to 2 kg in a day. The trend smooths that out, so trust it over any single morning.",
                steps: [("Last weigh-in", weights.last.map { "\($0.value.one) kg" } ?? "–"), ("Trend", "\(kg.one) kg"), ("Change since start", "\((-lost).signed) kg"), ("Plan per week", "\((-kgPerWeek).signed) kg")],
                note: "Each new day moves the trend 15% of the way to the scale.")
    }

    var kiloInsight: Insight {
        Insight(title: "1 kg of fat", value: "7,700 kcal",
                summary: "To lose 1 kg of fat, you burn about 7,700 kcal more than you eat. Here is what that takes.",
                steps: [("At your plan, \((burn - target).whole) a day", burn > target ? "\((7700 / (burn - target)).whole) days" : "–"),
                        ("30 min flat walk", "\((7700 / Engine.walkKcal(kg: kg, kmh: 5, incline: 0, minutes: 30)).whole) walks"),
                        ("30 min walk at 10% incline", "\((7700 / Engine.walkKcal(kg: kg, kmh: 5, incline: 10, minutes: 30)).whole) walks"),
                        ("Skipping one 140 kcal beer a day", "55 days")],
                note: "This is an average. Early weight loss is faster because much of it is water.")
    }

    var bankedInsight: Insight {
        Insight(title: "Fat lost on paper", value: "\((banked / Engine.kcalPerKg).two) kg",
                summary: "Each finished day, what you burned minus what you ate goes in the bank. 7,700 kcal makes 1 kg. The burn here comes from the formula, so paper and scale check each other.",
                steps: [("Full days logged", "\(fullDays.count)"), ("Calories banked", "\(banked.whole) kcal"), ("÷ 7,700", "\((banked / Engine.kcalPerKg).two) kg"), ("The scale trend says", "\(lost.one) kg")],
                note: "If paper and scale stay far apart for weeks, either some food is not being logged, or your body burns more or less than the formula.")
    }

    var waistInsight: Insight {
        var steps: [(String, String)] = [("Your height", "\(profile.heightCm.short) cm"), ("÷ 2", "\(waistGoal.short) cm")]
        if let waist, let need = kgToWaistGoal {
            steps += [("Your waist", "\(waist.short) cm"), ("To lose", "\(max(0, waist - waistGoal).short) cm")]
            if need > 0 { steps.append(("About 1 cm per kg", "≈ \(need.short) kg")) }
            if let w = weeksToWaistGoal, need > 0 { steps.append(("At your plan", "≈ \(w) weeks")) }
        }
        return Insight(title: "Waist goal", value: "under \(waistGoal.short) cm",
                       summary: "Waist under half your height is linked to lower risk of heart disease and diabetes. It says more than weight, because it tracks belly fat.",
                       steps: steps, note: "Measure at belly-button height, standing relaxed, after breathing out.")
    }
}
