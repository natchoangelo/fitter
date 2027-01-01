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
    private let started = Date.now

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
                    Button("Discard", role: .destructive) { dismiss() }
                }
        }
        .sheet(item: $info) { ExerciseSheet(exercise: $0, coach: coach) }
        .onAppear { prepare(); UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var active: some View {
        VStack(spacing: 18) {
            FigureView(exercise: exercise).frame(maxHeight: 290).id(exercise.id)
            VStack(spacing: 4) {
                Text(exercise.name).font(.title.bold())
                Text(exercise.cues[min(done, exercise.cues.count - 1)]).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) { ForEach(0..<exercise.sets, id: \.self) { i in Capsule().fill(i < done ? Color.brand : Color(.tertiarySystemFill)).frame(width: 34, height: 8) } }
                .accessibilityElement().accessibilityLabel("\(done) of \(exercise.sets) sets done")
            Spacer(minLength: 0)
            if let restUntil { rest(restUntil) } else {
                HStack(spacing: 14) {
                    if exercise.startKg != nil { dial("kg", $kg, exercise.step, 0...300) }
                    dial(exercise.hold ? "seconds" : exercise.eachSide ? "each side" : "reps", Binding(get: { Double(reps) }, set: { reps = Int($0) }), exercise.hold ? 5 : 1, 1...200)
                }
                Button { log() } label: { Text("Done").font(.title3.bold()).frame(maxWidth: .infinity).padding(.vertical, 12) }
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
        TimelineView(.periodic(from: .now, by: 0.5)) { t in
            let left = max(0, until.timeIntervalSince(t.date))
            VStack(spacing: 14) {
                Text("Rest").foregroundStyle(.secondary)
                Text(Duration.seconds(left.rounded(.up)), format: .time(pattern: .minuteSecond)).font(.system(size: 62, weight: .bold, design: .rounded)).monospacedDigit()
                Button { advance() } label: { Text(left > 0 ? "Skip rest" : "Next").bold().frame(maxWidth: .infinity).padding(.vertical, 12) }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule)
            }
            .onChange(of: left == 0) { _, over in if over { advance() } }
            .sensoryFeedback(.impact, trigger: left == 0)
        }
    }

    private func prepare() {
        let last = coach.lastSets(exercise.id)
        kg = exercise.startKg.map { start in Engine.nextWeight(last: last, topReps: exercise.reps.upperBound, sets: Exercise.byID[exercise.id]?.sets ?? exercise.sets, step: exercise.step) ?? start } ?? 0
        reps = exercise.reps.lowerBound
    }

    private func log() {
        sets.append(SetLog(exercise: exercise.id, kg: kg, reps: reps))
        if done >= exercise.sets && index == exercises.count - 1 { finish() } else { restUntil = .now.addingTimeInterval(75) }
    }

    private func advance() {
        guard restUntil != nil else { return }
        restUntil = nil
        if done >= exercise.sets { index += 1; prepare() }
    }

    private func finish() {
        for id in Set(sets.map(\.exercise)) {
            let now = sets.filter { $0.exercise == id && $0.kg > 0 }.map { Engine.oneRepMax(kg: $0.kg, reps: $0.reps) }.max() ?? 0
            if let old = coach.best(id), now > old + 0.01, let e = Exercise.byID[id] { records.append(e.name) }
        }
        context.insert(WorkoutLog(date: started, planID: day.id, seconds: Date.now.timeIntervalSince(started), sets: sets))
        try? context.save()
        restUntil = nil
        withAnimation { finished = true }
    }

    private var summary: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "checkmark.circle.fill").font(.system(size: 84)).foregroundStyle(.tint).symbolEffect(.bounce, value: finished)
            Text("Done").font(.largeTitle.bold())
            Text("\(sets.count) sets").foregroundStyle(.secondary)
            if !records.isEmpty { Label("New best: \(records.joined(separator: ", "))", systemImage: "trophy.fill").foregroundStyle(Color.food).multilineTextAlignment(.center) }
            Spacer()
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
    private let started = Date.now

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
        context.insert(WorkoutLog(date: started, planID: Plan.walkID, seconds: seconds, kcal: kcal))
        try? context.save()
        dismiss()
    }
}
