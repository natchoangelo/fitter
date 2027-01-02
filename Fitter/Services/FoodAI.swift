import Foundation
import UIKit

struct FoodEstimate: Decodable {
    struct Item: Decodable {
        var name: String
        var grams: Double
        var kcal: Double
        var protein_g: Double
        var carbs_g: Double
        var fat_g: Double

        var plausible: Bool { grams > 0 && grams < 5000 && (0...6000).contains(kcal) && protein_g >= 0 }
    }
    var is_food: Bool
    var items: [Item]
    /// What the photo can't show, such as oil or sauce.
    var hidden: String
}

struct ChatAnswer: Decodable {
    var reply: String
    var title: String
    var items: [FoodEstimate.Item]
    /// Replaces the last meal instead of being a new one.
    var corrects_previous: Bool
}

enum FoodAIError: LocalizedError {
    case noKey, badKey, billing, busy, offline, refused, unreadable, other(Int)
    var errorDescription: String? {
        switch self {
        case .noKey: "Add your AI key first."
        case .badKey: "The AI key was rejected. Check it in Settings."
        case .billing: "The AI account needs credit."
        case .busy: "The AI service is busy. Try again in a moment."
        case .offline: "No connection. Try again."
        case .refused: "The AI couldn't answer this one. Enter it yourself."
        case .unreadable: "The answer was incomplete. Try again."
        case .other(let code): "The AI service returned error \(code)."
        }
    }
}

/// Sends a food photo or a chat to Claude and gets back a structured estimate.
enum FoodAI {
    static let model = "claude-opus-5-6"

    static var hasKey: Bool { fake || Keychain.read() != nil }

    /// UI tests use canned replies: -fakeai
    private static var fake: Bool {
        #if DEBUG
        CommandLine.arguments.contains("-fakeai")
        #else
        false
        #endif
    }

    static func estimate(_ photos: [Data], note: String) async throws -> FoodEstimate {
        try parse(await send(JSONSerialization.data(withJSONObject: body(photos: photos, note: note)), for: .food))
    }

    /// Every AI call goes through here, so every cost is counted, also of answers that turn out to be useless.
    static func send(_ body: Data, for feature: Spending.Feature) async throws -> Data {
        let answer = try await deliver(body)
        await Spending.shared.add(feature, answer)
        return answer
    }

    private static func deliver(_ body: Data) async throws -> Data {
        #if DEBUG
        if fake { try await Task.sleep(for: .seconds(0.4)); return try FakeAI.reply(to: body) }
        #endif
        guard let key = Keychain.read() else { throw FoodAIError.noKey }
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        request.httpBody = body

        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) } catch is CancellationError { throw CancellationError() } catch { throw FoodAIError.offline }
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: return data
        case 400 where String(decoding: data, as: UTF8.self).contains("credit balance"): throw FoodAIError.billing
        case 401, 403: throw FoodAIError.badKey
        case 402: throw FoodAIError.billing
        case 429, 500, 504, 529: throw FoodAIError.busy
        case let code: throw FoodAIError.other(code)
        }
    }

    private static let text: [String: Any] = ["type": "string"]
    private static let flag: [String: Any] = ["type": "boolean"]
    private static let items: [String: Any] = {
        let number: [String: Any] = ["type": "number"]
        return ["type": "array", "items": [
            "type": "object", "additionalProperties": false,
            "required": ["name", "grams", "kcal", "protein_g", "carbs_g", "fat_g"],
            "properties": ["name": text, "grams": number, "kcal": number, "protein_g": number, "carbs_g": number, "fat_g": number],
        ] as [String: Any]]
    }()

    static func request(_ messages: [[String: Any]], fields: [String: Any], system: String? = nil, effort: String = "low") -> [String: Any] {
        let schema: [String: Any] = ["type": "object", "additionalProperties": false, "required": fields.keys.sorted(), "properties": fields]
        var body: [String: Any] = [
            "model": model,
            "max_tokens": 16000,
            "fallbacks": "default",
            "output_config": ["effort": effort, "format": ["type": "json_schema", "schema": schema]],
            "messages": messages,
        ]
        body["system"] = system
        return body
    }

    static func body(photos: [Data], note: String) -> [String: Any] {
        var prompt = """
        Estimate the calories in this meal for a food diary. List each food or drink separately with its most likely \
        weight in grams as served, and its energy and macros for that weight. Judge portions from the plate, cutlery and \
        packaging. Read nutrition labels if they are visible. Several photos show the same meal from other sides, such as \
        the front of a pack and its label: count each food once. For a package, count only what the person says they ate \
        of it, or one normal portion if they don't say, never the whole package by default. "1 of 10" means one piece: \
        divide the pack weight by the number of pieces. What the person writes wins over what you see. Give your best middle estimate, not a low one. \
        Names: short, plain English. In "hidden", say in under 12 words what the photo can't show that matters most, \
        such as cooking oil. If there is no food or drink, set is_food to false and return no items.
        """
        if !note.isEmpty { prompt += "\n\nThe person eating it says: \(note)" }
        return request([["role": "user", "content": content(prompt, photos: photos)]], fields: ["is_food": flag, "items": items, "hidden": text])
    }

    /// Stays the same for a whole chat: Claude rejects a conversation whose start was changed.
    private static let chatRules = """
    You are the food diary inside a calorie app. The person tells you what they ate or drank, often by voice and \
    loosely, sometimes with photos. Work out the calories.

    Photos: judge portions from the plate, cutlery and packaging, and read nutrition labels. What the person writes wins \
    over what you see. Several photos in one message show the same meal unless they say otherwise. For a photo of a \
    package, count what they say they ate of it, or one normal portion, not the whole package.

    "items": each food or drink separately, with its most likely weight in grams as eaten, and its energy and macros \
    for that weight. Use what you know about named brands and shops. When an amount is missing, assume a normal adult \
    portion instead of asking. Count only what this person ate. Include likely cooking oil or butter as its own item \
    when the dish normally has it. Give your best middle estimate, not a low one. Names: short.

    "title": the meal in 2 to 5 words.

    "reply": one or two short, friendly sentences. Say the assumption that matters most. If one detail would change the \
    total a lot, ask for it, but still give your estimate now. Don't repeat the calories or list the items: the app \
    shows them under your reply. No praise, no moralizing, no markdown.

    "corrects_previous": true when this message changes or adds to the meal you last estimated. Then return that whole \
    meal again with the change. False for a different meal.

    If the message isn't about something eaten, answer briefly in "reply" and return no items and an empty title. You \
    can't change the diary yourself: the person taps a button to add each meal, and deletes meals in the Food tab. Meals \
    go on the day that is open there, so if they mention another day, tell them to pick that day first.

    Write in the language the person uses.
    """

    /// One chat message from the person: photos first, then the words.
    static func content(_ words: String, photos: [Data]) -> [[String: Any]] {
        photos.map(image) + (words.isEmpty ? [] : [["type": "text", "text": words]])
    }

    static func image(_ jpeg: Data) -> [String: Any] {
        ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": jpeg.base64EncodedString()]]
    }

    static func body(chat: [[String: Any]]) -> [String: Any] {
        request(chat, fields: ["reply": text, "title": text, "items": items, "corrects_previous": flag], system: chatRules)
    }

    static func parse(_ data: Data) throws -> FoodEstimate {
        var result: FoodEstimate = try decode(data)
        result.items = result.items.filter(\.plausible)
        return result
    }

    /// Also hands back Claude's message exactly as it came, to send along with the next one.
    static func parseChat(_ data: Data) throws -> (answer: ChatAnswer, content: [[String: Any]]) {
        var answer: ChatAnswer = try decode(data)
        answer.items = answer.items.filter(\.plausible)
        guard let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let content = raw["content"] as? [[String: Any]] else { throw FoodAIError.unreadable }
        return (answer, content)
    }

    private struct Reply: Decodable {
        struct Block: Decodable { var type: String; var text: String? }
        var stop_reason: String?
        var content: [Block]
    }

    static func decode<T: Decodable>(_ data: Data) throws -> T {
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw FoodAIError.unreadable }
        if reply.stop_reason == "refusal" { throw FoodAIError.refused }
        guard reply.stop_reason == "end_turn", let text = reply.content.last(where: { $0.type == "text" })?.text,
              let result = try? JSONDecoder().decode(T.self, from: Data(text.utf8)) else { throw FoodAIError.unreadable }
        return result
    }
}

#if DEBUG
/// Stands in for Claude in UI tests: a first meal, then a correction of it.
enum FakeAI {
    static func reply(to body: Data) throws -> Data {
        let sent = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        let format = (sent?["output_config"] as? [String: Any])?["format"] as? [String: Any]
        if ((format?["schema"] as? [String: Any])?["properties"] as? [String: Any])?["focus"] != nil { return try trainer() }
        if ((format?["schema"] as? [String: Any])?["properties"] as? [String: Any])?["points"] != nil { return try forecast() }
        let messages = sent?["messages"] as? [[String: Any]] ?? []
        if sent?["tools"] != nil { return try coach(messages) }
        if ((format?["schema"] as? [String: Any])?["properties"] as? [String: Any])?["is_food"] != nil { return try plate(messages) }
        let again = messages.count > 1
        let photos = (messages.last?["content"] as? [[String: Any]] ?? []).filter { $0["type"] as? String == "image" }.count
        let salmon = again ? #"{"name":"Salmon","grams":200,"kcal":400,"protein_g":40,"carbs_g":0,"fat_g":26}"# : #"{"name":"Salmon","grams":125,"kcal":250,"protein_g":25,"carbs_g":0,"fat_g":16}"#
        let text = """
        {"title":"Salmon, rice and greens","corrects_previous":\(again),
        "reply":"\(again ? "Changed it to a 200 g fillet." : "\(photos > 0 ? "Got \(photos) photo. " : "")I assumed one plain 125 g fillet. Was there any sauce or butter?")",
        "items":[\(salmon),{"name":"Cooked rice","grams":100,"kcal":130,"protein_g":3,"carbs_g":28,"fat_g":0},
        {"name":"Spinach","grams":100,"kcal":25,"protein_g":3,"carbs_g":1,"fat_g":0},{"name":"Green beans","grams":100,"kcal":35,"protein_g":2,"carbs_g":5,"fat_g":0}]}
        """
        return try JSONSerialization.data(withJSONObject: ["stop_reason": "end_turn", "content": [["type": "text", "text": text]]])
    }

    /// Logs a lunch when it hears "I ate" or gets a photo, notes an allergy, and talks otherwise.
    private static func coach(_ messages: [[String: Any]]) throws -> Data {
        let content = messages.last?["content"] as? [[String: Any]] ?? [], words = (content.last?["text"] as? String ?? "").components(separatedBy: "\n\n").last ?? ""
        func reply(_ stop: String, _ blocks: [[String: Any]]) throws -> Data { try JSONSerialization.data(withJSONObject: ["stop_reason": stop, "content": blocks]) }
        if content.first?["type"] as? String == "tool_result" {
            return try reply("end_turn", [["type": "text", "text": "Got it. I assumed a **palm** of chicken and no extra sauce. For dinner:\n- a palm of fish\n- two fists of vegetables"]])
        }
        let photo = content.contains { $0["type"] as? String == "image" }
        if photo || words.contains("I ate") {
            let item: [String: Any] = ["name": "Chicken salad", "grams": 350, "kcal": 420, "protein_g": 38, "carbs_g": 14, "fat_g": 22]
            return try reply("tool_use", [["type": "tool_use", "id": "t\(messages.count)", "name": "log_food", "input": ["title": "Chicken salad", "when": "now", "items": [item], "hunger": "unknown", "photo": photo ? 1 : 0] as [String: Any]]])
        }
        if words.contains("allergic") {
            return try reply("tool_use", [["type": "tool_use", "id": "t\(messages.count)", "name": "remember", "input": ["fact": "Allergic to peanuts"]]])
        }
        return try reply("end_turn", [["type": "text", "text": "You have about 1,255 kcal and 74 g of protein left today. Have the **shrimp stir-fry**: it fits, and it covers most of the protein.\n\nWhat time do you usually have dinner?"]])
    }

    /// One biscuit, or the whole pack of ten when nobody said otherwise.
    private static func plate(_ messages: [[String: Any]]) throws -> Data {
        let content = messages.last?["content"] as? [[String: Any]] ?? []
        let photos = content.filter { $0["type"] as? String == "image" }.count
        let one = (content.last?["text"] as? String ?? "").contains("says: 1 of the 10")
        let text = #"{"is_food":true,"hidden":"","items":[{"name":"Biscuit from \#(photos) photos","grams":\#(one ? 25 : 250),"kcal":\#(one ? 120 : 1200),"protein_g":2,"carbs_g":15,"fat_g":5}]}"#
        return try JSONSerialization.data(withJSONObject: ["stop_reason": "end_turn", "content": [["type": "text", "text": text]]])
    }

    private static func forecast() throws -> Data {
        let text = """
        {"headline":"You're heading for about 88 kg by spring, slower than so far.",
        "points":[{"weeks":4,"kg":91.6,"low":90.9,"high":92.4},{"weeks":8,"kg":89.9,"low":88.6,"high":91.3},{"weeks":12,"kg":88.4,"low":86.5,"high":90.4}],
        "reasons":["You average about 2,240 kcal on logged days.","You train 6 days a week, and hardly miss one.","Dinner is your biggest meal, at about 1,080 kcal."],
        "change":"Swap part of dinner for vegetables to save about 150 kcal a day.","change_kg":86.9}
        """
        return try JSONSerialization.data(withJSONObject: ["stop_reason": "end_turn", "content": [["type": "text", "text": text]]])
    }

    private static func trainer() throws -> Data {
        let text = """
        {"usable":true,"problem":"","summary":"You have a solid frame and strong legs to build on. Most of the change you want will come from a smaller waist and a stronger upper back.",
        "strengths":["Thighs look strong for a beginner","Shoulders are level"],"body_fat_low":24,"body_fat_high":28,
        "focus":[{"area":"back","seen":"Your shoulders roll forward a little and your upper back looks flat.","how":"Pause for one second with your shoulder blades squeezed on every row."},
        {"area":"fat","seen":"Most of your fat sits around the waist.","how":"Keep the 3 walks and your calorie target. Crunches won't shrink it."},
        {"area":"core","seen":"Your lower back arches when you stand.","how":"Breathe out fully and keep your ribs down in the plank."}]}
        """
        return try JSONSerialization.data(withJSONObject: ["stop_reason": "end_turn", "content": [["type": "text", "text": text]]])
    }
}
#endif

/// The AI key lives only in this phone's Keychain. It is never in the code or in a backup.
enum Keychain {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "fitter.ai", kSecAttrAccount as String: "anthropic",
    ]
    static func read() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    @discardableResult static func save(_ value: String) -> Bool {
        SecItemDelete(query as CFDictionary)
        let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return true }
        var q = query
        q[kSecValueData as String] = Data(clean.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}

extension UIImage {
    /// Shrinks and bakes in rotation. Also drops location data.
    func scaled(maxEdge: CGFloat) -> UIImage {
        let ratio = min(1, maxEdge / max(size.width, size.height))
        let target = CGSize(width: size.width * ratio, height: size.height * ratio)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }
}
