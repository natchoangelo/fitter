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
    }
    var is_food: Bool
    var items: [Item]
    /// What the photo can't show, such as oil or sauce.
    var hidden: String
}

enum FoodAIError: LocalizedError {
    case noKey, badKey, billing, busy, offline, refused, unreadable, other(Int)
    var errorDescription: String? {
        switch self {
        case .noKey: "Add your AI key in Settings to read photos."
        case .badKey: "The AI key was rejected. Check it in Settings."
        case .billing: "The AI account needs credit."
        case .busy: "The AI service is busy. Try again in a moment."
        case .offline: "No connection. Try again, or enter it yourself."
        case .refused: "The AI couldn't read this photo. Enter it yourself."
        case .unreadable: "The answer was incomplete. Try again."
        case .other(let code): "The AI service returned error \(code)."
        }
    }
}

/// Sends one food photo to Claude and gets back a structured estimate.
enum FoodAI {
    static let model = "claude-opus-5-6"

    static var hasKey: Bool { Keychain.read() != nil }

    static func estimate(_ image: UIImage, note: String) async throws -> FoodEstimate {
        guard let key = Keychain.read() else { throw FoodAIError.noKey }
        guard let jpeg = image.scaled(maxEdge: 1024).jpegData(compressionQuality: 0.8) else { throw FoodAIError.unreadable }

        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        request.httpBody = try JSONSerialization.data(withJSONObject: body(jpeg: jpeg, note: note))

        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) } catch is CancellationError { throw CancellationError() } catch { throw FoodAIError.offline }
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: break
        case 400 where String(decoding: data, as: UTF8.self).contains("credit balance"): throw FoodAIError.billing
        case 401, 403: throw FoodAIError.badKey
        case 402: throw FoodAIError.billing
        case 429, 500, 504, 529: throw FoodAIError.busy
        case let code: throw FoodAIError.other(code)
        }
        return try parse(data)
    }

    static func body(jpeg: Data, note: String) -> [String: Any] {
        let number: [String: Any] = ["type": "number"]
        let text: [String: Any] = ["type": "string"]
        let item: [String: Any] = [
            "type": "object", "additionalProperties": false,
            "required": ["name", "grams", "kcal", "protein_g", "carbs_g", "fat_g"],
            "properties": ["name": text, "grams": number, "kcal": number, "protein_g": number, "carbs_g": number, "fat_g": number],
        ]
        let schema: [String: Any] = [
            "type": "object", "additionalProperties": false, "required": ["is_food", "items", "hidden"],
            "properties": ["is_food": ["type": "boolean"], "items": ["type": "array", "items": item], "hidden": text],
        ]
        var prompt = """
        Estimate the calories in this meal for a food diary. List each food or drink separately with its most likely \
        weight in grams as served, and its energy and macros for that weight. Judge portions from the plate, cutlery and \
        packaging. Read nutrition labels if they are visible. Give your best middle estimate, not a low one. \
        Names: short, plain English. In "hidden", say in under 12 words what the photo can't show that matters most, \
        such as cooking oil. If there is no food or drink, set is_food to false and return no items.
        """
        if !note.isEmpty { prompt += "\n\nThe person eating it adds: \(note)" }
        return [
            "model": model,
            "max_tokens": 16000,
            "fallbacks": "default",
            "output_config": ["effort": "low", "format": ["type": "json_schema", "schema": schema]],
            "messages": [["role": "user", "content": [
                ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": jpeg.base64EncodedString()]],
                ["type": "text", "text": prompt],
            ]]],
        ]
    }

    static func parse(_ data: Data) throws -> FoodEstimate {
        struct Reply: Decodable {
            struct Block: Decodable { var type: String; var text: String? }
            var stop_reason: String?
            var content: [Block]
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw FoodAIError.unreadable }
        if reply.stop_reason == "refusal" { throw FoodAIError.refused }
        guard reply.stop_reason == "end_turn", let text = reply.content.last(where: { $0.type == "text" })?.text,
              var result = try? JSONDecoder().decode(FoodEstimate.self, from: Data(text.utf8)) else { throw FoodAIError.unreadable }
        result.items = result.items.filter { $0.grams > 0 && $0.grams < 5000 && (0...6000).contains($0.kcal) && $0.protein_g >= 0 }
        return result
    }
}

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
