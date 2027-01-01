import SwiftData
import SwiftUI

struct OnboardingView: View {
    @Environment(\.modelContext) private var context
    @Environment(Health.self) private var health
    @State private var born = Calendar.current.date(from: DateComponents(year: 1990, month: 1, day: 1))!
    @State private var sex = Sex.male
    @State private var cm: Double?
    @State private var kg: Double?
    @State private var activity = Activity.light

    private var adultBefore: Date { Calendar.current.date(byAdding: .year, value: -18, to: .now)! }
    private var valid: Bool { (120...230).contains(cm ?? 0) && (35...300).contains(kg ?? 0) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Born", selection: $born, in: ...adultBefore, displayedComponents: .date)
                    Picker("Sex", selection: $sex) { ForEach(Sex.allCases) { Text($0.label).tag($0) } }
                    LabeledContent("Height") { TextField("cm", value: $cm, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                    LabeledContent("Weight") { TextField("kg", value: $kg, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                    Picker("My days", selection: $activity) { ForEach(Activity.allCases) { Text($0.label).tag($0) } }
                } footer: {
                    Text("Used only to work out your calories. Stays on this phone.")
                }
            }
            .navigationTitle("About you")
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 14) {
                    if valid, let cm, let kg { plan(cm, kg) }
                    Button { start() } label: { Text("Start").bold().frame(maxWidth: .infinity).padding(.vertical, 8) }
                        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).disabled(!valid)
                }
                .padding().background(.bar)
            }
        }
    }

    /// Sits above the keyboard, so you see the answer as you type.
    private func plan(_ cm: Double, _ kg: Double) -> some View {
        let burn = Engine.restingBurn(kg: kg, cm: cm, age: Engine.age(born: born, on: .now), sex: sex) * activity.rawValue
        let eat = Engine.calorieTarget(burn: burn, kgPerWeek: Pace.steady.rawValue, sex: sex)
        return HStack {
            ForEach([("You burn", "\(burn.whole) kcal"), ("Eat", "\(eat.whole) kcal"), ("Waist goal", "under \(Engine.waistGoal(cm: cm).short) cm")], id: \.0) { name, value in
                VStack(spacing: 2) { Text(name).font(.caption).foregroundStyle(.secondary); Text(value).font(.subheadline.bold()).monospacedDigit() }
                    .frame(maxWidth: .infinity).accessibilityElement(children: .combine)
            }
        }
    }

    private func start() {
        guard let cm, let kg else { return }
        context.insert(Profile(born: born, sex: sex, heightCm: cm, startKg: kg, activity: activity, pace: .steady))
        context.insert(WeighIn(date: .now, kg: kg))
        try? context.save()
        Task { await health.connect(context) }
    }
}

struct SettingsView: View {
    @Bindable var profile: Profile
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(Health.self) private var health
    @State private var hasKey = FoodAI.hasKey
    @State private var keySheet = false
    @AppStorage("tone") private var tone = Tone.brutal

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Pace", selection: $profile.paceRaw) { ForEach(Pace.allCases) { Text($0.label).tag($0.rawValue) } }.pickerStyle(.segmented)
                } header: { Text("Pace") } footer: {
                    Text("About \(profile.paceRaw.formatted()) kg a week, a cut of \((profile.paceRaw * 1100).whole) kcal a day. Calories never go under \(Engine.calorieFloor(profile.sex).whole).")
                }
                Section {
                    Picker("Tone", selection: $tone) { ForEach(Tone.allCases) { Text($0.label).tag($0) } }.pickerStyle(.segmented)
                } header: { Text("Motivation") } footer: { Text("The line at the top of Today. Brutal insults you and swears. Switch it down on days that isn't funny.") }
                Section("You") {
                    DatePicker("Born", selection: $profile.born, in: ...Date.now, displayedComponents: .date)
                    Picker("Sex", selection: $profile.sexRaw) { ForEach(Sex.allCases) { Text($0.label).tag($0.rawValue) } }
                    Stepper("Height \(profile.heightCm.short) cm", value: $profile.heightCm, in: 120...230)
                    Picker("My days", selection: $profile.activityRaw) { ForEach(Activity.allCases) { Text($0.label).tag($0.rawValue) } }
                }
                Section {
                    Button { keySheet = true } label: { LabeledContent("AI key", value: hasKey ? "Added" : "None") }.foregroundStyle(Color.primary)
                    Button("Connect Apple Health") { Task { await health.connect(context) } }.disabled(!health.available)
                } footer: {
                    Text("Food photos and what you write in the food chat are sent to Anthropic for the estimate. Body photos, weight and measurements are sent only when you ask the trainer for a review. Your food, weight and training history is sent only when you ask for a forecast.")
                }
                Section {
                    Text("Fitter gives estimates, not medical advice. Stop training and see a doctor if you get chest pain, dizziness or unusual breathlessness.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .sheet(isPresented: $keySheet, onDismiss: { hasKey = FoodAI.hasKey }) { AIKeyView() }
        }
    }
}

struct AIKeyView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var failed = false
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Anthropic API key", text: $key).textContentType(.password).autocorrectionDisabled().textInputAutocapitalization(.never)
                } footer: {
                    Text("Create one at platform.claude.com and set a low monthly spending limit there. It is stored in this phone's Keychain only.")
                }
                if failed { Text("Couldn't save the key.").foregroundStyle(.red) }
                if FoodAI.hasKey { Button("Remove key", role: .destructive) { Keychain.save(""); dismiss() } }
            }
            .navigationTitle("AI key").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { if Keychain.save(key) { dismiss() } else { failed = true } }.disabled(key.isEmpty) }
            }
        }
        .presentationDetents([.medium])
    }
}
