import SwiftData
import SwiftUI

/// One tap after you log something. Gone once answered.
struct HungerAsk: View {
    @Query(sort: \FoodEntry.date) private var foods: [FoodEntry]
    var now: Date
    init(now: Date) {
        self.now = now
        let start = Calendar.current.startOfDay(for: now)
        _foods = Query(filter: #Predicate<FoodEntry> { $0.date >= start }, sort: \.date)
    }
    var body: some View {
        // Something logged this minute is newer than the screen's clock.
        if let meal = Meal.open(foods, now: max(now, .now)) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("How hungry were you before?").font(.headline)
                    Spacer()
                    Button("Skip", systemImage: "xmark") { answer(meal, 0) }.labelStyle(.iconOnly).font(.footnote.bold()).foregroundStyle(.secondary)
                }
                Text(meal.name).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 10) {
                    ForEach(Hunger.allCases) { h in
                        Button { answer(meal, h.rawValue) } label: { Text(h.name).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, minHeight: 32) }
                            .buttonStyle(.bordered).buttonBorderShape(.capsule)
                    }
                }
            }
            .card().transition(.opacity.combined(with: .scale(scale: 0.97)))
        }
    }
    private func answer(_ meal: Meal, _ value: Int) { withAnimation { for e in meal.entries { e.hunger = value } } }
}

/// On Today: still learning, nothing found, or your riskiest moment.
struct WeakSpotCard: View {
    var coach: Coach
    @State private var open = false
    @AppStorage("spotPlan") private var plan = ""
    private var spots: WeakSpots { coach.spots }
    private var now: Bool { coach.riskyToday }

    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 14) {
                Image(systemName: now ? "exclamationmark.triangle.fill" : "scope").font(.title2).foregroundStyle(now ? Color.food : Color.brand).frame(width: 36)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline).foregroundStyle(Color.primary)
                    Text(line).font(.footnote).foregroundStyle(.secondary)
                    if !spots.enough { Bar(fraction: Double(spots.days.count) / Double(WeakSpots.minDays), tint: .brand).padding(.top, 4) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }
            .card()
        }
        .buttonStyle(PressStyle()).accessibilityIdentifier("weakspot")
        .sheet(isPresented: $open) { WeakSpotSheet(coach: coach) }
    }

    private var title: String {
        guard let s = spots.spot else { return "Weak spots" }
        return now ? "Today is a weak spot" : "Weak spot: \(s.name)"
    }
    private var line: String {
        if !spots.enough { return "Learning your pattern. \(spots.days.count) of \(WeakSpots.minDays) full days." }
        guard spots.spot != nil else { return spots.over.count < WeakSpots.minOver ? "You rarely go over. Nothing to fix." : "No clear pattern so far." }
        return plan.isEmpty ? "Pick one plan for it." : plan
    }
}

struct WeakSpotSheet: View {
    var coach: Coach
    @Environment(\.dismiss) private var dismiss
    @AppStorage("spotPlan") private var plan = ""
    @AppStorage("spotSince") private var since = 0.0
    @AppStorage("reminders") private var prefs = ReminderPrefs()
    private var spots: WeakSpots { coach.spots }

    var body: some View {
        NavigationStack {
            List {
                if let s = spots.spot { found(s) } else { nothing }
                if !spots.facts.isEmpty {
                    Section("About your hunger") {
                        ForEach(spots.facts, id: \.title) { f in
                            VStack(alignment: .leading, spacing: 3) { Text(f.title).font(.headline); Text(f.text).font(.subheadline).foregroundStyle(.secondary) }.padding(.vertical, 4)
                        }
                    }
                }
                Section {
                    LabeledContent("Full days logged", value: "\(spots.days.count)")
                    LabeledContent("Days over by 10%", value: "\(spots.over.count)")
                    LabeledContent("Hunger taps", value: "\(spots.taps)")
                } header: { Text("Based on") } footer: {
                    Text("The last 8 weeks. A pattern only shows up here if it's unlikely to be chance. It shows what goes together, not what causes it. All worked out on your phone.")
                }
            }
            .navigationTitle("Weak spots").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    @ViewBuilder private func found(_ s: WeakSpots.Spot) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text("This is when you go over").font(.subheadline).foregroundStyle(.secondary)
                Text(s.name).font(.system(.largeTitle, design: .rounded, weight: .bold)).minimumScaleFactor(0.6).lineLimit(1)
            }
            .padding(.vertical, 4)
            ForEach(spots.evidence, id: \.0) { e in LabeledContent(e.0, value: e.1).monospacedDigit() }
        }
        Section {
            ForEach(s.plans, id: \.self) { p in
                Button { if plan != p { plan = p; since = coach.now.timeIntervalSince1970 } } label: {
                    HStack {
                        Text(p).foregroundStyle(Color.primary)
                        Spacer()
                        Image(systemName: plan == p ? "checkmark.circle.fill" : "circle").foregroundStyle(plan == p ? Color.brand : Color(.tertiaryLabel))
                    }
                }
                .accessibilityAddTraits(plan == p ? .isSelected : [])
            }
            if s.plans.contains(plan) {
                Toggle("Warn me before", isOn: Binding { prefs[.spot].on } set: { warn($0, s) })
            }
        } header: { Text("Your plan") } footer: {
            if s.plans.contains(plan), since > 0 {
                let p = spots.progress(s, since: Date(timeIntervalSince1970: since))
                if p.after.1 > 0 { Text("Days over: \(p.before.0) of \(p.before.1) before the plan, \(p.after.0) of \(p.after.1) since.") } else { Text("One plan works better than three. Once the next one has passed, you'll see here if it helps.") }
            } else { Text("Pick one. One plan works better than three.") }
        }
        .onAppear { if prefs[.spot].on { prefs[.spot].minute = s.part?.warnAt ?? 12 * 60 } }
    }

    private var nothing: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text(!spots.enough ? "Still learning" : spots.over.count < WeakSpots.minOver ? "You rarely go over" : "No clear pattern").font(.title2.bold())
                Text(!spots.enough ? "After \(WeakSpots.minDays) full days of food, this shows when you tend to go over your target, and one plan for it. Say how hungry you were when you log, and it also learns what keeps you full."
                     : spots.over.count < WeakSpots.minOver ? "You went over on \(spots.over.count) of \(spots.days.count) days. That's nothing to fix." : "You went over on \(spots.over.count) of \(spots.days.count) days, but not at one particular time. It keeps looking.")
                    .foregroundStyle(.secondary)
                if !spots.enough { Bar(fraction: Double(spots.days.count) / Double(WeakSpots.minDays), tint: .brand) }
            }
            .padding(.vertical, 6)
        }
    }

    private func warn(_ on: Bool, _ s: WeakSpots.Spot) {
        withAnimation { prefs[.spot] = .init(on: on, minute: s.part?.warnAt ?? 12 * 60) }
        if on { Task { if await !Notifier.shared.allow() { withAnimation { prefs[.spot].on = false } } } }
    }
}
