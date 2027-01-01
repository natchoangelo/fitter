import Foundation

struct FoodItem: Identifiable, Hashable {
    var id: String { name }
    var name: String
    var kcal: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    init(_ name: String, _ kcal: Double, _ protein: Double, _ carbs: Double, _ fat: Double) {
        self.name = name
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
    }
}

struct MealIdea: Identifiable {
    enum Kind: String, CaseIterable, Identifiable {
        case drink = "Drink", fridge = "From fridge", quick = "Under 15 min"
        var id: String { rawValue }
    }
    var id: String { name }
    var name: String
    var symbol: String
    var kind: Kind
    var minutes: Int
    var items: [FoodItem]
    var how: String

    var kcal: Double { items.reduce(0) { $0 + $1.kcal } }
    var protein: Double { items.reduce(0) { $0 + $1.protein } }
    var carbs: Double { items.reduce(0) { $0 + $1.carbs } }
    var fat: Double { items.reduce(0) { $0 + $1.fat } }

    private static let whey = FoodItem("Whey, 30 g", 120, 24, 3, 1.5)

    static let all: [MealIdea] = [
        MealIdea(name: "Peanut banana shake", symbol: "waterbottle.fill", kind: .drink, minutes: 2, items: [
            FoodItem("Semi-skimmed milk, 300 ml", 140, 10, 14, 5), whey,
            FoodItem("Banana", 105, 1, 27, 0.4), FoodItem("Peanut butter, 15 g", 90, 4, 3, 7.5),
        ], how: "Blend in the cup you drink from. One thing to rinse."),
        MealIdea(name: "Green mango shake", symbol: "leaf.fill", kind: .drink, minutes: 2, items: [
            FoodItem("Soy milk, 250 ml", 80, 7, 4, 4.5), whey,
            FoodItem("Frozen mango, 150 g", 90, 1, 22, 0.5), FoodItem("Frozen spinach, 80 g", 20, 2, 2, 0.3),
        ], how: "Blend from frozen. You won't taste the spinach."),
        MealIdea(name: "Berry kefir", symbol: "cup.and.saucer.fill", kind: .drink, minutes: 2, items: [
            FoodItem("Kefir, 300 ml", 180, 10, 14, 9), whey,
            FoodItem("Frozen berries, 100 g", 50, 1, 11, 0.3), FoodItem("Chia seeds, 10 g", 50, 2, 4, 3),
        ], how: "Blend, wait two minutes for the chia to thicken."),
        MealIdea(name: "Iced protein coffee", symbol: "mug.fill", kind: .drink, minutes: 1, items: [
            FoodItem("Semi-skimmed milk, 200 ml", 95, 7, 10, 3.3), whey, FoodItem("Cold coffee", 2, 0, 0, 0),
        ], how: "Shake with ice in a closed bottle."),
        MealIdea(name: "Skyr, berries and oats", symbol: "snowflake", kind: .fridge, minutes: 2, items: [
            FoodItem("Skyr, 250 g", 160, 27, 10, 0.5), FoodItem("Frozen berries, 150 g", 75, 1, 17, 0.5),
            FoodItem("Oats, 40 g", 150, 5, 24, 3),
        ], how: "Stir together. Better after ten minutes in the fridge."),
        MealIdea(name: "Cottage cheese on rye", symbol: "fork.knife", kind: .fridge, minutes: 3, items: [
            FoodItem("Cottage cheese, 200 g", 180, 22, 8, 7), FoodItem("Rye bread, 60 g", 150, 5, 29, 1),
            FoodItem("Cherry tomatoes, 150 g", 30, 1, 6, 0.3),
        ], how: "Spread, top with tomatoes and pepper."),
        MealIdea(name: "Salmon wrap", symbol: "fish.fill", kind: .fridge, minutes: 3, items: [
            FoodItem("Smoked salmon, 100 g", 180, 23, 1, 9), FoodItem("Wholegrain wrap", 180, 5, 30, 4),
            FoodItem("Skyr, 50 g", 32, 5, 2, 0), FoodItem("Bagged salad, 40 g", 8, 1, 1, 0),
        ], how: "Spread the skyr, fill, roll. Eat over the sink."),
        MealIdea(name: "Tuna and white beans", symbol: "takeoutbag.and.cup.and.straw.fill", kind: .fridge, minutes: 4, items: [
            FoodItem("Tuna in water, 110 g drained", 120, 27, 0, 1), FoodItem("White beans, 200 g drained", 200, 14, 34, 1),
            FoodItem("Cherry tomatoes, 150 g", 30, 1, 6, 0.3), FoodItem("Olive oil, 10 ml", 90, 0, 0, 10),
        ], how: "Drain both cans, mix in one bowl, add lemon."),
        MealIdea(name: "Chicken rice bowl", symbol: "bag.fill", kind: .quick, minutes: 5, items: [
            FoodItem("Cooked chicken, 150 g", 250, 43, 0, 8), FoodItem("Microwave rice, 125 g", 200, 4, 43, 2),
            FoodItem("Salad and light dressing", 60, 1, 4, 4),
        ], how: "Buy a cooked chicken. Microwave the rice, mix in one bowl."),
        MealIdea(name: "Lentil soup and chicken", symbol: "flame.fill", kind: .quick, minutes: 5, items: [
            FoodItem("Ready lentil soup, 400 g", 220, 12, 34, 4), FoodItem("Cooked chicken, 100 g", 165, 29, 0, 5),
        ], how: "Microwave both in the soup bowl."),
        MealIdea(name: "Eggs and spinach toast", symbol: "frying.pan.fill", kind: .quick, minutes: 8, items: [
            FoodItem("3 eggs", 215, 19, 1.5, 15), FoodItem("Wholegrain toast, 80 g", 195, 8, 35, 2.5),
            FoodItem("Frozen spinach, 80 g", 20, 2, 2, 0.3),
        ], how: "Microwave the spinach, then scramble the eggs in the same bowl."),
    ]

    static let common: [FoodItem] = [
        whey, FoodItem("Skyr, 250 g", 160, 27, 10, 0.5), FoodItem("Egg", 72, 6, 0.5, 5), FoodItem("Banana", 105, 1, 27, 0.4),
        FoodItem("Apple", 95, 0.5, 25, 0.3), FoodItem("Latte, 300 ml", 140, 9, 14, 5), FoodItem("Almonds, 30 g", 175, 6, 6, 15),
        FoodItem("Dark chocolate, 20 g", 120, 2, 8, 8.5), FoodItem("Beer, 330 ml", 140, 1, 11, 0), FoodItem("Wine, 150 ml", 125, 0, 4, 0),
    ]
}
