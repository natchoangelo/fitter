import SwiftData
import SwiftUI

/// Saves a class after you've done it.
struct F45Sheet: View {
    var coach: Coach
    @State private var date: Date
    @State private var minutes = Plan.f45Minutes
    /// What the Watch said. Empty means the average is used.
    @State private var watch: Double?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @FocusState private var typing: Bool

    /// `day` is the day picked in the week. An earlier one starts at 6 pm, anything else is now.
    init(coach: Coach, day: Date? = nil) {
        self.coach = coach
        let earlier = day.flatMap { $0 < coach.today ? Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: $0) : nil }
        _date = State(initialValue: earlier ?? .now)
    }

    private var average: Double { Engine.f45Kcal(kg: coach.kg, minutes: minutes) }
    private var valid: Bool { watch.map { (1...3000).contains($0) } ?? true }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("When", selection: $date, in: ...Date.now)
                    Stepper("\(minutes.whole) min", value: $minutes, in: 15...120, step: 5)
                }
                Section {
                    HStack {
                        Text("Calories")
                        Spacer()
                        TextField("≈ \(average.whole)", value: $watch, format: .number.precision(.fractionLength(0)))
                            .keyboardType(.numberPad).multilineTextAlignment(.trailing).focused($typing).monospacedDigit()
                            .accessibilityLabel("Calories")
                        Text("kcal").foregroundStyle(.secondary)
                    }
                } footer: { Text("Leave it empty to use the average for your weight, or type the total from your Watch.") }
            }
            .navigationTitle("F45 session").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.bold().disabled(!valid) }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color(.systemGroupedBackground))
    }

    private func save() {
        typing = false
        // Let the text field hand over its last value first.
        DispatchQueue.main.async {
            guard valid else { return }
            context.insert(WorkoutLog(date: min(date, .now), planID: Plan.f45ID, seconds: minutes * 60, kcal: watch ?? 0))
            try? context.save()
            dismiss()
        }
    }
}
