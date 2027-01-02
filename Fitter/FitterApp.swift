import SwiftData
import SwiftUI

@main
struct FitterApp: App {
    private let container: ModelContainer
    @State private var health: Health
    @State private var splash = FitterApp.opening

    init() {
        #if DEBUG
        let demo = CommandLine.arguments.contains("-demo")
        #else
        let demo = false
        #endif
        do { container = try Store.container(inMemory: demo) } catch { fatalError("Could not open the database: \(error)") }
        #if DEBUG
        if demo { Demo.fill(container.mainContext) }
        if demo, CommandLine.arguments.contains("-weak") { Demo.weaken(container.mainContext) }
        #endif
        _health = State(initialValue: Health(demo: demo))
        Notifier.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if CommandLine.arguments.contains("-gallery") { Gallery() } else { root }
            #else
            root
            #endif
        }
        .modelContainer(container)
    }

    private var root: some View {
        ZStack {
            RootView().environment(health).tint(.brand)
            if splash { SplashView { splash = false } }
        }
    }

    /// Only when the app starts, not when you come back to it. Made-up data skips it, unless you add `-splash`.
    private static var opening: Bool {
        #if DEBUG
        !CommandLine.arguments.contains("-demo") || CommandLine.arguments.contains("-splash")
        #else
        true
        #endif
    }
}

struct RootView: View {
    @Query private var profiles: [Profile]
    @Environment(Health.self) private var health
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @State private var tab = RootView.firstTab
    @State private var checkup = false
    @AppStorage("reminders") private var reminders = ReminderPrefs()
    @AppStorage("tone") private var tone = Tone.brutal
    @AppStorage("spotPlan") private var spotPlan = ""

    var body: some View {
        ZStack {
            if let profile = profiles.first {
                CoachReader(profile: profile) { coach in
                    TabView(selection: $tab) {
                        Tab("Today", systemImage: "flame.fill", value: 0) { TodayView(coach: coach, tab: $tab) }
                        Tab("Food", systemImage: "fork.knife", value: 1) { FoodView(coach: coach) }
                        Tab("Coach", systemImage: "message.fill", value: 4) { CompanionView(coach: coach) }
                        Tab("Body", systemImage: "figure.arms.open", value: 2) { BodyView(coach: coach) }
                        Tab("Train", systemImage: "dumbbell.fill", value: 3) { TrainView(coach: coach) }
                    }
                    .onChange(of: !profile.checkupOffered && !health.asking, initial: true) { _, ready in if ready { checkup = true } }
                    .sheet(isPresented: $checkup) { CheckupView(coach: coach) }
                    .onChange(of: Reminder.plan(coach, reminders, tone: tone, spotPlan: spotPlan), initial: true) { _, plan in Task { await Notifier.shared.schedule(plan) } }
                    .onChange(of: Notifier.shared.tab, initial: true) { _, t in if let t { tab = t; Notifier.shared.tab = nil } }
                }
            } else {
                OnboardingView()
            }
            // Hides body photos and numbers in the app switcher.
            if phase == .background || phase == .inactive, !profiles.isEmpty {
                Rectangle().fill(.ultraThickMaterial).ignoresSafeArea()
                    .overlay { Image(systemName: "circle.circle").font(.system(size: 54)).foregroundStyle(.tint) }
            }
        }
        .onChange(of: phase, initial: true) { _, new in
            if new == .active { Task { await health.refresh(context) } }
        }
    }

    private static var firstTab: Int {
        #if DEBUG
        if let i = CommandLine.arguments.firstIndex(of: "-tab"), i + 1 < CommandLine.arguments.count { return Int(CommandLine.arguments[i + 1]) ?? 0 }
        #endif
        return 0
    }
}

/// Loads the data once and hands every screen the same numbers.
struct CoachReader<Content: View>: View {
    var profile: Profile
    @ViewBuilder var content: (Coach) -> Content
    @Query private var weighIns: [WeighIn]
    @Query private var foods: [FoodEntry]
    @Query private var workouts: [WorkoutLog]
    @Query private var measurements: [Measurement]
    @Query private var reviews: [TrainerReview]
    var body: some View {
        TimelineView(.everyMinute) { t in // rolls over at midnight
            content(Coach(profile: profile, weighIns: weighIns, foods: foods, workouts: workouts, measurements: measurements, reviews: reviews, now: t.date))
        }
    }
}

#if DEBUG
/// Every figure at both ends of its movement. Start with `-gallery`.
struct Gallery: View {
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(spacing: 2), count: 4), spacing: 2) {
            ForEach(Exercise.all) { e in
                VStack(spacing: 0) { FigureView(exercise: e, animated: false); Text(e.id).font(.caption2) }
            }
            WalkFigure(incline: 10, moving: false)
        }
        .padding(4)
    }
}

/// Made-up data for screenshots and testing. Start with the launch argument `-demo`.
enum Demo {
    @MainActor static func fill(_ c: ModelContext) {
        let cal = Calendar.current
        func ago(_ d: Int, _ h: Int = 8) -> Date { cal.date(bySettingHour: h, minute: 0, second: 0, of: cal.date(byAdding: .day, value: -d, to: .now)!)! }
        let p = Profile(born: cal.date(from: DateComponents(year: 1990, month: 1, day: 1))!, sex: .male, heightCm: 180, startKg: 95, activity: .light, pace: .steady)
        p.created = ago(24)
        p.checkupOffered = true
        c.insert(p)
        let noise = [0.0, 0.5, -0.3, 0.7, -0.6, 0.2, -0.1]
        for d in 1...24 {
            c.insert(WeighIn(date: ago(d), kg: 92.9 + Double(d) * 0.085 + noise[d % 7]))
            c.insert(FoodEntry(date: ago(d, 12), name: "Lunch", kcal: 980 + Double(d % 5) * 90, protein: 70))
            c.insert(FoodEntry(date: ago(d, 19), name: "Dinner", kcal: 1020 + Double(d % 3) * 60, protein: 75))
            if d % 7 != 0 {
                let id = ["A", "walk", "B", "walk", "f45", "walk"][d % 6]
                let day = Plan.strength.first { $0.id == id }
                let sets = (day?.gym ?? []).flatMap { e in (0..<3).map { n in
                    let x = Exercise.byID[e]!, weeks = (24 - d) / 6
                    return SetLog(exercise: e, kg: x.startKg.map { $0 + (weeks > 1 ? x.step : 0) } ?? 0, reps: x.reps.lowerBound + weeks + (n == 0 ? 1 : 0), left: n == 2 ? 1 : 3)
                } }
                c.insert(WorkoutLog(date: ago(d, 18), planID: id, seconds: id == "f45" ? 2700 : 1620, kcal: id == "walk" ? 260 : 0, sets: sets))
            }
        }
        for (d, w) in [(22, 101.0), (12, 99.5), (2, 98.0)] {
            let m = Measurement(date: ago(d))
            m.waist = w; m.neck = 40; m.chest = 106; m.shoulders = 120; m.arm = 33; m.thigh = 60; m.hips = 105 - (101 - w) / 2; m.forearm = 28; m.wrist = 17.5; m.calf = 38
            c.insert(m)
        }
        c.insert(FoodEntry(date: cal.startOfDay(for: .now).addingTimeInterval(60), name: "Skyr, berries and oats", kcal: 385, protein: 33, carbs: 51, fat: 4))
        c.insert(FoodEntry(date: cal.startOfDay(for: .now).addingTimeInterval(120), name: "Chicken rice bowl", kcal: 510, protein: 48, carbs: 47, fat: 14))
        for (i, d) in [20, 8, 1].enumerated() { c.insert(BodyShot(date: ago(d), image: silhouette(1 - CGFloat(i) * 0.12))) }
    }

    /// Replaces the food with six weeks that go wrong on one evening, the same weekday as today. Start with `-demo -weak`.
    @MainActor static func weaken(_ c: ModelContext) {
        for f in (try? c.fetch(FetchDescriptor<FoodEntry>())) ?? [] { c.delete(f) }
        let cal = Calendar.current
        for d in 1...42 {
            func at(_ h: Int) -> Date { cal.date(bySettingHour: h, minute: 20, second: 0, of: cal.date(byAdding: .day, value: -d, to: .now)!)! }
            let bad = d % 7 == 0, skyr = d % 2 == 0
            for (h, name, kcal, protein, hunger) in [
                (8, skyr ? "Skyr, berries and oats" : "Croissant", skyr ? 385.0 : 420, skyr ? 33.0 : 8, 1),
                (13, "Lunch", 640 + Double(d % 3) * 30, 35, skyr ? 1 : 2), (19, "Dinner", (bad ? 1700 : 800) + Double(d % 4) * 25, 50, bad ? 3 : 2),
            ] {
                let e = FoodEntry(date: at(h), name: name, kcal: kcal, protein: protein); e.hunger = hunger; c.insert(e)
            }
        }
    }

    private static func silhouette(_ belly: CGFloat) -> Data? {
        UIGraphicsImageRenderer(size: CGSize(width: 600, height: 800)).image { r in
            UIColor.systemGray5.setFill(); r.fill(CGRect(x: 0, y: 0, width: 600, height: 800))
            UIColor.systemGray.setFill()
            UIBezierPath(ovalIn: CGRect(x: 250, y: 90, width: 100, height: 120)).fill()
            UIBezierPath(roundedRect: CGRect(x: 300 - 120 * belly, y: 220, width: 240 * belly, height: 320), cornerRadius: 90).fill()
            UIBezierPath(roundedRect: CGRect(x: 225, y: 470, width: 70, height: 300), cornerRadius: 30).fill()
            UIBezierPath(roundedRect: CGRect(x: 305, y: 470, width: 70, height: 300), cornerRadius: 30).fill()
        }.jpegData(compressionQuality: 0.8)
    }
}
#endif
