import Foundation
import Observation
import SwiftData
import UIKit

/// The chat with your coach. What you see is saved on the phone. What Claude sees is only ever added to, and starts
/// fresh, with up-to-date facts and the last messages, when the app was closed or a conversation gets long.
@MainActor @Observable final class Companion {
    struct Message: Identifiable {
        let id = UUID()
        var date = Date.now
        var mine: Bool
        var text: String
        var photos: [FoodChat.Photo] = []
        var deed: Deed?
    }

    /// Something the coach did in the app.
    struct Deed {
        var symbol: String
        var title: String
        var detail: String
        var undone = false
    }

    struct Problem: Error { var text: String; init(_ text: String) { self.text = text } }

    static let maxTurns = 30, maxRounds = 8, shown = 80, recalled = 16

    private(set) var messages: [Message] = []
    private(set) var busy = false
    private(set) var error: String?
    var vitals = CompanionAI.Vitals()
    @ObservationIgnored private(set) var history: [[String: Any]] = []
    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private var lines: [UUID: ChatLine] = [:]
    @ObservationIgnored private var undos: [UUID: () -> Void] = [:]
    /// Undone since the last message. Claude has to hear about it.
    @ObservationIgnored private var undone: [String] = []
    @ObservationIgnored private var foodIDs: [PersistentIdentifier: String] = [:]
    @ObservationIgnored private var noteIDs: [PersistentIdentifier: String] = [:]
    /// Where the history was before the question that is being answered.
    @ObservationIgnored private var before = 0
    @ObservationIgnored private let ask: (Data) async throws -> Data

    init(_ context: ModelContext, ask: @escaping (Data) async throws -> Data = { try await FoodAI.send($0, for: .coach) }) {
        self.context = context
        self.ask = ask
        var d = FetchDescriptor<ChatLine>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        d.fetchLimit = Self.shown
        for l in ((try? context.fetch(d)) ?? []).reversed() {
            let m = Message(date: l.date, mine: l.mine, text: l.text, photos: l.photos.compactMap { UIImage(data: $0).flatMap(FoodChat.Photo.init) },
                            deed: l.symbol.isEmpty ? nil : Deed(symbol: l.symbol, title: l.text, detail: l.detail, undone: l.undone))
            messages.append(m); lines[m.id] = l
        }
    }

    // MARK: Talking

    func send(_ text: String, photos: [FoodChat.Photo] = []) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !photos.isEmpty, !busy else { return }
        add(Message(mine: true, text: text, photos: photos))
        let turns = history.filter { $0["role"] as? String == "user" }.count
        // An unanswered question is still at the end: start over, with both in it.
        if turns >= Self.maxTurns || history.last?["role"] as? String == "user" { history = [] }
        before = history.count
        if !history.isEmpty { history.append(["role": "user", "content": FoodAI.content("[\(CompanionAI.now(coach(), vitals))\(news())]\n\n" + text, photos: photos.map(\.jpeg))]) }
        await answer()
    }

    var canRetry: Bool { !busy && error != nil && (history.isEmpty || history.last?["role"] as? String == "user") }

    func answer() async {
        guard !busy else { return }
        if history.isEmpty { before = 0; history = [opening()] }
        guard history.last?["role"] as? String == "user" else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            for _ in 0..<Self.maxRounds {
                let r = try CompanionAI.parse(await ask(JSONSerialization.data(withJSONObject: CompanionAI.body(history))))
                history.append(["role": "assistant", "content": r.content])
                if !r.text.isEmpty { add(Message(mine: false, text: r.text)) }
                if r.calls.isEmpty { return }
                history.append(["role": "user", "content": r.calls.map { call -> [String: Any] in
                    do { return ["type": "tool_result", "tool_use_id": call.id, "content": try run(call.name, call.input)] } catch {
                        return ["type": "tool_result", "tool_use_id": call.id, "is_error": true, "content": (error as? Problem)?.text ?? "That didn't work."]
                    }
                }])
            }
            throw FoodAIError.unreadable
        } catch is CancellationError {} catch {
            switch error {
            // Would be declined again with every later message.
            case FoodAIError.refused: history.removeLast(history.count - before)
            // Something in the conversation isn't accepted any more. The next try starts a new one.
            case FoodAIError.other: history = []
            default: break
            }
            self.error = error.localizedDescription
        }
    }

    /// Everything Claude needs to pick up where you were.
    private func opening() -> [String: Any] {
        let c = coach(), tone = UserDefaults.standard.string(forKey: "tone").flatMap(Tone.init) ?? .brutal
        let reviews = (try? context.fetch(FetchDescriptor<TrainerReview>())) ?? []
        var text = CompanionAI.facts(c, foods: all(FoodEntry.self), vitals: vitals, review: reviews.max { $0.date < $1.date }, notes: notes.map { (id($0), $0.text) },
                                     tone: tone, spotPlan: UserDefaults.standard.string(forKey: "spotPlan") ?? "")
        // Also what you sent before it without getting an answer.
        let end = messages.lastIndex { $0.mine } ?? 0
        var start = end
        while start > 0, messages[start - 1].mine { start -= 1 }
        let earlier = messages[..<start].suffix(Self.recalled)
        if !earlier.isEmpty { text += "\n\nEARLIER IN THIS CHAT\n" + earlier.map(line).joined(separator: "\n") }
        text += "\n\nNOW\n[\(CompanionAI.now(c, vitals))\(news())]"
        let asked = messages[start...].filter(\.mine), after = messages[start...].filter { $0.deed != nil }
        if !after.isEmpty { text += "\nYou already did this for the message below, don't do it again:\n" + after.map(line).joined(separator: "\n") }
        return ["role": "user", "content": FoodAI.content(text + "\n\n" + asked.map(\.text).joined(separator: "\n\n"), photos: asked.flatMap(\.photos).map(\.jpeg))]
    }

    private func line(_ m: Message) -> String {
        let day = m.date.formatted(CompanionAI.day)
        if let d = m.deed { return "\(day) (you did: \(d.title), \(d.detail)\(d.undone ? ", which they undid" : ""))" }
        return "\(day) \(m.mine ? "They" : "You"): \(m.photos.isEmpty ? "" : "(\(m.photos.count) photos) ")\(m.text.prefix(600))"
    }

    private func news() -> String {
        defer { undone = [] }
        return undone.isEmpty ? "" : " They undid: " + undone.joined(separator: "; ") + "."
    }

    // MARK: Saving

    private func add(_ m: Message, undo: (() -> Void)? = nil) {
        let l = ChatLine(date: m.date, mine: m.mine, text: m.deed?.title ?? m.text, photos: m.photos.map(\.jpeg), symbol: m.deed?.symbol ?? "", detail: m.deed?.detail ?? "")
        context.insert(l)
        lines[m.id] = l
        if let undo { undos[m.id] = undo }
        messages.append(m)
        try? context.save()
    }

    /// Only until the app is closed. After that it's in the diary like anything else.
    func canUndo(_ m: Message) -> Bool { m.deed?.undone == false && undos[m.id] != nil }

    func undo(_ m: Message) {
        guard !busy, canUndo(m), let i = messages.firstIndex(where: { $0.id == m.id }) else { return }
        undos.removeValue(forKey: m.id)?()
        messages[i].deed?.undone = true
        lines[m.id]?.undone = true
        undone.append("\(m.deed!.title), \(m.deed!.detail)")
        try? context.save()
    }

    /// You changed the notes by hand, so the next message starts a new conversation that knows them.
    func notesEdited() { if !busy { history = [] } }

    /// Clears the chat. Notes and everything that was logged stay.
    func clear() {
        guard !busy else { return }
        for l in all(ChatLine.self) { context.delete(l) }
        messages = []; lines = [:]; undos = [:]; undone = []; history = []; error = nil
        try? context.save()
    }

    // MARK: Data

    private func all<T: PersistentModel>(_: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }
    var notes: [CoachNote] { all(CoachNote.self).sorted { $0.date < $1.date } }

    /// Always from the database, so it includes what was logged a second ago.
    func coach(now: Date = .now) -> Coach {
        let profile = all(Profile.self).first ?? Profile(born: .distantPast, sex: .male, heightCm: 175, startKg: 80, activity: .light, pace: .steady)
        return Coach(profile: profile, weighIns: all(WeighIn.self), foods: all(FoodEntry.self), workouts: all(WorkoutLog.self), measurements: all(Measurement.self), reviews: all(TrainerReview.self), now: now)
    }

    private func id(_ e: FoodEntry) -> String {
        if let s = foodIDs[e.persistentModelID] { return s }
        let s = "f\(foodIDs.count + 1)"; foodIDs[e.persistentModelID] = s; return s
    }
    private func id(_ n: CoachNote) -> String {
        if let s = noteIDs[n.persistentModelID] { return s }
        let s = "n\(noteIDs.count + 1)"; noteIDs[n.persistentModelID] = s; return s
    }
    private func food(_ input: [String: Any]) throws -> FoodEntry {
        guard let s = input["id"] as? String, let e = all(FoodEntry.self).first(where: { foodIDs[$0.persistentModelID] == s }) else { throw Problem("There is no such entry. Use look_up to get the ids.") }
        return e
    }

    // MARK: Doing things

    private func did(_ symbol: String, _ title: String, _ detail: String, undo: @escaping () -> Void) {
        add(Message(mine: false, text: "", deed: Deed(symbol: symbol, title: title, detail: detail)), undo: undo)
    }

    private func date(_ input: [String: Any], _ key: String = "when") throws -> Date {
        guard let d = Self.date(input[key] as? String ?? "", now: .now) else { throw Problem("\(key) must be \"now\", a date like 2027-01-31, or a date and time like 2027-01-31 13:30. It can't be in the future or more than a year ago.") }
        return d
    }

    /// A day without a time becomes noon sharp, which the rest of the app reads as "time unknown".
    nonisolated static func date(_ s: String, now: Date) -> Date? {
        let s = s.trimmingCharacters(in: .whitespaces), cal = Calendar.current
        if s == "now" { return now }
        let p = s.split(whereSeparator: { "-: T".contains($0) }).compactMap { Int($0) }
        guard p.count == 3 || p.count == 5, (1...12).contains(p[1]), (1...31).contains(p[2]),
              let day = cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2])), cal.component(.day, from: day) == p[2] else { return nil }
        var d = day
        if p.count == 5 {
            guard (0..<24).contains(p[3]), (0..<60).contains(p[4]), let t = cal.date(bySettingHour: p[3], minute: p[4], second: 0, of: day) else { return nil }
            d = t
        } else { d = cal.isDate(day, inSameDayAs: now) ? now : cal.date(bySettingHour: 12, minute: 0, second: 0, of: day)! }
        // A few minutes ahead is a rounded "now".
        if d > now, d < now.addingTimeInterval(15 * 60) { d = now }
        return d <= now && d > now.addingTimeInterval(-366 * 86400) ? d : nil
    }

    private func items(_ input: [String: Any]) throws -> [FoodEstimate.Item] {
        guard let raw = input["items"], let d = try? JSONSerialization.data(withJSONObject: raw), let all = try? JSONDecoder().decode([FoodEstimate.Item].self, from: d),
              !all.isEmpty, all.allSatisfy({ $0.plausible && $0.carbs_g >= 0 && $0.fat_g >= 0 }) else { throw Problem("The items are empty or their numbers can't be right.") }
        return all
    }
    private func fill(_ e: FoodEntry, _ title: String?, _ items: [FoodEstimate.Item]) {
        let t = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        e.name = t.isEmpty ? items.prefix(3).map(\.name).joined(separator: ", ") : String(t.prefix(80))
        e.kcal = items.reduce(0) { $0 + $1.kcal }; e.protein = items.reduce(0) { $0 + $1.protein_g }; e.carbs = items.reduce(0) { $0 + $1.carbs_g }; e.fat = items.reduce(0) { $0 + $1.fat_g }
    }
    private func label(_ d: Date) -> String { Calendar.current.isDateInToday(d) ? "" : ", \(d.formatted(.dateTime.weekday(.abbreviated).day().month()))" }
    private func sum(_ e: FoodEntry) -> String { "\(e.kcal.whole) kcal, \(e.protein.whole) g protein" + label(e.date) }
    private func totals(_ d: Date) -> String {
        let c = coach(), day = Calendar.current.startOfDay(for: d)
        return "That day: \(Int((c.kcalByDay[day] ?? 0).rounded())) of \(Int(c.target.rounded())) kcal, protein \(Int((c.proteinByDay[day] ?? 0).rounded())) of \(Int(c.protein.rounded())) g."
    }

    /// Runs one tool and tells Claude how it went.
    func run(_ name: String, _ input: [String: Any]) throws -> String {
        func number(_ k: String, _ range: ClosedRange<Double>) throws -> Double {
            guard let v = (input[k] as? NSNumber)?.doubleValue, range.contains(v) else { throw Problem("\(k) must be between \(range.lowerBound.short) and \(range.upperBound.short).") }
            return v
        }
        switch name {
        case "log_food":
            let foods = try items(input), e = FoodEntry(date: try date(input), name: "", kcal: 0, protein: 0)
            fill(e, input["title"] as? String, foods)
            e.hunger = ["fine": 1, "hungry": 2, "starving": 3][input["hunger"] as? String ?? ""]
            let n = (input["photo"] as? Int ?? 0) - 1, photos = messages.suffix(8).last { $0.mine && !$0.photos.isEmpty }?.photos ?? []
            if photos.indices.contains(n) { e.photo = photos[n].jpeg }
            context.insert(e); try? context.save()
            did("fork.knife", e.name, sum(e)) { if e.modelContext != nil { e.modelContext?.delete(e) } }
            return "Saved as \(id(e)). \(totals(e.date))"

        case "update_food":
            let e = try food(input), foods = try items(input)
            let old = (e.name, e.kcal, e.protein, e.carbs, e.fat)
            fill(e, input["title"] as? String, foods)
            did("pencil", "\(e.name), corrected", sum(e)) { if e.modelContext != nil { (e.name, e.kcal, e.protein, e.carbs, e.fat) = old } }
            return "Changed. \(totals(e.date))"

        case "delete_food":
            let e = try food(input)
            let copy = FoodEntry(date: e.date, name: e.name, kcal: e.kcal, protein: e.protein, carbs: e.carbs, fat: e.fat, photo: e.photo)
            copy.hunger = e.hunger
            let detail = sum(e)
            context.delete(e); try? context.save()
            did("trash", "\(copy.name), removed", detail) { [context] in context.insert(copy) }
            return "Removed. \(totals(copy.date))"

        case "log_weight":
            let kg = try number("kg", 30...300), d = try date(input)
            let usual = coach().kg
            guard abs(kg - usual) < usual * 0.15 else { throw Problem("Their trend weight is \(usual.one) kg, so this looks like a typing mistake or pounds. Ask them.") }
            if let w = all(WeighIn.self).first(where: { Calendar.current.isDate($0.date, inSameDayAs: d) }) {
                let old = w.kg
                w.kg = kg
                did("scalemass.fill", "\(kg.one) kg", "Weigh-in changed from \(old.one) kg" + label(d)) { if w.modelContext != nil { w.kg = old } }
            } else {
                let w = WeighIn(date: d, kg: kg)
                context.insert(w)
                did("scalemass.fill", "\(kg.one) kg", "Weigh-in saved" + label(d)) { if w.modelContext != nil { w.modelContext?.delete(w) } }
            }
            return "Saved. Trend weight is now \(coach().kg.one) kg."

        case "log_measurements":
            let d = try date(input), rows = input["sites"] as? [[String: Any]] ?? []
            let m = Measurement(date: d)
            for r in rows {
                guard let s = Site(rawValue: r["site"] as? String ?? ""), let cm = (r["cm"] as? NSNumber)?.doubleValue, s.range.contains(cm) else { throw Problem("\(r["site"] ?? "A site") doesn't look right in cm. Nothing was saved.") }
                m[keyPath: s.key] = cm
            }
            guard !rows.isEmpty else { throw Problem("No measurements given.") }
            context.insert(m)
            did("ruler.fill", "Measured" + label(d), Site.allCases.compactMap { s in m[keyPath: s.key].map { "\(s.name) \($0.short) cm" } }.joined(separator: ", ")) { if m.modelContext != nil { m.modelContext?.delete(m) } }
            return "Saved."

        case "log_workout":
            let minutes = try number("minutes", 1...300), d = try date(input), kind = input["kind"] as? String ?? "", c = coach()
            guard [Plan.walkID, Plan.f45ID].contains(kind) || Plan.strength.contains(where: { $0.id == kind }) else { throw Problem("kind must be walk, f45, A, B or C.") }
            let kcal = kind == Plan.walkID ? Engine.walkKcal(kg: c.kg, kmh: c.walkLevel.kmh, incline: c.walkLevel.incline, minutes: minutes) : 0
            let watch = (input["kcal"] as? NSNumber)?.doubleValue ?? 0
            guard (0...3000).contains(watch) else { throw Problem("kcal must be between 0 and 3000.") }
            let w = WorkoutLog(date: d, planID: kind, seconds: minutes * 60, kcal: watch > 0 ? watch : kcal)
            context.insert(w)
            did(Plan.symbol(kind), Plan.name(kind), "\(minutes.whole) min, \(c.kcal(w).whole) kcal" + label(d)) { if w.modelContext != nil { w.modelContext?.delete(w) } }
            let now = coach()
            return "Saved. About \(Int(now.kcal(w).rounded())) kcal. Days trained this week: \(now.daysTrained) of \(now.trainGoal)."

        case "change_day":
            let c = coach()
            guard let day = Self.day(input["day"] as? String ?? ""), let i = c.weekDays.firstIndex(of: day), let kind = DayKind(rawValue: input["kind"] as? String ?? "") else { throw Problem("Only days of this week, Monday to Sunday, can change.") }
            guard c.open(i) else { throw Problem("That day is over, or they already trained on it.") }
            guard DayKind(c.weekPlan[i]) != kind else { return "It already is a \(kind.rawValue) day." }
            let p = c.profile, old = (p.weekStart, p.weekPlan), new = c.swapped(i, to: kind)
            p.weekStart = c.weekDays[0]; p.weekPlan = new.plan.map { $0 ?? "" }
            func say(_ i: Int) -> String { "\(c.weekDays[i].formatted(.dateTime.weekday(.wide))): \(new.plan[i].map(Plan.name) ?? "Rest")" }
            let detail = new.with.map(say) ?? "Only this week"
            did("calendar", say(i), detail) { (p.weekStart, p.weekPlan) = old }
            return "Changed. \(say(i)). \(new.with.map { "In return " + say($0) } ?? "")"

        case "set_week_deficit":
            let kcal = try number("kcal", Engine.weekDeficits), p = coach().profile, old = p.paceRaw, before = p.weekDeficit
            guard !coach().holding else { throw Problem("They are lean, so the plan holds their weight and has no deficit.") }
            p.weekDeficit = kcal
            let c = coach()
            did("target", "\(kcal.whole) kcal a week", "Deficit target, was \(before.whole). Food is now \(c.target.whole) kcal a day") { p.paceRaw = old }
            return "Changed. The daily food target is now \(Int(c.target.rounded())) kcal." + (c.deficitLimited ? " That is the lowest safe amount, so the real weekly deficit target is \(Int(c.weekDeficitTarget.rounded())) kcal. Tell them." : "")

        case "look_up":
            guard let from = Self.day(input["from"] as? String ?? ""), let to = Self.day(input["to"] as? String ?? ""), from <= to else { throw Problem("from and to must be dates like 2027-01-31, from first.") }
            return lookUp(from, to)

        case "remember":
            let t = String((input["fact"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
            guard !t.isEmpty else { throw Problem("The fact is empty.") }
            if let same = notes.first(where: { $0.text.lowercased() == t.lowercased() }) { return "Already noted as \(id(same))." }
            let n = CoachNote(text: t)
            context.insert(n); try? context.save()
            did("bookmark.fill", "Remembered", t) { if n.modelContext != nil { n.modelContext?.delete(n) } }
            return "Noted as \(id(n))."

        case "forget":
            guard let s = input["id"] as? String, let n = notes.first(where: { noteIDs[$0.persistentModelID] == s }) else { throw Problem("There is no such note.") }
            let copy = CoachNote(date: n.date, text: n.text)
            context.delete(n); try? context.save()
            did("bookmark.slash", "Forgotten", copy.text) { [context] in context.insert(copy) }
            return "Deleted."

        default: throw Problem("There is no tool called \(name).")
        }
    }

    nonisolated static func day(_ s: String) -> Date? {
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, let d = Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2])), Calendar.current.component(.day, from: d) == p[2] else { return nil }
        return Calendar.current.startOfDay(for: d)
    }

    private func lookUp(_ from: Date, _ to: Date) -> String {
        try? context.save() // gives new entries their lasting id
        let cal = Calendar.current, c = coach(), foods = Dictionary(grouping: all(FoodEntry.self)) { cal.startOfDay(for: $0.date) }
        var out: [String] = [], d = from
        while d <= to, out.count < 31 {
            var l = ["\(d.formatted(CompanionAI.day)):"]
            for e in (foods[d] ?? []).sorted(by: { $0.date < $1.date }) {
                let hunger = e.hunger.flatMap(Hunger.init).map { ", was \($0.name.lowercased())" } ?? ""
                l.append("  \(id(e)) \(Meal.timed(e.date) ? CompanionAI.clock(e.date) : "time unknown") \(e.name.prefix(80)): \(Int(e.kcal.rounded())) kcal, \(Int(e.protein.rounded())) g protein, \(Int(e.carbs.rounded())) g carbs, \(Int(e.fat.rounded())) g fat\(hunger)")
            }
            if let w = c.weights.last(where: { $0.day == d }) { l.append("  scale \(w.value.one) kg") }
            for m in c.measurements where cal.isDate(m.date, inSameDayAs: d) { l.append("  measured " + Site.allCases.compactMap { s in m[keyPath: s.key].map { "\(s.rawValue) \($0.short) cm" } }.joined(separator: ", ")) }
            for w in c.done(d) {
                let sets = w.sets.map { "\(Exercise.byID[$0.exercise]?.name ?? $0.exercise) \($0.kg.short) kg × \($0.reps)" }.joined(separator: ", ")
                l.append("  \(Plan.name(w.planID)) \(Int((w.seconds / 60).rounded())) min, about \(Int(c.kcal(w).rounded())) kcal" + (sets.isEmpty ? "" : ": " + sets))
            }
            out.append(l.count == 1 ? l[0] + " nothing logged" : l.joined(separator: "\n"))
            d = cal.date(byAdding: .day, value: 1, to: d)!
        }
        return out.joined(separator: "\n")
    }
}
