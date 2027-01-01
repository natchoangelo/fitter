import Foundation
import SwiftData
import Testing
@testable import Fitter

@MainActor struct FoodChatTests {
    private func reply(grams: Int = 125, kcal: Int = 250, corrects: Bool = false, items: Bool = true) throws -> (ChatAnswer, [[String: Any]]) {
        let item = #"{"name":"Salmon","grams":\#(grams),"kcal":\#(kcal),"protein_g":25,"carbs_g":0,"fat_g":16}"#
        let text = #"{"reply":"Ok.","title":"Salmon","items":[\#(items ? item : "")],"corrects_previous":\#(corrects)}"#
        let data = try JSONSerialization.data(withJSONObject: ["stop_reason": "end_turn", "content": [["type": "thinking", "thinking": "", "signature": "abc/+="], ["type": "text", "text": text]]])
        let r = try FoodAI.parseChat(data)
        return (r.answer, r.content)
    }

    private func entries(_ c: ModelContext) throws -> [FoodEntry] { try c.fetch(FetchDescriptor<FoodEntry>()) }

    @Test func aCorrectionUpdatesTheEntryInsteadOfAddingASecond() throws {
        let context = ModelContext(try Store.container(inMemory: true)), chat = FoodChat()
        chat.receive(try reply())
        chat.add(chat.messages[0].id, on: .now, in: context)
        chat.add(chat.messages[0].id, on: .now, in: context) // a double tap
        #expect(try entries(context).map(\.kcal) == [250])
        chat.receive(try reply(grams: 200, kcal: 400, corrects: true))
        #expect(chat.messages[0].meal?.replaced == true)
        #expect(try entries(context).map(\.kcal) == [250], "Nothing changes before the tap")
        chat.add(chat.messages[1].id, on: .now, in: context)
        #expect(try entries(context).map(\.kcal) == [400])
    }

    @Test func aDifferentMealIsANewEntry() throws {
        let context = ModelContext(try Store.container(inMemory: true)), chat = FoodChat()
        for i in 0..<2 {
            chat.receive(try reply())
            chat.add(chat.messages[i].id, on: .now, in: context)
        }
        #expect(try entries(context).count == 2)
    }

    @Test func correctingADeletedEntryAddsItAgain() throws {
        let context = ModelContext(try Store.container(inMemory: true)), chat = FoodChat()
        chat.receive(try reply())
        chat.add(chat.messages[0].id, on: .now, in: context)
        try context.save()
        context.delete(try entries(context)[0])
        try context.save()
        #expect(chat.messages[0].meal?.inDiary == false)
        chat.receive(try reply(grams: 200, kcal: 400, corrects: true))
        chat.add(chat.messages[1].id, on: .now, in: context)
        #expect(try entries(context).map(\.kcal) == [400])
    }

    @Test func changedWeightsCount() throws {
        let context = ModelContext(try Store.container(inMemory: true)), chat = FoodChat()
        chat.receive(try reply())
        chat.messages[0].meal?.rows[0].grams = 250
        chat.add(chat.messages[0].id, on: .now, in: context)
        #expect(try entries(context).map(\.kcal) == [500])
    }

    @Test func aReplyWithoutFoodHasNoMeal() throws {
        let chat = FoodChat()
        chat.receive(try reply(items: false))
        #expect(chat.messages.count == 1 && chat.messages[0].meal == nil)
    }

    /// Claude rejects a conversation whose earlier part was changed.
    @Test func claudesMessagesGoBackUnchanged() throws {
        let chat = FoodChat(), r = try reply()
        chat.receive(r)
        let sent = try #require(chat.history.last?["content"] as? [[String: Any]])
        #expect(sent as NSArray == r.1 as NSArray)
        #expect(sent.first?["signature"] as? String == "abc/+=")
        let one = FoodAI.body(chat: [["role": "user", "content": "Rice"]]), two = FoodAI.body(chat: chat.history)
        #expect(JSONSerialization.isValidJSONObject(two))
        #expect(one["system"] as? String == two["system"] as? String)
        #expect(one["output_config"] as? NSDictionary == two["output_config"] as? NSDictionary)
    }
}
