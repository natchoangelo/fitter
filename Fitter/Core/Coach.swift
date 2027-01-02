import Foundation

/// Turns saved data into today's numbers.
struct Coach {
    let now: Date
    let profile: Profile
    let weights: [DayValue]
    let trend: [DayValue]
    let kg: Double
    let resting: Double
    let formulaBurn: Double
    let measuredBurn: Double?
    let burn: Double
    let target: Double
    /// Lean enough, so the plan keeps your weight where it is.
    let holding: Bool
    let protein: Double
    /// Burned minus eaten over all full days, in kcal.
    let banked: Double
    let kcalByDay: [Date: Double]
    let proteinByDay: [Date: Double]
    let lastFood: Date?
    let workouts: [WorkoutLog]
    /// Oldest first.
    let measurements: [Measurement]
    let waist: Double?
    let latest: [KeyPath<Measurement, Double?>: Double]
    /// What the trainer added to the plan.
    let focus: [Focus]
    let spots: WeakSpots

    private let cal = Calendar.current

    init(profile: Profile, weighIns: [WeighIn], foods: [FoodEntry], workouts: [WorkoutLog], measurements: [Measurement], reviews: [TrainerReview] = [], now: Date = .now) {
        let cal = Calendar.current
        self.now = now
        self.profile = profile
        self.workouts = workouts
        focus = reviews.filter(\.inPlan).max { $0.date < $1.date }?.advice?.muscles ?? []
        weights = weighIns.map { DayValue(day: cal.startOfDay(for: $0.date), value: $0.kg) }.sorted { $0.day < $1.day }
        trend = Engine.trend(weights)
        kg = trend.last?.value ?? profile.startKg
        // The plan is set from data up to Sunday night, so one odd weigh-in can't move this week's target.
        let monday = cal.startOfDay(for: cal.date(byAdding: .day, value: -((cal.component(.weekday, from: now) + 5) % 7), to: now)!)
        let planKg = trend.last { $0.day < monday }?.value ?? profile.startKg
        let age = Engine.age(born: profile.born, on: now)
        resting = Engine.restingBurn(kg: planKg, cm: profile.heightCm, age: age, sex: profile.sex)
        formulaBurn = resting * profile.activityRaw
        kcalByDay = foods.reduce(into: [:]) { $0[cal.startOfDay(for: $1.date), default: 0] += $1.kcal }
        proteinByDay = foods.reduce(into: [:]) { $0[cal.startOfDay(for: $1.date), default: 0] += $1.protein }
        lastFood = foods.map(\.date).max()
        measuredBurn = Engine.measuredBurn(weights: weights.filter { $0.day < monday }, intake: kcalByDay.map { DayValue(day: $0.key, value: $0.value) },
                                           formula: formulaBurn, resting: resting)
        burn = measuredBurn ?? formulaBurn
        // Stop cutting once weight is well inside the healthy range.
        let lean = Engine.bmi(kg: planKg, cm: profile.heightCm) < 21
        holding = lean
        target = lean ? (burn / 50).rounded() * 50 : Engine.calorieTarget(burn: burn, kgPerWeek: profile.paceRaw, sex: profile.sex)
        // Uses the formula and never the measured burn: that one comes from the scale, so paper and scale would always agree.
        var saved = 0.0, next = 0, dayKg = trend.first?.value ?? profile.startKg
        let today = cal.startOfDay(for: now)
        for (day, eaten) in kcalByDay.sorted(by: { $0.key < $1.key }) where day < today && eaten >= resting * 0.6 {
            while next < trend.count, trend[next].day <= day { dayKg = trend[next].value; next += 1 }
            saved += Engine.restingBurn(kg: dayKg, cm: profile.heightCm, age: age, sex: profile.sex) * profile.activityRaw - eaten
        }
        banked = saved
        protein = Engine.proteinTarget(kg: kg, cm: profile.heightCm)
        let byDate = measurements.sorted { $0.date < $1.date }
        self.measurements = byDate
        var latest: [KeyPath<Measurement, Double?>: Double] = [:]
        for m in byDate { for s in Site.allCases { if let v = m[keyPath: s.key] { latest[s.key] = v } } }
        self.latest = latest
        waist = latest[\.waist]
        let enough = resting * 0.6
        spots = WeakSpots(foods: foods, full: kcalByDay.filter { $0.key < today && $0.value >= enough }, target: target, today: today)
    }

    /// Today is a weak spot and it isn't over yet.
    var riskyToday: Bool {
        guard let s = spots.spot, s.covers(today), !s.weekdays.isEmpty || s.part != nil else { return false }
        return cal.component(.hour, from: now) < (s.part?.ends ?? 24)
    }

    var today: Date { cal.startOfDay(for: now) }
    var eaten: Double { kcalByDay[today] ?? 0 }
    var left: Double { target - eaten }
    var proteinEaten: Double { proteinByDay[today] ?? 0 }
    /// The food target can't go as low as your weekly deficit target asks for.
    var deficitLimited: Bool { burn - profile.weekDeficit / 7 < Engine.calorieFloor(profile.sex) - 5 }
    /// Your target for a full week, or what's possible without eating too little. 0 when there's nothing left to lose.
    var weekDeficitTarget: Double {
        if holding { return 0 }
        return deficitLimited ? max(0, (burn - target) * 7) : profile.weekDeficit
    }
    var kgPerWeek: Double { Engine.kgPerWeek(burn: burn, intake: target) }
    var todayKg: Double? { weights.last { $0.day == today }?.value }

    // MARK: Week, Monday to Sunday

    var weekDays: [Date] {
        let monday = cal.date(byAdding: .day, value: -((cal.component(.weekday, from: today) + 5) % 7), to: today)!
        return (0..<7).map { cal.date(byAdding: .day, value: $0, to: monday)! }
    }
    /// The day you started: when you set up the app, or your first logged food if that's earlier.
    var startDay: Date { cal.startOfDay(for: min(profile.created, kcalByDay.keys.min() ?? profile.created)) }
    /// Days before you started don't count towards the budget or the weekly goals.
    var budgetDays: Int { weekDays.filter { $0 >= startDay }.count }
    /// You started after Monday, so this week is shorter.
    var firstWeek: Bool { (1..<7).contains(budgetDays) }
    /// A full week's goal, scaled to the days you have in your first week.
    func weekGoal(_ full: Int) -> Int { firstWeek ? max(1, Int((Double(full * budgetDays) / 7).rounded())) : full }
    /// Training days in the normal week from the day you started. 0 if you start on a Sunday.
    var trainGoal: Int { (firstWeek ? normalWeek.suffix(budgetDays) : normalWeek[...]).filter { $0 != nil }.count }
    var weekBudget: Double { target * Double(budgetDays) }
    var weekEaten: Double { weekDays.reduce(0) { $0 + (kcalByDay[$1] ?? 0) } }

    // MARK: Fat loss on paper

    /// Finished days with a believable amount of food logged.
    var fullDays: [Date: Double] { kcalByDay.filter { $0.key < today && $0.value >= resting * 0.6 } }

    var lost: Double { (trend.first?.value ?? profile.startKg) - kg }

    // MARK: Waist

    var waistGoal: Double { Engine.waistGoal(cm: profile.heightCm) }
    /// Roughly 1 cm of waist for each kg lost.
    var kgToWaistGoal: Double? { waist.map { max(0, $0 - waistGoal) } }
    var weeksToWaistGoal: Int? {
        guard let need = kgToWaistGoal else { return nil }
        let ratio = burn / max(formulaBurn, 1)
        let days = Engine.days(from: kg, to: kg - need, intake: target) { w in
            Engine.restingBurn(kg: w, cm: profile.heightCm, age: Engine.age(born: profile.born, on: now), sex: profile.sex) * profile.activityRaw * ratio
        }
        return days.map { Int((Double($0) / 7).rounded(.up)) }
    }
    var bodyFat: Double? {
        guard let waist, let neck = latest[\.neck] else { return nil }
        return Engine.bodyFat(sex: profile.sex, cm: profile.heightCm, waist: waist, neck: neck, hips: latest[\.hips])
    }

    // MARK: Training

    var weekWorkouts: [WorkoutLog] { workouts.filter { $0.date >= weekDays[0] } }
    var daysTrained: Int { weekDays.filter { !done($0).isEmpty }.count }
    var walksDone: Int { workouts.filter { $0.planID == Plan.walkID }.count }
    var walkLevel: WalkLevel { Plan.levels[Plan.level(walksDone: walksDone)] }
    var plannedToday: String? { weekDays.firstIndex(of: today).flatMap { weekPlan[$0] } }
    func done(_ day: Date) -> [WorkoutLog] { workouts.filter { cal.isDate($0.date, inSameDayAs: day) } }

    /// Every recorded workout with this exercise, newest first.
    func sessions(_ exercise: String) -> [Session] {
        workouts.sorted { $0.date > $1.date }.compactMap { w in
            let s = w.sets.filter { $0.exercise == exercise }
            return s.isEmpty ? nil : Session(date: w.date, sets: s)
        }
    }
    func target(_ e: Exercise) -> Target { Progress.target(e, past: sessions(e.id), now: now) }
    func best(_ exercise: String) -> Double? {
        workouts.flatMap(\.sets).filter { $0.exercise == exercise && $0.kg > 0 }.map { Engine.oneRepMax(kg: $0.kg, reps: $0.reps) }.max()
    }

    // MARK: Challenges

    var weighStreak: Int { Engine.streak(Set(weights.map(\.day)), today: now) }
    var foodStreak: Int { Engine.streak(Set(kcalByDay.keys), today: now) }

    struct Challenge: Identifiable {
        var id: String { name }
        var name: String
        var symbol: String
        var done: Int
        var goal: Int
        var why: String
        /// The goal of a normal week.
        var full: Int
        var complete: Bool { done >= goal }
    }

    var challenges: [Challenge] {
        let past = weekDays.filter { $0 <= today && (!firstWeek || $0 >= startDay) }
        let protein5 = weekGoal(5), six = weekGoal(6)
        let all = [
            Challenge(name: "Train", symbol: "figure.strengthtraining.traditional", done: daysTrained, goal: trainGoal,
                      why: "Days you trained. A full week is \(profile.f45 ? "2 strength days, 2 F45 classes and 2 walk days" : "3 strength days and 3 walk days"). Strength tells your body to keep muscle while fat goes.", full: 6),
            Challenge(name: "Protein", symbol: "bolt.fill", done: past.filter { (proteinByDay[$0] ?? 0) >= protein * 0.9 }.count, goal: protein5,
                      why: "Reach 90% of your protein target on \(protein5) \(protein5 == 1 ? "day" : "days"). Protein keeps you full and protects muscle.", full: 5),
            Challenge(name: "Weigh in", symbol: "scalemass.fill", done: past.filter { d in weights.contains { $0.day == d } }.count, goal: six,
                      why: "Six points a week make the trend line trustworthy. Single days don't matter.", full: 6),
            Challenge(name: "Log food", symbol: "camera.fill", done: past.filter { (kcalByDay[$0] ?? 0) >= resting * 0.6 }.count, goal: six,
                      why: "Six full days a week let the app measure your real burn instead of guessing it.", full: 6),
        ]
        return all.filter { $0.goal > 0 } // starting on a rest day
    }

    struct Badge: Identifiable {
        var id: String { name }
        var name: String
        var symbol: String
        var earned: Bool
        var how: String
    }

    var badges: [Badge] {
        [
            Badge(name: "First kilo", symbol: "1.circle.fill", earned: lost >= 1, how: "Trend weight down 1 kg, or about 7,700 kcal."),
            Badge(name: "7-day streak", symbol: "flame.fill", earned: weighStreak >= 7, how: "Weigh in 7 days in a row."),
            Badge(name: "10 sessions", symbol: "dumbbell.fill", earned: workouts.count >= 10, how: "Finish 10 workouts of any kind."),
            Badge(name: "Hill climber", symbol: "mountain.2.fill", earned: walksDone >= 12, how: "Finish 12 incline walks."),
            Badge(name: "Five kilos", symbol: "5.circle.fill", earned: lost >= 5, how: "Trend weight down 5 kg, or about 38,500 kcal."),
            Badge(name: "Half height", symbol: "ruler.fill", earned: (waist ?? .infinity) < waistGoal, how: "Waist under half your height."),
        ]
    }
}
