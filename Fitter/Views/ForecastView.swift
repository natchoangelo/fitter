import Charts
import SwiftData
import SwiftUI

extension ForecastLog {
    var end: Date { day(Forecaster.weeks.last!) }
    func day(_ weeks: Int) -> Date { Calendar.current.date(byAdding: .day, value: weeks * 7, to: Calendar.current.startOfDay(for: date))! }
}

/// The card on Today. Plain maths until you ask Claude.
struct ForecastCard: View {
    var coach: Coach
    @Query(sort: \ForecastLog.date, order: .reverse) private var logs: [ForecastLog]
    @State private var open = false

    var body: some View {
        let log = logs.first, f = log?.forecast
        Button { open = true } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(f == nil ? "Forecast" : "AI forecast", systemImage: "sparkles").font(.footnote).foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                }
                if let log, let f, let last = f.points.last {
                    number(last.kg, log.end)
                    ForecastChart(coach: coach, log: log).frame(height: 110)
                    Text(f.headline).font(.subheadline).foregroundStyle(Color.primary).multilineTextAlignment(.leading)
                } else if let needs = coach.forecastNeeds {
                    Text(needs).font(.subheadline).foregroundStyle(Color.primary)
                } else if let h = coach.habit, let kg = coach.projected(intake: h, days: 84) {
                    number(kg, Calendar.current.date(byAdding: .day, value: 84, to: coach.today)!)
                    Text("Simple maths so far. Tap for an AI forecast.").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .card()
        }
        .buttonStyle(PressStyle()).accessibilityIdentifier("forecast")
        .sheet(isPresented: $open) { ForecastView(coach: coach) }
    }

    private func number(_ kg: Double, _ day: Date) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("≈ \(kg.one)").font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit().foregroundStyle(Color.primary)
            Text("kg by \(day.formatted(.dateTime.day().month(.abbreviated)))").font(.footnote).foregroundStyle(.secondary)
        }
    }
}

/// Your trend so far, then the forecast with its range.
struct ForecastChart: View {
    var coach: Coach
    var log: ForecastLog

    var body: some View {
        let from = Calendar.current.date(byAdding: .day, value: -28, to: log.date)!
        let past = coach.trend.filter { $0.day >= from }
        let points = [Forecast.Point(weeks: 0, kg: log.kg, low: log.kg, high: log.kg)] + (log.forecast?.points ?? [])
        let all = past.map(\.value) + points.flatMap { [$0.low, $0.high] }
        Chart {
            ForEach(points) { p in
                AreaMark(x: .value("Day", log.day(p.weeks)), yStart: .value("Low", p.low), yEnd: .value("High", p.high)).foregroundStyle(Color.brand.opacity(0.15))
            }
            ForEach(points) { p in
                LineMark(x: .value("Day", log.day(p.weeks)), y: .value("kg", p.kg), series: .value("Line", "Forecast"))
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, dash: [2, 7])).foregroundStyle(Color.brand)
            }
            ForEach(past, id: \.day) { p in
                LineMark(x: .value("Day", p.day), y: .value("kg", p.value), series: .value("Line", "Trend"))
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round)).foregroundStyle(Color.brand)
            }
        }
        .chartYScale(domain: (all.min()! - 0.5)...(all.max()! + 0.5))
        .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)) } }
        .accessibilityLabel("Weight so far and forecast")
    }
}

struct ForecastView: View {
    var coach: Coach
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \ForecastLog.date, order: .reverse) private var logs: [ForecastLog]
    @Query private var foods: [FoodEntry]
    @State private var busy = false
    @State private var error: String?
    @State private var hasKey = FoodAI.hasKey
    @State private var keySheet = false
    @State private var work: Task<Void, Never>?

    private var adult: Bool { Engine.age(born: coach.profile.born, on: coach.now) >= Trainer.minAge }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let log = logs.first, let f = log.forecast { result(log, f) } else {
                        Text("If you keep this up").font(.title.bold())
                        Text("Claude reads your last 4 weeks of food, weight and training, and says where they lead.").foregroundStyle(.secondary)
                    }
                    maths
                    ask
                    if let error { Text(error).card() }
                    Label {
                        Text("This sends your age, sex, height, waist, and 4 weeks of weigh-ins, calories, meal names and workouts to Anthropic, which can keep them for 30 days. Nothing is sent until you tap the button.")
                    } icon: { Image(systemName: "lock.fill") }
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Forecast").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .sheet(isPresented: $keySheet, onDismiss: { hasKey = FoodAI.hasKey }) { AIKeyView() }
        .onDisappear { work?.cancel() }
    }

    @ViewBuilder private func result(_ log: ForecastLog, _ f: Forecast) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("AI forecast from \(log.date.formatted(.dateTime.day().month(.wide)))").font(.footnote).foregroundStyle(.secondary)
            Text(f.headline).font(.title3.bold())
            ForecastChart(coach: coach, log: log).frame(height: 190)
            ForEach(f.points) { p in
                Divider()
                HStack(alignment: .firstTextBaseline) {
                    Text("\(p.weeks) weeks")
                    Spacer()
                    Text("\(p.low.one)–\(p.high.one)").font(.footnote).foregroundStyle(.secondary)
                    Text("\(p.kg.one) kg").bold()
                }
                .monospacedDigit().accessibilityElement(children: .combine)
            }
        }
        .card()
        if !f.reasons.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Why").font(.headline)
                ForEach(f.reasons, id: \.self) { r in Label { Text(r) } icon: { Image(systemName: "circle.fill").font(.system(size: 6)).foregroundStyle(Color.brand) } }
            }
            .card()
        }
        if !f.change.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack { Text("What would help most").font(.headline); Spacer(); Text("\(f.change_kg.one) kg").bold().monospacedDigit().foregroundStyle(Color.brand) }
                Text(f.change)
                Text("In 12 weeks with this change.").font(.footnote).foregroundStyle(.secondary)
            }
            .card()
        }
        if let old = logs.first(where: { coach.now.timeIntervalSince($0.date) >= 14 * 86400 }), let said = old.forecast?.kg(after: coach.now.timeIntervalSince(old.date) / 86400, from: old.kg) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Was it right?").font(.headline)
                row("On \(old.date.formatted(.dateTime.day().month(.abbreviated))) it said, for today", said)
                row("You are at", coach.kg)
            }
            .card()
        }
    }

    @ViewBuilder private var maths: some View {
        if let h = coach.habit, let now = coach.projected(intake: h, days: 84), let plan = coach.projected(intake: coach.target, days: 84) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Simple maths, 12 weeks").font(.headline)
                row("Eating like now, \(h.whole) kcal", now)
                Divider()
                row("On your target, \(coach.target.whole) kcal", plan)
            }
            .card()
        }
    }

    private func row(_ name: String, _ kg: Double) -> some View {
        HStack { Text(name).foregroundStyle(.secondary); Spacer(); Text("\(kg.one) kg").bold().monospacedDigit() }.font(.subheadline).accessibilityElement(children: .combine)
    }

    @ViewBuilder private var ask: some View {
        if !adult {
            Text("AI forecasts are for adults only.").card()
        } else if let needs = coach.forecastNeeds {
            Text(needs).card()
        } else if !hasKey {
            Button { keySheet = true } label: { Text("Add AI key").bold().frame(maxWidth: .infinity).padding(.vertical, 8) }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
        } else {
            Button { work = Task { await run() } } label: {
                Group { if busy { HStack(spacing: 10) { ProgressView(); Text("Reading your last 4 weeks…") } } else { Text(logs.isEmpty ? "Get AI forecast" : "Update forecast") } }
                    .bold().frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).disabled(busy)
        }
    }

    private func run() async {
        busy = true; error = nil
        defer { busy = false }
        do {
            let f = try await Forecaster.ask(coach, foods: foods)
            guard !Task.isCancelled else { return }
            withAnimation { context.insert(ForecastLog(date: coach.now, kg: coach.kg, forecast: f)) }
            try? context.save()
        } catch is CancellationError {} catch {
            guard !Task.isCancelled else { return }
            if case FoodAIError.refused = error { self.error = "The AI couldn't make this forecast. Try again later." } else { self.error = error.localizedDescription }
        }
    }
}
