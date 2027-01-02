import SwiftData
import SwiftUI

/// A food idea in the list: picture first.
struct MealCard: View {
    var meal: MealIdea
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 170).overlay { Image(meal.photo).resizable().scaledToFill() }.clipped().accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(meal.name).font(.headline).foregroundStyle(Color.primary)
                Text("\(meal.minutes) min · \(meal.kcal.whole) kcal · \(meal.protein.whole) g protein").font(.footnote).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground)).clipShape(.rect(cornerRadius: 24)).contentShape(.rect)
    }
}

/// The recipe for one serving.
struct MealSheet: View {
    var meal: MealIdea
    var date: Date
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var hands = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Color.clear.frame(height: 250).overlay { Image(meal.photo).resizable().scaledToFill() }.clipShape(.rect(cornerRadius: 24)).accessibilityHidden(true)
                    facts
                    ingredients
                    method
                    Text("One serving. Protein \(meal.protein.whole) g, carbs \(meal.carbs.whole) g, fat \(meal.fat.whole) g. Brands differ, so check the label once. The photo is AI-made.")
                        .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 18)
                }
                .padding(.horizontal, 16).padding(.bottom, 16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(meal.name).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                Button {
                    context.insert(FoodEntry(date: date, name: meal.name, kcal: meal.kcal, protein: meal.protein, carbs: meal.carbs, fat: meal.fat))
                    dismiss()
                } label: { Text("I ate this").bold().frame(maxWidth: .infinity).padding(.vertical, 8) }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).padding(.horizontal, 16).padding(.vertical, 10).background(.bar)
            }
            .sheet(isPresented: $hands) { HandsView() }
        }
    }

    private var facts: some View {
        HStack {
            fact("\(meal.prep)", "min prep")
            fact(meal.cook > 0 ? "\(meal.cook)" : "0", "min cook")
            fact(meal.kcal.whole, "kcal")
            fact(meal.protein.whole, "g protein")
        }
        .card()
    }

    private func fact(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
            Text(label).font(.footnote).foregroundStyle(.secondary)
        }
        .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }

    private var ingredients: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Ingredients").font(.headline)
                Spacer()
                Button("Hand guide", systemImage: "hand.raised.fill") { hands = true }.font(.subheadline)
            }
            .padding(.bottom, 8)
            ForEach(meal.items) { i in
                Divider()
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(i.name)
                        if let hand = i.hand { Text(hand).font(.footnote).foregroundStyle(Color.food) }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(i.amount)
                        Text("\(i.item.kcal.whole) kcal").font(.footnote).foregroundStyle(.secondary)
                    }
                    .monospacedDigit()
                }
                .padding(.vertical, 9).accessibilityElement(children: .combine)
            }
            if !meal.extras.isEmpty {
                Divider()
                Text("Also: \(meal.extras.prefix(1).lowercased() + meal.extras.dropFirst())").font(.subheadline).foregroundStyle(.secondary).padding(.top, 10)
            }
        }
        .card()
    }

    private var method: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Method").font(.headline)
            ForEach(Array(meal.steps.enumerated()), id: \.offset) { n, step in
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text("\(n + 1)").font(.system(.body, design: .rounded, weight: .bold)).foregroundStyle(Color.food).frame(width: 16)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(step.text).fixedSize(horizontal: false, vertical: true)
                        if let m = step.minutes { Label("\(m) min", systemImage: "timer").font(.footnote).foregroundStyle(.secondary) }
                    }
                }
                .accessibilityElement(children: .combine)
            }
            Divider()
            Label(meal.tip, systemImage: "lightbulb.fill").font(.subheadline).foregroundStyle(.secondary)
        }
        .card()
    }
}

/// Turns grams into palms, fists, handfuls and thumbs.
struct HandsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var food = Hand.foods[0]
    @State private var grams = 150.0
    @State private var raw = false

    private var unit: (hand: Hand, grams: Double) {
        if raw, let r = food.raw { return (r.hand, r.grams) }
        return (food.hand, food.grams)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Food", selection: $food) { ForEach(Hand.foods) { Text($0.name).tag($0) } }
                    if food.raw != nil { Toggle("Weighed before cooking", isOn: $raw) }
                    Stepper("\(grams.whole) g", value: $grams, in: step...1000, step: step).monospacedDigit()
                    HStack(spacing: 16) {
                        Image(unit.hand.photo).resizable().scaledToFill().frame(width: 96, height: 72).clipShape(.rect(cornerRadius: 14)).accessibilityHidden(true)
                        Text(Hand.say(grams / unit.grams, unit.hand) ?? (grams < unit.grams ? "less than ½ \(unit.hand.rawValue)" : "more than 8 \(unit.hand.rawValue)s"))
                            .font(.system(.title2, design: .rounded, weight: .bold)).contentTransition(.numericText())
                    }
                    .padding(.vertical, 4)
                } footer: { Text("For an average adult hand, and easily 25% off. Weigh one palm of chicken once to see how close yours is.") }
                Section("The five measures") {
                    ForEach(Hand.allCases) { h in
                        VStack(alignment: .leading, spacing: 10) {
                            Color.clear.frame(height: 170).overlay { Image(h.photo).resizable().scaledToFill() }.clipShape(.rect(cornerRadius: 16)).accessibilityHidden(true)
                            Text(h.title).font(.headline)
                            Text(h.about).font(.subheadline).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 6)
                    }
                }
            }
            .navigationTitle("Hand guide").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            // Start somewhere sensible for the new food.
            .onChange(of: food) { raw = false; grams = food.grams }
            .onChange(of: raw) { grams = max(step, (grams / step).rounded() * step) }
        }
    }

    /// Small steps for things you eat by the spoon.
    private var step: Double { unit.grams < 50 ? 5 : 10 }
}
