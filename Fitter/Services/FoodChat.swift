import Foundation
import Observation
import SwiftData

/// One conversation about one day's food. Lives until the day changes or the app closes: what matters ends up in the diary.
@MainActor @Observable final class FoodChat {
    struct Message: Identifiable {
        let id = UUID()
        var mine: Bool
        var text: String
        var meal: Meal?
    }

    struct Meal {
        var title: String
        var rows: [FoodRow]
        /// The diary entry, once added. A correction takes over the entry of the meal it corrects.
        var entry: FoodEntry?
        var added = false
        /// A later message corrected this meal.
        var replaced = false
        /// Gone again if it was deleted in the diary.
        var liveEntry: FoodEntry? { entry.flatMap { $0.modelContext != nil && !$0.isDeleted ? $0 : nil } }
        var inDiary: Bool { added && liveEntry != nil }
    }

    private(set) var busy = false
    private(set) var error: String?
    var messages: [Message] = []
    /// What Claude sees. Only ever added to, and its own messages go back exactly as they came.
    @ObservationIgnored private(set) var history: [[String: Any]] = []

    func send(_ text: String) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        history.append(["role": "user", "content": changedGrams + text])
        messages.append(Message(mine: true, text: text))
        await answer()
    }

    func answer() async {
        guard !busy, history.last?["role"] as? String == "user" else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            receive(try FoodAI.parseChat(await FoodAI.send(JSONSerialization.data(withJSONObject: FoodAI.body(chat: history)))))
        } catch is CancellationError {} catch {
            // A declined message would be declined again with every later one.
            if case FoodAIError.refused = error { history.removeLast() }
            self.error = error.localizedDescription
        }
    }

    var canRetry: Bool { history.last?["role"] as? String == "user" }

    func receive(_ r: (answer: ChatAnswer, content: [[String: Any]])) {
        history.append(["role": "assistant", "content": r.content])
        var meal = r.answer.items.isEmpty ? nil : Meal(title: r.answer.title, rows: r.answer.items.map(FoodRow.init))
        if meal != nil, r.answer.corrects_previous, let last = messages.lastIndex(where: { $0.meal != nil }) {
            meal?.entry = messages[last].meal?.liveEntry
            messages[last].meal?.replaced = true
        }
        messages.append(Message(mine: false, text: r.answer.reply, meal: meal))
    }

    /// Puts the meal in the diary, or updates the entry it corrects.
    func add(_ id: Message.ID, on date: Date, in context: ModelContext) {
        guard let i = messages.firstIndex(where: { $0.id == id }), let meal = messages[i].meal, !meal.replaced, !meal.inDiary else { return }
        let e = meal.liveEntry ?? FoodEntry(date: Calendar.current.isDateInToday(date) ? .now : date, name: "", kcal: 0, protein: 0)
        e.name = meal.title.isEmpty ? meal.rows.prefix(3).map(\.item.name).joined(separator: ", ") : meal.title
        e.kcal = meal.rows.sum(\.kcal); e.protein = meal.rows.sum(\.protein_g); e.carbs = meal.rows.sum(\.carbs_g); e.fat = meal.rows.sum(\.fat_g)
        if e.modelContext == nil { context.insert(e) }
        messages[i].meal?.entry = e
        messages[i].meal?.added = true
    }

    /// Tells Claude about weights changed by hand, so a correction starts from them.
    private var changedGrams: String {
        guard let meal = messages.last(where: { $0.meal != nil })?.meal else { return "" }
        let changed = meal.rows.filter { $0.grams != FoodRow($0.item).grams }
        return changed.isEmpty ? "" : "(In the app I set " + changed.map { "\($0.item.name) to \(Int($0.grams)) g" }.joined(separator: ", ") + ".)\n\n"
    }
}
