import Foundation
import SwiftData
import Testing
import UIKit
@testable import Fitter

/// The coach with a scripted stand-in for Claude. Made-up person.
@MainActor struct CompanionTests {
    private final class Script {
        var replies: [() throws -> [String: Any]] = []
        var sent: [[String: Any]] = []
        func ask(_ d: Data) async throws -> Data {
            sent.append(try JSONSerialization.jsonObject(with: d) as! [String: Any])
            return try JSONSerialization.data(withJSONObject: try replies.removeFirst()())
        }
        func say(_ t: String) { replies.append { ["stop_reason": "end_turn", "content": [["type": "thinking", "thinking": "", "signature": "s"], ["type": "text", "text": t]]] } }
        func use(_ name: String, _ input: [String: Any], stop: String = "tool_use") { replies.append { ["stop_reason": stop, "content": [["type": "tool_use", "id": "t1", "name": name, "input": input]]] } }
        func fail(_ e: FoodAIError) { replies.append { throw e } }
        func messages(_ i: Int) -> [[String: Any]] { sent[i]["messages"] as! [[String: Any]] }
        /// Every text or tool result in the last message of request `i`.
        func last(_ i: Int) -> String { (messages(i).last!["content"] as! [[String: Any]]).compactMap { $0["text"] as? String ?? $0["content"] as? String }.joined(separator: "\n") }
    }

    private let container: ModelContainer
    private let script = Script()
    private let chat: Companion
    private var context: ModelContext { container.mainContext }

    init() throws {
        container = try Store.container(inMemory: true)
        let p = Profile(born: Calendar.current.date(from: DateComponents(year: 1990, month: 1, day: 1))!, sex: .male, heightCm: 180, startKg: 90, activity: .light, pace: .steady)
        container.mainContext.insert(p)
        container.mainContext.insert(WeighIn(date: .now.addingTimeInterval(-86400), kg: 90))
        chat = Companion(container.mainContext, ask: script.ask)
    }

    private func count<T: PersistentModel>(_: T.Type) -> Int { (try? context.fetchCount(FetchDescriptor<T>())) ?? -1 }
    private var foods: [FoodEntry] { (try? context.fetch(FetchDescriptor<FoodEntry>())) ?? [] }
    private let eggs: [String: Any] = ["name": "Eggs", "grams": 120, "kcal": 180, "protein_g": 15, "carbs_g": 1, "fat_g": 12]
    private func meal(_ more: [String: Any] = [:]) -> [String: Any] {
        ["title": "Two eggs", "when": "now", "items": [eggs], "hunger": "hungry", "photo": 0].merging(more) { $1 }
    }

    @Test func factsComeFirstAndOnlyOnce() async {
        script.say("Hi"); script.say("Again")
        await chat.send("Hello"); await chat.send("More")
        #expect(script.last(0).contains("WHAT THE APP KNOWS") && script.last(0).contains("YOUR NOTES ABOUT THEM") && script.last(0).hasSuffix("Hello"))
        #expect(!script.last(1).contains("WHAT THE APP KNOWS") && script.last(1).contains("Eaten today"))
        // Claude rejects a conversation whose start was changed.
        let a = script.messages(0), b = script.messages(1)
        #expect(b.count == 3 && NSArray(array: a).isEqual(to: Array(b.prefix(1))))
        #expect((b[1]["content"] as? [[String: Any]])?.first?["signature"] as? String == "s", "Its own words go back exactly as they came")
        #expect(script.sent[0]["system"] as? String == script.sent[1]["system"] as? String)
    }

    @Test func logsFoodAndUndoesIt() async {
        script.use("log_food", meal()); script.say("Logged."); script.say("OK")
        await chat.send("I had two eggs")
        #expect(foods.count == 1 && foods[0].kcal == 180 && foods[0].hunger == 2)
        #expect(script.last(1).contains("Saved as f1") && script.last(1).contains("180 of"))
        #expect(chat.messages.map(\.mine) == [true, false, false])
        let card = chat.messages[1]
        #expect(card.deed?.detail == "180 kcal, 15 g protein" && chat.canUndo(card))
        chat.undo(card)
        #expect(foods.isEmpty && chat.messages[1].deed?.undone == true && !chat.canUndo(chat.messages[1]))
        await chat.send("Thanks")
        #expect(script.last(2).contains("They undid: Two eggs"))
    }

    @Test func correctsInsteadOfLoggingTwice() async {
        script.use("log_food", meal()); script.say("Logged.")
        script.use("update_food", ["id": "f1", "title": "Three eggs", "items": [eggs, eggs]]); script.say("Changed.")
        await chat.send("Eggs"); await chat.send("It was more")
        #expect(foods.count == 1 && foods[0].name == "Three eggs" && foods[0].kcal == 360)
        chat.undo(chat.messages.last { $0.deed != nil }!)
        #expect(foods[0].name == "Two eggs" && foods[0].kcal == 180)
    }

    @Test func photoGoesIntoTheDiary() async throws {
        let photo = try #require(FoodChat.Photo(UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).image { UIColor.red.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 40, height: 40)) }))
        script.use("log_food", meal(["photo": 1])); script.say("Logged.")
        await chat.send("", photos: [photo])
        #expect(foods.first?.photo == photo.jpeg)
        #expect((script.messages(0).last?["content"] as? [[String: Any]])?.first?["type"] as? String == "image")
    }

    @Test func refusesNonsense() async {
        for (tool, input) in [("log_food", meal(["items": []])), ("log_food", meal(["when": "2099-01-01"])), ("log_food", meal(["items": [["name": "x", "grams": 100, "kcal": -5, "protein_g": 1, "carbs_g": 1, "fat_g": 1]]])),
                              ("log_weight", ["kg": 198, "when": "now"]), ("log_workout", ["kind": "swim", "minutes": 30, "when": "now"]),
                              ("log_measurements", ["sites": [["site": "waist", "cm": 9]], "when": "now"]), ("update_food", ["id": "f9", "title": "", "items": [eggs]]),
                              ("change_day", ["day": "2020-01-01", "kind": "rest"]), ("forget", ["id": "n7"]), ("format_phone", [:])] as [(String, [String: Any])] {
            #expect(throws: Companion.Problem.self, "\(tool)") { try chat.run(tool, input) }
        }
        #expect(foods.isEmpty && count(WeighIn.self) == 1 && count(Measurement.self) == 0 && count(WorkoutLog.self) == 0)
        script.use("log_food", meal(["items": []])); script.say("Sorry.")
        await chat.send("Hm")
        #expect(((script.messages(1).last?["content"] as? [[String: Any]])?.first?["is_error"] as? Bool) == true)
    }

    @Test func logsTheRest() throws {
        _ = try chat.run("log_weight", ["kg": 89.4, "when": "now"])
        _ = try chat.run("log_weight", ["kg": 89.2, "when": "now"])
        #expect(count(WeighIn.self) == 2, "One per day")
        _ = try chat.run("log_measurements", ["sites": [["site": "waist", "cm": 95]], "when": "now"])
        _ = try chat.run("log_workout", ["kind": "walk", "minutes": 30, "when": "now"])
        let c = chat.coach()
        #expect(c.todayKg == 89.2 && c.waist == 95 && c.walksDone == 1)
        for m in chat.messages.reversed() { chat.undo(m) }
        let old = chat.coach()
        #expect(old.todayKg == nil && old.waist == nil && old.walksDone == 0)
    }

    @Test func logsAnF45Class() throws {
        let said = try chat.run("log_workout", ["kind": "f45", "minutes": 45, "when": "now", "kcal": 0])
        let c = chat.coach(), w = try #require(c.workouts.first)
        #expect(w.planID == Plan.f45ID && w.kcal == 0 && said.contains("\(Int(c.kcal(w).rounded())) kcal"))
        _ = try chat.run("log_workout", ["kind": "f45", "minutes": 45, "when": "now", "kcal": 510])
        #expect(chat.coach().workouts.contains { $0.kcal == 510 })
        #expect(chat.coach().daysTrained == 1)
    }

    @Test func changesTheWeeklyDeficitAndBack() throws {
        let p = chat.coach().profile, old = p.paceRaw
        let said = try chat.run("set_week_deficit", ["kcal": 3000])
        #expect(abs(p.weekDeficit - 3000) < 0.01 && said.contains("\(Int(chat.coach().target)) kcal"))
        #expect(throws: Companion.Problem.self) { try chat.run("set_week_deficit", ["kcal": 9000]) }
        for m in chat.messages.reversed() { chat.undo(m) }
        #expect(p.paceRaw == old)
    }

    @Test func movesADayAndBack() throws {
        let c = chat.coach(), i = c.weekDays.firstIndex(of: c.today)!, before = c.weekPlan
        let kind: DayKind = DayKind(before[i]) == .rest ? .walk : .rest
        _ = try chat.run("change_day", ["day": c.today.formatted(CompanionAI.day), "kind": kind.rawValue])
        #expect(DayKind(chat.coach().weekPlan[i]) == kind)
        chat.undo(chat.messages.last!)
        #expect(chat.coach().weekPlan == before)
    }

    @Test func remembersAcrossRestarts() async throws {
        script.use("remember", ["fact": "Bad left knee"]); script.say("Noted.")
        await chat.send("My left knee hurts on lunges")
        #expect(try chat.run("remember", ["fact": "bad left knee"]).hasPrefix("Already"))
        // The app is opened again.
        let later = Script(); later.say("Hi")
        let again = Companion(context, ask: later.ask)
        #expect(again.messages.count == 3 && !again.canUndo(again.messages[1]))
        await again.send("What now?")
        #expect(later.messages(0).count == 1)
        for s in ["n1: Bad left knee", "EARLIER IN THIS CHAT", "My left knee hurts on lunges", "you did: Remembered"] { #expect(later.last(0).contains(s)) }
        #expect(try again.run("forget", ["id": "n1"]) == "Deleted.")
        #expect(again.notes.isEmpty)
    }

    @Test func retryNeverLogsTwice() async {
        script.use("log_food", meal()); script.fail(.offline); script.say("There you go.")
        await chat.send("Two eggs")
        #expect(chat.error != nil && chat.canRetry)
        await chat.answer()
        #expect(chat.error == nil && foods.count == 1)
        #expect(script.messages(2).count == 3, "Continues after the tool")
        // A conversation Claude no longer accepts starts over, and hears what is already done.
        script.use("log_food", meal(["title": "Toast"])); script.fail(.other(400)); script.say("Done.")
        await chat.send("And toast")
        await chat.answer()
        #expect(foods.count == 2 && script.messages(5).count == 1)
        #expect(script.last(5).contains("don't do it again") && script.last(5).contains("Toast") && script.last(5).hasSuffix("And toast"))
    }

    @Test func aFailedQuestionIsntLost() async {
        script.fail(.offline); script.say("Both.")
        await chat.send("First"); await chat.send("Second")
        #expect(script.messages(1).count == 1 && script.last(1).hasSuffix("First\n\nSecond"))
    }

    @Test func cutShortAnswersNeverAct() async {
        for stop in ["max_tokens", "schema_enforcement_failed", "refusal"] {
            script.use("log_food", meal(), stop: stop)
            await chat.send("Eggs")
            #expect(chat.error != nil)
        }
        #expect(foods.isEmpty)
    }

    @Test func stopsGoingInCircles() async {
        for _ in 0..<Companion.maxRounds { script.use("look_up", ["from": "2026-01-01", "to": "2026-01-02"]) }
        await chat.send("Loop")
        #expect(script.replies.isEmpty && chat.error != nil && !chat.busy)
    }

    @Test func looksUpTheDiary() throws {
        let e = FoodEntry(date: Companion.day("2026-05-04")!.addingTimeInterval(13.5 * 3600), name: "Soup", kcal: 300, protein: 10)
        context.insert(e)
        context.insert(WorkoutLog(date: Companion.day("2026-05-05")!.addingTimeInterval(3600), planID: "A", seconds: 1500, sets: [SetLog(exercise: "goblet", kg: 12, reps: 10)]))
        let s = try chat.run("look_up", ["from": "2026-05-04", "to": "2026-05-06"])
        #expect(s.contains("f1 13:30 Soup: 300 kcal") && s.contains("12 kg × 10") && s.contains("2026-05-06: nothing logged"))
        _ = try chat.run("delete_food", ["id": "f1"])
        #expect(foods.isEmpty)
        chat.undo(chat.messages.last!)
        #expect(foods.first?.name == "Soup")
        #expect(try chat.run("look_up", ["from": "2020-01-01", "to": "2026-01-01"]).split(separator: "\n").count == 31, "A month at most")
    }

    @Test func dates() {
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 5, day: 15, hour: 14))!
        #expect(Companion.date("now", now: now) == now)
        #expect(Companion.date("2026-05-15", now: now) == now)
        #expect(Companion.date("2026-05-15 08:30", now: now) == now.addingTimeInterval(-5.5 * 3600))
        #expect(Companion.date("2026-05-15 14:10", now: now) == now, "Rounded up")
        #expect(Companion.date("2026-05-14", now: now).map(Meal.timed) == false, "Only the day is known")
        for bad in ["", "yesterday", "2026-05-15 20:00", "2026-02-30", "2024-01-01", "2026-05-14 25:00"] { #expect(Companion.date(bad, now: now) == nil, "\(bad)") }
    }

    @Test func clearKeepsDiaryAndNotes() async {
        script.use("log_food", meal()); script.use("remember", ["fact": "Hates fish"]); script.say("OK")
        await chat.send("Eggs, and I hate fish")
        chat.clear()
        #expect(chat.messages.isEmpty && count(ChatLine.self) == 0 && foods.count == 1 && chat.notes.count == 1)
    }

    @Test func requestIsWellFormed() throws {
        let b = CompanionAI.body([])
        #expect(JSONSerialization.isValidJSONObject(b))
        for k in ["temperature", "top_p", "top_k", "tool_choice"] { #expect(b[k] == nil) }
        let tools = try #require(b["tools"] as? [[String: Any]])
        #expect(Set(tools.compactMap { $0["name"] as? String }).count == tools.count)
        for t in tools {
            let s = try #require(t["input_schema"] as? [String: Any]), p = try #require(s["properties"] as? [String: Any])
            #expect(t["strict"] as? Bool == true && s["additionalProperties"] as? Bool == false && Set(s["required"] as? [String] ?? []) == Set(p.keys))
        }
        #expect(String(ChatBubble.styled("- **Fish**\n- [x](https://example.com)").characters) == "•  Fish\n•  x")
    }
}
