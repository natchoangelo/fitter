import SwiftData
import SwiftUI

struct TrainView: View {
    var coach: Coach
    @AppStorage("atHome") private var home = false
    @State private var strength: StrengthDay?
    @State private var walking = false
    @State private var detail: Exercise?
    /// Day of the week you tapped, 0 is Monday.
    @State private var chosen: Int?

    /// The day that took the other half of the last swap.
    @State private var traded: Int?

    private var index: Int { chosen ?? coach.weekDays.firstIndex(of: coach.today) ?? 0 }
    private var selected: String? { coach.weekPlan[index] }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    week
                    swap
                    session
                    WorkoutLogCard(coach: coach)
                    shopping
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Train")
            .toolbar {
                Picker("Place", selection: $home) { Text("Gym").tag(false); Text("Home").tag(true) }.pickerStyle(.segmented).frame(width: 150)
            }
            .sheet(item: $detail) { ExerciseSheet(exercise: $0, coach: coach) }
            .fullScreenCover(item: $strength) { StrengthSession(day: $0, home: home, coach: coach) }
            .fullScreenCover(isPresented: $walking) { WalkSession(coach: coach) }
        }
    }

    private var week: some View {
        HStack(spacing: 0) {
            ForEach(Array(coach.weekDays.enumerated()), id: \.offset) { i, d in
                let plan = coach.weekPlan[i], done = !coach.done(d).isEmpty, today = d == coach.today
                let picked = chosen.map { $0 == i } ?? today
                Button { withAnimation { chosen = i; traded = nil } } label: {
                    VStack(spacing: 8) {
                        Text(d.formatted(.dateTime.weekday(.narrow))).font(.caption).foregroundStyle(today ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)).bold(today)
                        ZStack {
                            Circle().fill(done ? AnyShapeStyle(Color.brand) : AnyShapeStyle(Color(.tertiarySystemFill)))
                            if picked { Circle().stroke(Color.brand, lineWidth: 2).padding(-3) }
                            if done { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(Color(.systemBackground)) }
                            else if plan == Plan.walkID { Image(systemName: "figure.walk").font(.footnote) }
                            else { Text(plan ?? "–").font(.footnote.bold()) }
                        }
                        .foregroundStyle(Color.primary).frame(width: 36, height: 36)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(d.formatted(.dateTime.weekday(.wide))), \(plan.map(Plan.name) ?? "Rest")\(done ? ", done" : "")")
                .accessibilityAddTraits(picked ? .isSelected : [])
            }
        }
        .card()
    }

    /// Gym, walk or rest. Only for days that aren't over.
    @ViewBuilder private var swap: some View {
        if coach.open(index) {
            VStack(spacing: 8) {
                Picker("Training type", selection: Binding(get: { DayKind(selected) }, set: change)) { ForEach(DayKind.allCases) { Text($0.name).tag($0) } }
                    .pickerStyle(.segmented)
                if let traded {
                    Text("\(coach.weekDays[traded].formatted(.dateTime.weekday(.wide))) is now \(coach.weekPlan[traded].map { $0 == Plan.walkID ? "your walk" : Plan.name($0) } ?? "your rest day").").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .contain).accessibilityIdentifier("swap")
        }
    }

    private func change(_ kind: DayKind) {
        let new = coach.swapped(index, to: kind)
        withAnimation {
            coach.profile.weekStart = coach.weekDays[0]
            coach.profile.weekPlan = new.plan.map { $0 ?? "" }
            traded = new.with
        }
    }

    @ViewBuilder private var session: some View {
        if selected == Plan.walkID { walkCard } else if let day = Plan.strength.first(where: { $0.id == selected }) { strengthCard(day) } else {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "bed.double.fill").font(.title).foregroundStyle(.tint)
                Text("Rest day").font(.title2.bold())
                Text("An easy stroll is fine. Want to train anyway? Switch it above.").foregroundStyle(.secondary)
            }
            .card()
        }
    }

    private func strengthCard(_ day: StrengthDay) -> some View {
        let exercises = Plan.exercises(day, home: home, focus: coach.focus)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(day.name).font(.title2.bold())
                Spacer()
                Text("≈ \(Plan.minutes(exercises)) min").foregroundStyle(.secondary)
            }
            .padding(.bottom, 8)
            ForEach(exercises) { e in
                Divider()
                Button { detail = e } label: {
                    HStack(spacing: 12) {
                        FigureView(exercise: e, animated: false).frame(width: 66, height: 66)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.name).font(.headline).foregroundStyle(Color.primary)
                            HStack(spacing: 6) {
                                Text("\(e.sets) × \(e.target)").foregroundStyle(.secondary)
                                if e.sets > Exercise.byID[e.id]?.sets ?? e.sets { Text("+1 focus").bold().foregroundStyle(Color.brand) }
                            }
                            .font(.footnote)
                        }
                        Spacer()
                        let t = coach.target(e)
                        if t.kg > 0 { Text("\(t.kg.short) kg").font(.system(.body, design: .rounded, weight: .semibold)).monospacedDigit().foregroundStyle(Color.primary) }
                        Image(systemName: t.symbol).font(.footnote.bold()).foregroundStyle(t.tint).accessibilityLabel(t.title(e))
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            Button { strength = day } label: { Text("Start").bold().frame(maxWidth: .infinity).padding(.vertical, 8) }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).padding(.top, 12)
        }
        .card()
    }

    private var walkCard: some View {
        let l = coach.walkLevel
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Incline walk").font(.title2.bold())
                Spacer()
                Text("Level \(Plan.level(walksDone: coach.walksDone) + 1)").foregroundStyle(.secondary)
            }
            WalkFigure(incline: l.incline).frame(height: 210).frame(maxWidth: .infinity)
            HStack {
                number(l.minutes.whole, "min"); Spacer(); number(l.incline.short, "% incline"); Spacer(); number(l.kmh.short, "km/h"); Spacer()
                number(Engine.walkKcal(kg: coach.kg, kmh: l.kmh, incline: l.incline, minutes: l.minutes).whole, "kcal")
            }
            .explains(walkInsight(l))
            Button { walking = true } label: { Text("Start").bold().frame(maxWidth: .infinity).padding(.vertical, 8) }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
        }
        .card()
    }

    private func number(_ v: String, _ unit: String) -> some View {
        VStack(spacing: 2) { Text(v).font(.system(.title3, design: .rounded, weight: .bold)).monospacedDigit(); Text(unit).font(.caption).foregroundStyle(.secondary) }
    }

    private func walkInsight(_ l: WalkLevel) -> Insight {
        let flat = Engine.walkKcal(kg: coach.kg, kmh: l.kmh, incline: 0, minutes: l.minutes), hill = Engine.walkKcal(kg: coach.kg, kmh: l.kmh, incline: l.incline, minutes: l.minutes)
        return Insight(title: "Why incline?", value: "× \((hill / flat).one) the burn",
                       summary: "Walking uphill lifts your whole body with every step, without the pounding of running.",
                       steps: [("Flat", "\(flat.whole) kcal"), ("At \(l.incline.short)%", "\(hill.whole) kcal"), ("1 kg of fat", "≈ \((7700 / hill).whole) of these walks")],
                       note: "Don't hold the handrails: it can cut the burn a lot. You should still be able to talk. Levels go up every 6 walks.")
    }

    private var shopping: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                ForEach([("Tape measure", "For your waist goal"), ("Exercise mat", "Floor work at home"), ("Long resistance bands, 2 strengths", "Replace the gym machines at home"), ("Door anchor", "Holds the band for rows and pulldowns")], id: \.0) { item in
                    HStack { VStack(alignment: .leading) { Text(item.0); Text(item.1).font(.footnote).foregroundStyle(.secondary) }; Spacer() }
                }
                Text("All of it fits in one drawer.").font(.footnote).foregroundStyle(.secondary)
            }
            .padding(.top, 12)
        } label: { Label("Small home kit", systemImage: "cart").font(.headline) }
            .tint(.primary).card()
    }
}

struct ExerciseSheet: View {
    var exercise: Exercise
    var coach: Coach
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                FigureView(exercise: exercise).frame(maxWidth: 300).frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 4) {
                    Text(exercise.name).font(.title.bold())
                    Label(exercise.works, systemImage: "circle.fill").font(.subheadline).foregroundStyle(.tint)
                }
                HStack(spacing: 10) {
                    StatBox(value: "\(exercise.sets)", unit: "sets")
                    StatBox(value: "\(exercise.reps.lowerBound)–\(exercise.reps.upperBound)", unit: exercise.hold ? "seconds" : exercise.eachSide ? "reps each side" : "reps")
                    if exercise.startKg != nil { StatBox(value: coach.target(exercise).kg.short, unit: "kg") }
                    StatBox(value: "75", unit: "sec rest")
                }
                TargetLine(target: coach.target(exercise), exercise: exercise, lead: "Next time")
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(exercise.cues.enumerated()), id: \.offset) { i, cue in
                        HStack(spacing: 12) { Text("\(i + 1)").font(.footnote.bold()).frame(width: 26, height: 26).background(Color(.tertiarySystemFill), in: .circle); Text(cue) }
                    }
                }
                VStack(alignment: .leading, spacing: 4) { Text("Too hard?").font(.headline); Text(exercise.easier).foregroundStyle(.secondary) }
                ExerciseHistory(exercise: exercise, coach: coach)
                Link(destination: exercise.videoURL) { Label("Real-life videos", systemImage: "play.rectangle").frame(maxWidth: .infinity).padding(.vertical, 8) }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule)
            }
            .padding(24)
        }
        .presentationDragIndicator(.visible)
    }
}
