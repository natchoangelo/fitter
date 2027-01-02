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
    @State private var f45 = false
    @AppStorage("tone") private var tone = Tone.brutal

    private var adultBefore: Date { Calendar.current.date(byAdding: .year, value: -18, to: .now)! }
    private var valid: Bool { (120...230).contains(cm ?? 0) && (35...300).contains(kg ?? 0) }

    var body: some View {
        NavigationStack {
            Form {
                Section { Toggle("I go to F45 classes", isOn: $f45) } footer: {
                    Text(f45 ? "Your week: 2 strength, 2 F45, 2 walk days and a rest day." : "Your week: 3 strength, 3 walk days and a rest day.")
                }
                Section {
                    Picker("Tone", selection: $tone) { ForEach(Tone.allCases) { Text($0.label).tag($0) } }.pickerStyle(.segmented)
                } header: { Text("Motivation") } footer: { Text("A line at the top of Today. Brutal insults you and swears.") }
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
        health.asking = true // the body check waits for Apple's sheet
        let profile = Profile(born: born, sex: sex, heightCm: cm, startKg: kg, activity: activity, pace: .steady)
        profile.f45 = f45
        context.insert(profile)
        context.insert(WeighIn(date: .now, kg: kg))
        try? context.save()
        Task { await health.connect(context); health.asking = false }
    }
}

struct SettingsView: View {
    @Bindable var profile: Profile
    var coach: Coach
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(Health.self) private var health
    @State private var hasKey = FoodAI.hasKey
    @State private var keySheet = false
    @State private var healthHelp = false
    @Environment(\.openURL) private var openURL
    @AppStorage("tone") private var tone = Tone.brutal

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Pace", selection: $profile.paceRaw) { ForEach(Pace.allCases) { Text($0.label).tag($0.rawValue) } }.pickerStyle(.segmented)
                    Stepper("\(profile.weekDeficit.whole) kcal") { step(1) } onDecrement: { step(-1) }.monospacedDigit().accessibilityIdentifier("weekDeficit")
                } header: { Text("Weekly deficit target") } footer: {
                    Text(deficitText)
                }
                Section {
                    Picker("Tone", selection: $tone) { ForEach(Tone.allCases) { Text($0.label).tag($0) } }.pickerStyle(.segmented)
                } header: { Text("Motivation") } footer: { Text("The line at the top of Today. Brutal insults you and swears. Switch it down on days that isn't funny.") }
                ReminderSection()
                Section("You") {
                    DatePicker("Born", selection: $profile.born, in: ...Date.now, displayedComponents: .date)
                    Picker("Sex", selection: $profile.sexRaw) { ForEach(Sex.allCases) { Text($0.label).tag($0.rawValue) } }
                    Stepper("Height \(profile.heightCm.short) cm", value: $profile.heightCm, in: 120...230)
                    Toggle("I go to F45 classes", isOn: $profile.f45)
                    Picker("My days", selection: $profile.activityRaw) { ForEach(Activity.allCases) { Text($0.label).tag($0.rawValue) } }
                }
                Section {
                    Button { keySheet = true } label: { LabeledContent("AI key", value: hasKey ? "Added" : "None") }.foregroundStyle(Color.primary)
                    NavigationLink { SpendingView() } label: { LabeledContent("AI costs", value: "\(Spending.shared.total(Spending.key(.now)).usd.dollars) this month") }
                    if health.link == .ask {
                        Button("Connect Apple Health") { Task { await health.connect(context) } }
                    } else {
                        Button { healthHelp = true } label: { LabeledContent("Apple Health", value: health.link.rawValue) }.foregroundStyle(Color.primary)
                    }
                } footer: {
                    Text("Food photos and what you write in the food chat are sent to Anthropic for the estimate. A scanned barcode number is sent to Open Food Facts. Body photos, weight and measurements are sent only when you ask the trainer for a review. Your food, weight and training history is sent when you ask for a forecast and when you write to your coach, along with the coach's notes about you.")
                }
                Section {
                    Text("Fitter gives estimates, not medical advice. Stop training and see a doctor if you get chest pain, dizziness or unusual breathlessness.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .task { hasKey = FoodAI.hasKey; await health.refresh(context) }
            .alert("Apple Health: \(health.link.rawValue.lowercased())", isPresented: $healthHelp) {
                if health.link == .connected || health.link == .empty { Button("Open Health") { openURL(URL(string: "x-apple-health://")!) } }
                Button("OK", role: .cancel) {}
            } message: { Text(healthText) }
            .sheet(isPresented: $keySheet, onDismiss: { hasKey = FoodAI.hasKey }) { AIKeyView() }
        }
    }
}

private extension SettingsView {
    /// To the next multiple of 250.
    func step(_ way: Double) {
        let now = profile.weekDeficit / 250
        profile.weekDeficit = (way > 0 ? (now + 0.001).rounded(.down) + 1 : (now - 0.001).rounded(.up) - 1) * 250
    }

    var deficitText: String {
        if coach.holding { return "You're lean enough, so the plan now holds your weight. This target isn't used." }
        let food = "Your food target is \(coach.target.whole) kcal a day."
        if coach.deficitLimited { return "That's too much for you: it would mean eating under \(Engine.calorieFloor(profile.sex).whole) kcal a day. " + food + " The week's target is \(coach.weekDeficitTarget.whole) kcal." }
        return "Burn this much more than you eat. About \(profile.paceRaw.two) kg a week. " + food
    }

    var healthText: String {
        let change = "To change what Fitter can read, open Health, tap your picture, then Apps, then Fitter."
        switch health.link {
        case .connected:
            let got = [("steps", health.steps != nil), ("calories burned", health.active != nil), ("weight", health.hasWeight), ("resting heart rate", health.restingHR != nil), ("cardio fitness", health.vo2max != nil)]
            let none = got.filter { !$0.1 }.map(\.0)
            return "Receiving \(got.filter(\.1).map(\.0).formatted())." + (none.isEmpty ? "" : " Nothing yet for \(none.formatted()).") + "\n\n" + change
        case .empty: return "Nothing is coming in. Access may be off. " + change
        case .sample: return "This is the demo with made-up numbers."
        default: return "This device has no Apple Health."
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
