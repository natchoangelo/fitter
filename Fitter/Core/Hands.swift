import Foundation

/// Amounts you can see without a scale, for an average adult hand.
enum Hand: String, CaseIterable, Identifiable {
    case palm, fist, handful, thumb, pinch
    var id: String { rawValue }
    var photo: String { "hand-\(rawValue)" }
    var title: String { self == .handful ? "Cupped handful" : rawValue.capitalized }
    var about: String {
        switch self {
        case .palm: "Meat, fish and tofu. As wide and as thick as your palm, without the fingers. About 100 g cooked, or 130 g raw."
        case .fist: "Rice, pasta, vegetables, fruit, yogurt. About one cup, 250 ml."
        case .handful: "Oats, dry pasta, salad leaves. What one cupped hand holds, about half a cup. Nuts are heavy: 30 g is only half of it, a handful you can close."
        case .thumb: "Oil, butter, peanut butter, cheese. The whole thumb, about one tablespoon or 15 g."
        case .pinch: "Salt and spices. What you hold between two fingertips."
        }
    }

    struct Food: Identifiable, Hashable {
        var name: String
        var hand: Hand
        /// Weight of one palm, fist, handful or thumb of it.
        var grams: Double
        var words: [String]
        /// Before cooking, when that weighs something else.
        var raw: Food.Raw?
        var id: String { name }
        struct Raw: Hashable { var hand: Hand; var grams: Double }
    }

    // Chicken and beef keep about 75% of their weight when cooked, fish and shrimp about 80%.
    private static let meat = Food.Raw(hand: .palm, grams: 135)
    private static let seafood = Food.Raw(hand: .palm, grams: 125)

    /// Palm, thumb and cupped hand: Precision Nutrition and British Nutrition Foundation portion guides.
    /// Fist: one cup, with USDA weights per cup. The longest matching word wins.
    static let foods: [Food] = [
        Food(name: "Chicken or turkey", hand: .palm, grams: 100, words: ["chicken", "turkey"], raw: meat),
        Food(name: "Fish", hand: .palm, grams: 100, words: ["salmon", "fish", "cod", "tuna", "trout", "hake"], raw: seafood),
        Food(name: "Shrimp", hand: .palm, grams: 100, words: ["shrimp", "prawn"], raw: seafood),
        Food(name: "Beef or pork", hand: .palm, grams: 100, words: ["beef", "steak", "pork", "ham", "lamb", "veal", "mince"], raw: meat),
        Food(name: "Tofu", hand: .palm, grams: 100, words: ["tofu", "tempeh"]),
        Food(name: "Rice, cooked", hand: .fist, grams: 160, words: ["rice"], raw: .init(hand: .handful, grams: 90)),
        Food(name: "Pasta, cooked", hand: .fist, grams: 140, words: ["pasta", "penne", "spaghetti", "noodle", "macaroni"], raw: .init(hand: .handful, grams: 45)),
        Food(name: "Potatoes", hand: .fist, grams: 220, words: ["potato", "potatoes"]),
        Food(name: "Beans or lentils, cooked", hand: .fist, grams: 180, words: ["white bean", "black bean", "kidney bean", "chickpea", "lentil"]),
        Food(name: "Green beans", hand: .fist, grams: 125, words: ["green bean"]),
        Food(name: "Spinach, cooked or frozen", hand: .fist, grams: 180, words: ["spinach"], raw: .init(hand: .handful, grams: 15)),
        Food(name: "Salad leaves", hand: .handful, grams: 20, words: ["salad", "lettuce", "rocket"]),
        Food(name: "Vegetables", hand: .fist, grams: 150, words: ["vegetable", "broccoli", "carrot", "pepper", "courgette", "zucchini", "cauliflower", "tomato", "tomatoes"]),
        Food(name: "Berries", hand: .fist, grams: 140, words: ["berries", "blueberries", "raspberries", "strawberries"]),
        Food(name: "Cut fruit", hand: .fist, grams: 160, words: ["mango", "pineapple", "melon", "grapes", "fruit"]),
        Food(name: "Skyr or yogurt", hand: .fist, grams: 245, words: ["skyr", "yogurt", "yoghurt"]),
        Food(name: "Cottage cheese", hand: .fist, grams: 220, words: ["cottage cheese"]),
        Food(name: "Oats", hand: .handful, grams: 40, words: ["oat", "oatmeal", "muesli", "granola"]),
        Food(name: "Peanut butter", hand: .thumb, grams: 16, words: ["peanut butter", "almond butter"]),
        Food(name: "Nuts", hand: .handful, grams: 60, words: ["nut", "almond", "walnut", "cashew", "peanut"]),
        Food(name: "Cheese", hand: .thumb, grams: 15, words: ["cheese", "cheddar", "feta", "mozzarella", "parmesan"]),
        Food(name: "Oil or butter", hand: .thumb, grams: 14, words: ["oil", "butter"]),
    ]

    /// Made from the food, but nothing like it in size.
    private static let mixed = ["soup", "juice", "cake", "chips", "crisps", "fries", "milk", "drink", "bar", "sandwich", "burger", "pizza", "bowl", "curry",
                                "stew", "pie", "sauce", "powder", "wrap", "roll", "sushi", "bread", "cookie", "biscuit", "pudding", "ketchup", "puree", "with", "and"]

    private static func has(_ text: String, _ word: String) -> Bool {
        text.range(of: "\\b\(word)(s|es)?\\b", options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func food(_ name: String) -> Food? {
        if mixed.contains(where: { has(name, $0) }) { return nil }
        // "Peanut butter" holds both words, so the longer name has to win over the first one.
        return foods.filter { f in f.words.contains { has(name, $0) } }
            .max { a, b in length(a, name) < length(b, name) }
    }
    private static func length(_ f: Food, _ name: String) -> Int { f.words.filter { has(name, $0) }.map(\.count).max() ?? 0 }

    /// "150 g of cooked chicken" is about 1½ palms. Nil when a hand can't say it well.
    static func size(_ name: String, grams: Double) -> String? {
        guard let f = food(name) else { return nil }
        let uncooked = ["raw", "dry", "uncooked", "fresh"].contains { has(name, $0) }
        if uncooked, let r = f.raw { return say(grams / r.grams, r.hand) }
        return say(grams / f.grams, f.hand)
    }

    static func say(_ n: Double, _ hand: Hand) -> String? {
        guard n >= 0.35, n <= 8 else { return nil }
        let near = max(0.5, (n * 2).rounded() / 2), whole = Int(near), half = near > Double(whole)
        let count = (whole > 0 ? "\(whole)" : "") + (half ? "½" : "")
        let off = (n - near) / near
        let hint = off > 0.1 ? "a bit over " : off < -0.1 ? "a bit under " : ""
        return "\(hint)\(count) \(hand.rawValue)\(near > 1 ? "s" : "")"
    }
}
