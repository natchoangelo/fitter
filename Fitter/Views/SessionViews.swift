import SwiftData
import SwiftUI

struct StrengthSession: View {
    var day: StrengthDay
    var home: Bool
    var coach: Coach
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var sets: [SetLog] = []
    @State private var kg = 0.0
    @State private var reps = 0
    @State private var restUntil: Date?
    @State private var info: Exercise?
    @State private var finished = false
    @State private var quitting = false
    @State private var records: [String] = []
    @State private var started = Date.now
    /// Saved after every set, so nothing is lost if the app closes.
    @State private var log: WorkoutLog?
    /// What the coach said before this workout. Today's sets must not change it.
    @State private var targets: [String: Target] = [:]
    @State private var past: [String: [Session]] = [:]
    @State private var bests: [String: Double] = [:]
    /// Advice for the set that comes next.
    @State private var advice: Target?
    @State private var lastSet = false

    private var exercises: [Exercise] { Plan.exercises(day, home: home, focus: coach.focus) }
    private var exercise: Exercise { exercises[index] }
    private var done: Int { sets.filter { $0.exercise == exercise.id }.count }

    var body: some View {
        NavigationStack {
            Group { if finished { summary } else { active } }
                .toolbar {
                    if !finished {
                        ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { if sets.isEmpty { dismiss() } else { quitting = true } } }
                        ToolbarItem(placement: .principal) { Text("\(index + 1) of \(exercises.count)").font(.headline).monospacedDigit() }
                        ToolbarItem(placement: .primaryAction) { Button("How to", systemImage: "questionmark.circle") { info = exercise } }
                    }
                }
                .confirmationDialog("Stop here?", isPresented: $quitting, titleVisibility: .visible) {
                    Button("Save what I did") { finish() }
                    Button("Discard", role: .destructive) { discard() }
                }
        }
        .sheet(item: $info) { ExerciseSheet(exercise: $0, coach: coach) }
        .onAppear { if targets.isEmpty { remember(); prepare() }; UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var active: some View {
        VStack(spacing: 18) {
            FigureView(exercise: exercise).frame(maxHeight: 290).id(exercise.id)
            VStack(spacing: 4) {
                Text(exercise.name).font(.title.bold())
                Text("Set \(min(done + 1, exercise.sets)) of \(exercise.sets), \(exercise.target)").font(.subheadline.weight(.semibold)).foregroundStyle(.tint).monospacedDigit()
                Text(exercise.cues[min(done, exercise.cues.count - 1)]).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) { ForEach(0..<exercise.sets, id: \.self) { i in Capsule().fill(i < done ? Color.brand : Color(.tertiarySystemFill)).frame(width: 34, height: 8) } }
                .accessibilityElement().accessibilityLabel("\(done) of \(exercise.sets) sets done")
            Spacer(minLength: 0)
            if let restUntil { rest(restUntil) } else if lastSet { ending } else {
                if let advice { TargetLine(target: advice, exercise: exercise) }
                HStack(spacing: 14) {
                    if exercise.startKg != nil { dial("kg", $kg, exercise.step, 0...300) }
                    dial(exercise.hold ? "seconds" : exercise.eachSide ? "each side" : "reps", Binding(get: { Double(reps) }, set: { reps = Int($0) }), exercise.hold ? 5 : 1, 1...200)
                }
                Button { logSet() } label: { Text("Done").font(.title3.bold()).frame(maxWidth: .infinity).padding(.vertical, 12) }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
            }
        }
        .padding(20)
        .sensoryFeedback(.success, trigger: sets.count)
    }

    private func dial(_ unit: String, _ value: Binding<Double>, _ step: Double, _ range: ClosedRange<Double>) -> some View {
        VStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value.wrappedValue.short).font(.system(size: 38, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                Text(unit).font(.footnote).foregroundStyle(.secondary)
            }
            HStack {
                Button("Less", systemImage: "minus") { withAnimation { value.wrappedValue = max(range.lowerBound, value.wrappedValue - step) } }
                Button("More", systemImage: "plus") { withAnimation { value.wrappedValue = min(range.upperBound, value.wrappedValue + step) } }
            }
            .labelStyle(.iconOnly).buttonStyle(.bordered).buttonBorderShape(.capsule).buttonRepeatBehavior(.enabled).controlSize(.large)
        }
        .frame(maxWidth: .infinity).padding(14).background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 22))
    }

    private func rest(_ until: Date) -> some View {
        VStack(spacing: 14) {
            question
            TimelineView(.periodic(from: .now, by: 0.5)) { t in
                let left = max(0, until.timeIntervalSince(t.date))
                VStack(spacing: 10) {
                    Text(Duration.seconds(left.rounded(.up)), format: .time(pattern: .minuteSecond)).font(.system(size: 54, weight: .bold, design: .rounded)).monospacedDigit()
                        .accessibilityLabel("Rest, \(Int(left.rounded(.up))) seconds")
                    Button { advance() } label: { Text(left > 0 ? "Skip rest" : "Next").bold().frame(maxWidth: .infinity).padding(.vertical, 12) }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule)
                }
                .onChange(of: left == 0) { _, over in if over { advance() } }
                .sensoryFeedback(.impact, trigger: left == 0)
            }
        }
    }

    private var ending: some View {
        VStack(spacing: 18) {
            question
            Button { finish() } label: { Text("Finish").font(.title3.bold()).frame(maxWidth: .infinity).padding(.vertical, 12) }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
        }
    }

    /// One tap after each set. It decides what comes next.
    private var question: some View {
        VStack(spacing: 10) {
            Text(exercise.hold ? "How much longer could you hold?" : "How many more could you do?").font(.headline)
            HStack(spacing: 8) {
                ForEach([0, 1, 3], id: \.self) { n in
                    let on = sets.last?.left == n
                    Button { withAnimation { rate(n) } } label: {
                        Text(exercise.hold ? ["0 s", "5–10 s", "", "15 s+"][n] : ["0", "1–2", "", "3+"][n]).bold().frame(maxWidth: .infinity).padding(.vertical, 12)
                            .foregroundStyle(on ? Color.white : Color.primary).background(on ? Color.brand : Color(.tertiarySystemFill), in: .capsule)
                    }
                    .buttonStyle(PressStyle()).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            if let advice, sets.last?.left != nil { TargetLine(target: advice, exercise: exercise, lead: done < exercise.sets ? "Next set" : "Next time") }
        }
    }

    private func remember() {
        for e in exercises {
            past[e.id] = coach.sessions(e.id)
            targets[e.id] = coach.target(e)
            bests[e.id] = coach.best(e.id)
        }
    }

    private func prepare() {
        advice = targets[exercise.id]
        kg = advice?.kg ?? 0
        reps = advice?.reps ?? exercise.reps.lowerBound
    }

    private func logSet() {
        sets.append(SetLog(exercise: exercise.id, kg: exercise.startKg == nil ? 0 : kg, reps: reps))
        save()
        advice = nil
        if done >= exercise.sets && index == exercises.count - 1 { lastSet = true } else { restUntil = .now.addingTimeInterval(75) }
    }

    private func rate(_ left: Int) {
        guard let i = sets.indices.last else { return }
        sets[i].left = left
        save()
        if done < exercise.sets {
            let next = Progress.nextSet(exercise, after: sets[i], firstTime: targets[exercise.id]?.call == .start)
            kg = next.kg; reps = next.reps; advice = next
        } else { advice = nextTime(exercise) }
    }

    private func nextTime(_ e: Exercise) -> Target {
        Progress.target(e, past: [Session(date: started, sets: sets.filter { $0.exercise == e.id })] + (past[e.id] ?? []))
    }

    private func save() {
        let l = log ?? {
            let new = WorkoutLog(date: started, planID: day.id, seconds: 0)
            context.insert(new)
            log = new
            return new
        }()
        l.sets = sets
        l.seconds = Date.now.timeIntervalSince(started)
        try? context.save()
    }

    private func discard() {
        if let log { context.delete(log); try? context.save() }
        dismiss()
    }

    private func advance() {
        guard restUntil != nil else { return }
        restUntil = nil
        if done >= exercise.sets { index += 1; prepare() }
    }

    private func finish() {
        for id in Set(sets.map(\.exercise)) {
            let now = sets.filter { $0.exercise == id && $0.kg > 0 }.map { Engine.oneRepMax(kg: $0.kg, reps: $0.reps) }.max() ?? 0
            if let old = bests[id], now > old + 0.01, let e = Exercise.byID[id] { records.append(e.name) }
        }
        save()
        restUntil = nil
        withAnimation { finished = true }
    }

    private var summary: some View {
        VStack(spacing: 16) {
            ScrollView {
                VStack(spacing: 16) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 76)).foregroundStyle(.tint).symbolEffect(.bounce, value: finished).padding(.top, 20)
                    Text("Done").font(.largeTitle.bold())
                    Text("\(sets.count) sets").foregroundStyle(.secondary)
                    Text("Saved in your workout log").font(.footnote).foregroundStyle(.secondary)
                    if !records.isEmpty { Label("New best: \(records.joined(separator: ", "))", systemImage: "trophy.fill").foregroundStyle(Color.food).multilineTextAlignment(.center) }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Next time").font(.headline)
                        ForEach(exercises.filter { e in sets.contains { $0.exercise == e.id } }) { e in
                            let t = nextTime(e)
                            Divider()
                            HStack {
                                Text(e.name)
                                Spacer()
                                Text(t.text(e)).bold().monospacedDigit()
                                Image(systemName: t.symbol).foregroundStyle(t.tint).accessibilityLabel(t.title(e))
                            }
                        }
                    }
                    .padding(18).background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 24))
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            Button { dismiss() } label: { Text("Close").bold().frame(maxWidth: .infinity).padding(.vertical, 12) }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
        }
        .padding(20)
    }
}

struct WalkSession: View {
    var coach: Coach
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var kmh: Double
    @State private var incline: Double
    /// Time and calories before the last change of speed, incline or pause.
    @State private var seconds = 0.0
    @State private var kcal = 0.0
    @State private var since: Date? = .now
    @State private var quitting = false
    private let goal: Double
    @State private var saved: WorkoutLog?
    @State private var started = Date.now

    init(coach: Coach) {
        self.coach = coach
        let l = coach.walkLevel
        _kmh = State(initialValue: l.kmh)
        _incline = State(initialValue: l.incline)
        goal = l.minutes * 60
    }

    private func live(_ now: Date) -> Double { since.map { max(0, now.timeIntervalSince($0)) } ?? 0 }
    private func burned(_ now: Date) -> Double { kcal + Engine.walkKcal(kg: coach.kg, kmh: kmh, incline: incline, minutes: live(now) / 60) }
    private func bank() {
        let now = Date.now
        kcal = burned(now)
        seconds += live(now)
        if since != nil { since = now }
    }

    var body: some View {
        if let saved { summary(saved) } else { walking }
    }

    private func summary(_ w: WorkoutLog) -> some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "checkmark.circle.fill").font(.system(size: 76)).foregroundStyle(.tint)
            Text("Done").font(.largeTitle.bold())
            Text("\(w.minutes) min, \(w.kcal.whole) kcal").foregroundStyle(.secondary).monospacedDigit()
            Text("Saved in your workout log").font(.footnote).foregroundStyle(.secondary)
            Spacer()
            Button { dismiss() } label: { Text("Close").bold().frame(maxWidth: .infinity).padding(.vertical, 12) }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
        }
        .padding(20)
    }

    private var walking: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 1)) { t in
                let time = seconds + live(t.date)
                VStack(spacing: 18) {
                    WalkFigure(incline: incline, moving: since != nil).frame(maxHeight: 280)
                    Text(Duration.seconds(time), format: .time(pattern: .minuteSecond)).font(.system(size: 70, weight: .bold, design: .rounded)).monospacedDigit()
                    Bar(fraction: time / goal, tint: .brand)
                    HStack { Text("\(burned(t.date).whole) kcal"); Spacer(); Text(time >= goal ? "Goal reached" : "Goal \((goal / 60).whole) min") }.foregroundStyle(.secondary).monospacedDigit()
                    Spacer(minLength: 0)
                    HStack(spacing: 14) {
                        dial("km/h", kmh, 0.1, 3...6.5) { kmh = $0 }
                        dial("% incline", incline, 1, 0...15) { incline = $0 }
                    }
                    HStack(spacing: 14) {
                        Button { if since == nil { since = .now } else { bank(); since = nil } } label: { Text(since == nil ? "Resume" : "Pause").bold().frame(maxWidth: .infinity).padding(.vertical, 12) }.buttonStyle(.bordered)
                        Button { finish() } label: { Text("Finish").bold().frame(maxWidth: .infinity).padding(.vertical, 12) }.buttonStyle(.borderedProminent).disabled(time < 60)
                    }
                    .buttonBorderShape(.capsule)
                }
                .padding(20)
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { quitting = true } } }
            .confirmationDialog("Discard this walk?", isPresented: $quitting, titleVisibility: .visible) { Button("Discard", role: .destructive) { dismiss() } }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private func dial(_ unit: String, _ value: Double, _ step: Double, _ range: ClosedRange<Double>, set: @escaping (Double) -> Void) -> some View {
        func change(_ by: Double) { bank(); set(min(max(((value + by) * 10).rounded() / 10, range.lowerBound), range.upperBound)) }
        return VStack(spacing: 8) {
            Text(value.short).font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
            Text(unit).font(.caption).foregroundStyle(.secondary)
            HStack { Button("Less", systemImage: "minus") { change(-step) }; Button("More", systemImage: "plus") { change(step) } }
                .labelStyle(.iconOnly).buttonStyle(.bordered).buttonBorderShape(.capsule)
        }
        .frame(maxWidth: .infinity).padding(12).background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 22))
    }

    private func finish() {
        bank()
        since = nil
        let log = WorkoutLog(date: started, planID: Plan.walkID, seconds: seconds, kcal: kcal)
        context.insert(log)
        try? context.save()
        withAnimation { saved = log }
    }
}
