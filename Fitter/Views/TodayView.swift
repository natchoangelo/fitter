import Charts
import SwiftData
import SwiftUI

struct TodayView: View {
    var coach: Coach
    @Binding var tab: Int
    @Environment(Health.self) private var health
    @Environment(\.modelContext) private var context
    @State private var weighing = false
    @State private var settings = false
    @State private var badge: Coach.Badge?
    @AppStorage("tone") private var tone = Tone.brutal
    @State private var skip = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if let line = Motivation.line(coach, tone: tone, skip: skip) { shout(line) }
                    HungerAsk(now: coach.now)
                    if coach.riskyToday { WeakSpotCard(coach: coach) }
                    fuel
                    WeekDeficitCard(coach: coach)
                    EnergyCard(coach: coach)
                    weight
                    ForecastCard(coach: coach)
                    training
                    if !coach.riskyToday { WeakSpotCard(coach: coach) }
                    HStack(spacing: 14) {
                        Tile(label: "Fat lost on paper", value: (coach.banked / Engine.kcalPerKg).two, unit: "kg", symbol: "equal.circle.fill").explains(coach.bankedInsight)
                        Tile(label: "1 kg of fat", value: "7,700", unit: "kcal", symbol: "flame.fill", tint: .food).explains(coach.kiloInsight)
                    }
                    header("This week")
                    challenges
                    header("Live longer")
                    longevity
                    header("Badges")
                    badges
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground))
            .refreshable { await health.refresh(context) }
            .onChange(of: coach.today) { Task { await health.refresh(context) } }
            .navigationTitle("Today")
            .toolbar { Button("Settings", systemImage: "gearshape") { settings = true } }
            .sheet(isPresented: $weighing) { WeighInSheet(start: coach.weights.last?.value ?? coach.kg) }
            .sheet(isPresented: $settings) { SettingsView(profile: coach.profile, coach: coach) }
            .sheet(item: $badge) { b in
                InsightSheet(insight: Insight(title: b.earned ? "Badge earned" : "Badge to earn", value: b.name, summary: b.how))
            }
        }
    }

    private func shout(_ line: String) -> some View {
        Button { withAnimation { skip += 1 } } label: {
            Text(line).font(.system(.title3, design: .rounded, weight: .heavy)).foregroundStyle(Color.primary)
                .multilineTextAlignment(.leading).contentTransition(.opacity).card()
        }
        .buttonStyle(PressStyle()).accessibilityIdentifier("motivation").accessibilityHint("Shows another one")
    }

    private func header(_ text: String) -> some View {
        Text(text).font(.title3.bold()).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 14).accessibilityAddTraits(.isHeader)
    }

    private var fuel: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle().stroke(Color.food.opacity(0.18), lineWidth: 18)
                Circle().trim(from: 0, to: min(coach.eaten / coach.target, 1))
                    .stroke(Color.food, style: StrokeStyle(lineWidth: 18, lineCap: .round)).rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text(abs(coach.left).whole).font(.system(size: 50, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                    Text(coach.left >= 0 ? "kcal left to eat today" : "kcal over today").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .frame(width: 200, height: 200).padding(.top, 10)
            .animation(.spring, value: coach.eaten)
            HStack(spacing: 20) {
                meter("Protein eaten today", coach.proteinEaten, coach.protein, "g", .protein)
                meter("Eaten this week", coach.weekEaten, coach.weekBudget, "kcal", .food)
            }
        }
        .card()
        .accessibilityElement(children: .combine)
        .explains(coach.caloriesInsight)
    }

    private func meter(_ name: String, _ value: Double, _ goal: Double, _ unit: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(name).font(.footnote).foregroundStyle(.secondary)
            Bar(fraction: value / max(goal, 1), tint: tint)
            Text("\(value.whole) of \(goal.whole) \(unit)").font(.footnote.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
    }

    private var weight: some View {
        HStack(spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Trend weight").font(.footnote).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(coach.kg.one).font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit()
                        Text("kg").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if coach.trend.count > 1 { spark }
            }
            .explains(coach.weightInsight)
            Button { weighing = true } label: {
                Image(systemName: coach.todayKg == nil ? "plus" : "checkmark").font(.title3.bold()).frame(width: 30, height: 30)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.circle)
            .accessibilityLabel(coach.todayKg == nil ? "Weigh in" : "Change today's weight")
        }
        .card()
    }

    private var spark: some View {
        let points = Array(coach.trend.suffix(30))
        let values = points.map(\.value)
        return Chart(points, id: \.day) { LineMark(x: .value("Day", $0.day), y: .value("kg", $0.value)).lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round)).interpolationMethod(.monotone) }
            .chartXAxis(.hidden).chartYAxis(.hidden)
            .chartYScale(domain: (values.min()! - 0.2)...(values.max()! + 0.2))
            .frame(width: 90, height: 40).accessibilityHidden(true)
    }

    @ViewBuilder private var training: some View {
        let done = coach.done(coach.now)
        Button { tab = 3 } label: {
            HStack(spacing: 14) {
                Image(systemName: done.isEmpty || coach.halfway(coach.today) ? (coach.plannedToday.map(Plan.symbol) ?? "bed.double.fill") : "checkmark.circle.fill")
                    .font(.title2).foregroundStyle(.tint).frame(width: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(done.first.map { Plan.name($0.planID) } ?? coach.plannedToday.map(Plan.name) ?? "Rest day").font(.headline).foregroundStyle(Color.primary)
                    Text(subtitle(done)).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }
            .card()
        }
        .buttonStyle(PressStyle())
    }

    private func subtitle(_ done: [WorkoutLog]) -> String {
        if coach.halfway(coach.today) { return "\(done.count) of \(Plan.walksADay) walks done" }
        if let d = done.first { return "Done, \(Int((d.seconds / 60).rounded())) min" }
        guard let id = coach.plannedToday else { return "Muscle grows while you rest" }
        if id == Plan.walkID { return "\(Plan.walksADay) × \(coach.walkLevel.minutes.whole) min at \(coach.walkLevel.incline.short)%" }
        if id == Plan.f45ID { return "\(Plan.f45Minutes.whole) min, about \(Engine.f45Kcal(kg: coach.kg, minutes: Plan.f45Minutes).whole) kcal" }
        return "About \(Plan.minutes(Plan.strength.first { $0.id == id }.map { Plan.exercises($0, home: false, focus: coach.focus) } ?? [])) min"
    }

    private var challenges: some View {
        LazyVGrid(columns: [GridItem(spacing: 14), GridItem()], spacing: 14) {
            ForEach(coach.challenges) { c in
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: c.complete ? "checkmark.seal.fill" : c.symbol).foregroundStyle(.tint).font(.body.weight(.semibold))
                        Spacer()
                        Text("\(c.done)/\(c.goal)").font(.system(.headline, design: .rounded)).monospacedDigit()
                    }
                    Bar(fraction: Double(c.done) / Double(c.goal), tint: .brand)
                    Text(c.name).font(.footnote).foregroundStyle(.secondary)
                }
                .card().accessibilityElement(children: .combine)
                .explains(Insight(title: c.name, value: "\(c.done) of \(c.goal)", summary: c.why, steps: [("Weigh-in streak", "\(coach.weighStreak) days"), ("Food log streak", "\(coach.foodStreak) days")],
                                 note: coach.firstWeek ? "You started on \(coach.startDay.formatted(.dateTime.weekday(.wide))), so this week's goal fits the days you have. From Monday it's \(c.full)." : nil))
            }
        }
    }

    private var longevity: some View {
        VStack(spacing: 14) {
            LazyVGrid(columns: [GridItem(spacing: 14), GridItem()], spacing: 14) {
                Tile(label: "Waist ÷ height", value: coach.waist.map { ($0 / coach.profile.heightCm).two } ?? "–", symbol: "ruler.fill").explains(coach.waistInsight)
                Tile(label: "Steps", value: health.steps?.whole ?? "–", symbol: "shoeprints.fill").explains(Insight(
                    title: "Steps today", value: health.steps?.whole ?? "–",
                    summary: "More steps are linked to a longer life. Most of the gain arrives by about 8,000 a day, so there is no magic in 10,000.",
                    note: "Start from your usual number and add 1,000."))
                Tile(label: "Resting heart rate", value: health.restingHR?.whole ?? "–", unit: "bpm", symbol: "heart.fill", tint: .red).explains(Insight(
                    title: "Resting heart rate", value: health.restingHR.map { "\($0.whole) bpm" } ?? "–",
                    summary: "A fitter heart pumps more per beat, so it beats less often. Expect it to drift down over months.",
                    steps: [("Normal for adults", "60–100 bpm"), ("Common in fit people", "under 60 bpm")],
                    note: "Poor sleep, alcohol and illness push it up for a few days."))
                Tile(label: "Cardio fitness", value: health.vo2max?.one ?? "–", unit: "VO₂", symbol: "lungs.fill", tint: .cyan).explains(Insight(
                    title: "Cardio fitness", value: health.vo2max.map { "\($0.one) VO₂ max" } ?? "–",
                    summary: "How much oxygen your body can use, in ml per kg per minute. It is one of the strongest predictors of a long life.",
                    steps: [("Losing weight", "raises it"), ("Incline walking", "raises it")],
                    note: "Your Watch estimates this during brisk outdoor walks and runs. Treadmill sessions don't update it. Compare yourself with your own past: the trend matters more than one reading."))
            }
        }
    }

    private var badges: some View {
        LazyVGrid(columns: Array(repeating: GridItem(), count: 3), spacing: 18) {
            ForEach(coach.badges) { b in
                Button { badge = b } label: {
                    VStack(spacing: 8) {
                        Image(systemName: b.symbol).font(.title2).frame(width: 60, height: 60)
                            .foregroundStyle(b.earned ? AnyShapeStyle(.white) : AnyShapeStyle(.tertiary))
                            .background(b.earned ? AnyShapeStyle(Color.brand.gradient) : AnyShapeStyle(Color(.tertiarySystemFill)), in: .circle)
                        Text(b.name).font(.caption).foregroundStyle(b.earned ? .primary : .secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("\(b.name), \(b.earned ? "earned" : "not earned yet")")
            }
        }
        .card()
    }
}

struct WeighInSheet: View {
    var date: Date = .now
    @State private var kg: Double
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var all: [WeighIn]
    @FocusState private var typing: Bool

    init(start: Double, date: Date = .now) {
        _kg = State(initialValue: (start * 10).rounded() / 10)
        self.date = date
    }

    private var valid: Bool { (30...300).contains(kg) }

    var body: some View {
        VStack(spacing: 24) {
            Text(Calendar.current.isDateInToday(date) ? "Weigh in" : date.formatted(.dateTime.day().month().year())).font(.headline)
            HStack(spacing: 20) {
                step(-0.1, "minus")
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    TextField("kg", value: $kg, format: .number.precision(.fractionLength(0...1)))
                        .keyboardType(.decimalPad).multilineTextAlignment(.center).focused($typing)
                        .font(.system(size: 54, weight: .bold, design: .rounded)).monospacedDigit().minimumScaleFactor(0.6)
                    Text("kg").foregroundStyle(.secondary)
                }
                step(0.1, "plus")
            }
            Button { save() } label: { Text("Save").bold().frame(maxWidth: .infinity).padding(.vertical, 8) }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).disabled(!valid)
            Text("Best after the toilet, before breakfast.").font(.footnote).foregroundStyle(.secondary)
        }
        .padding(24)
        .presentationDetents([.height(330)])
        .presentationDragIndicator(.visible)
    }

    private func step(_ by: Double, _ symbol: String) -> some View {
        Button { kg = ((kg + by) * 10).rounded() / 10 } label: { Image(systemName: symbol).font(.title3.bold()).frame(width: 30, height: 30) }
            .buttonStyle(.bordered).buttonBorderShape(.circle).buttonRepeatBehavior(.enabled)
            .accessibilityLabel(by > 0 ? "Add 0.1 kg" : "Take away 0.1 kg")
    }

    private func save() {
        typing = false
        // Let the text field hand over its last value first.
        DispatchQueue.main.async {
            guard valid else { return }
            if let existing = all.first(where: { Calendar.current.isDate($0.date, inSameDayAs: date) }) { existing.kg = kg } else { context.insert(WeighIn(date: date, kg: kg)) }
            dismiss()
        }
    }
}
