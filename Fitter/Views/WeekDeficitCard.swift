import Charts
import SwiftUI

/// The week's burned minus eaten, day by day.
struct WeekDeficitCard: View {
    var coach: Coach
    @Environment(Health.self) private var health

    var body: some View {
        let w = coach.energyWeek(steps: health.steps, active: health.active, moved: health.activeByDay)
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text(w.deficit < 0 ? "Ahead on food this week" : "Deficit this week").font(.headline)
                Spacer()
                if w.fatKg >= 0.01 { Text("≈ \(w.fatKg.two) kg of fat").font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary) }
            }
            if w.days.isEmpty {
                Text("Log your food and the week starts adding up here.").font(.subheadline).foregroundStyle(.secondary)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(abs(w.deficit).whole).font(.system(.largeTitle, design: .rounded, weight: .bold)).monospacedDigit()
                        .foregroundStyle(w.deficit < 0 ? Color.food : Color.brand).contentTransition(.numericText())
                    Text(w.goal > 0 && w.deficit >= 0 ? "of \(w.goal.whole) kcal target" : "kcal").font(.subheadline).foregroundStyle(.secondary)
                }
                if w.goal > 0 { Bar(fraction: w.deficit / w.goal, tint: .brand) }
                chart(w)
            }
        }
        .card()
        .accessibilityElement(children: .combine)
        .explains(coach.weekDeficitInsight(w))
    }

    private func chart(_ w: EnergyWeek) -> some View {
        let days = coach.weekDays
        return Chart {
            ForEach(w.days, id: \.date) { d in
                BarMark(x: .value("Day", key(d.date)), y: .value("kcal", d.deficit), width: 20)
                    .foregroundStyle((d.deficit < 0 ? Color.food : Color.brand).opacity(d.date == coach.today ? 0.5 : 1)).cornerRadius(5)
            }
            RuleMark(y: .value("Zero", 0)).lineStyle(StrokeStyle(lineWidth: 1)).foregroundStyle(Color(.separator))
            if w.dayGoal > 0 { RuleMark(y: .value("Plan", w.dayGoal)).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4])).foregroundStyle(.secondary) }
        }
        .chartXScale(domain: days.map(key))
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks { v in
                AxisValueLabel {
                    if let s = v.as(String.self), let d = days.first(where: { key($0) == s }) {
                        Text(d.formatted(.dateTime.weekday(.narrow))).font(.caption).bold(d == coach.today).foregroundStyle(d == coach.today ? Color.brand : Color.secondary)
                    }
                }
            }
        }
        .frame(height: 110).accessibilityHidden(true)
    }

    /// Two days share the letter T, so the letter alone can't name a column.
    private func key(_ d: Date) -> String { d.formatted(.iso8601.year().month().day()) }
}

extension Coach {
    func weekDeficitInsight(_ w: EnergyWeek) -> Insight {
        let behind = w.deficit < 0
        let since = firstWeek ? "you started on \(startDay.formatted(.dateTime.weekday(.wide)))" : "Monday"
        let guessed = w.days.contains { !$0.measured }
        return Insight(
            title: behind ? "Ahead on food this week" : "Deficit this week", value: "\(abs(w.deficit).whole) kcal",
            summary: w.days.isEmpty ? "Burned minus eaten, added up since \(since). Log your food and it starts here."
                : behind ? "You've eaten more than you've burned since \(since). The rest of the week can still turn it around: just go back to your normal target."
                : "You've burned this much more than you've eaten since \(since). It's what makes you lose fat: 7,700 kcal is about 1 kg.",
            parts: [
                .init(value: "\(w.burned.whole) kcal", name: "Burned", text: "Staying alive, moving and digesting, on the days that count. Today is included up to now.", tint: .brand),
                .init(value: "\(w.eaten.whole) kcal", name: "Eaten", text: "The food you logged on those days.", tint: .food),
            ] + (w.goal > 0 ? [.init(value: "\(w.goal.whole) kcal", name: "Your target", text: "\(w.dayGoal.whole) kcal a day × \(budgetDays) \(budgetDays == 1 ? "day" : "days"). The dashed line shows one day. Change it in Settings, or ask the coach.\(deficitLimited ? " You set \(profile.weekDeficit.whole), but that would mean eating less than a safe minimum." : "")")] : []),
            steps: w.days.map { ($0.date.formatted(.dateTime.weekday(.wide)) + ($0.date == today ? ", so far" : $0.measured ? "" : " (average burn)"), "\($0.deficit.whole) kcal") }
                + [(behind ? "Ahead on food" : "Deficit", "\(abs(w.deficit).whole) kcal"), ("In body fat", "≈ \(max(0, w.fatKg).two) kg")],
            note: [w.skipped > 0 ? "\(w.skipped) \(w.skipped == 1 ? "day is" : "days are") left out, because little or no food was logged." : nil,
                   guessed ? "Days without Apple Watch calories use your average burn." : nil,
                   "Watches and food logs can both be off, so the weekly scale trend has the last word."].compactMap { $0 }.joined(separator: " "))
    }
}
