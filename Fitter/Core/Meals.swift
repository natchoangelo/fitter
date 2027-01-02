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

struct Ingredient: Identifiable {
    var id: String { name }
    var name: String
    var amount: String
    /// The same amount without a scale.
    var hand: String?
    var item: FoodItem
    init(_ name: String, _ amount: String, hand: String? = nil, _ kcal: Double, _ protein: Double, _ carbs: Double, _ fat: Double) {
        self.name = name
        self.amount = amount
        item = FoodItem(name, kcal, protein, carbs, fat)
        let grams = amount.hasSuffix(" g") ? Double(amount.dropLast(2)) : nil
        self.hand = hand ?? grams.flatMap { Hand.size(name, grams: $0) }
    }
}

struct Step {
    var text: String
    /// Only when there is something to wait for.
    var minutes: Int?
    init(_ text: String, _ minutes: Int? = nil) { self.text = text; self.minutes = minutes }
}

/// One serving of something simple.
struct MealIdea: Identifiable {
    enum Kind: String, CaseIterable, Identifiable {
        case drink = "Drink", fridge = "From fridge", quick = "Under 15 min"
        var id: String { rawValue }
    }
    var id: String { name }
    var name: String
    /// Name of the picture in the asset catalog.
    var photo: String
    var kind: Kind
    var prep: Int
    var cook = 0
    var items: [Ingredient]
    /// Seasoning that doesn't count.
    var extras = ""
    var steps: [Step]
    var tip: String

    var minutes: Int { prep + cook }
    var kcal: Double { items.reduce(0) { $0 + $1.item.kcal } }
    var protein: Double { items.reduce(0) { $0 + $1.item.protein } }
    var carbs: Double { items.reduce(0) { $0 + $1.item.carbs } }
    var fat: Double { items.reduce(0) { $0 + $1.item.fat } }

    private static let whey = Ingredient("Whey", "30 g", hand: "1 scoop", 120, 24, 3, 1.5)
    private static let rice = Ingredient("Microwave rice", "125 g", hand: "half a pouch, a bit under 1 fist", 200, 4, 43, 2)
    private static let oil = Ingredient("Olive oil", "10 ml", hand: "2 teaspoons", 90, 0, 0, 10)
    private static let wrap = Ingredient("Wholegrain wrap", "1", 180, 5, 30, 4)

    static let all: [MealIdea] = [
        MealIdea(name: "Peanut banana shake", photo: "meal-peanut-shake", kind: .drink, prep: 2, items: [
            Ingredient("Semi-skimmed milk", "300 ml", hand: "1 large glass", 140, 10, 14, 5), whey,
            Ingredient("Banana", "1", 105, 1, 27, 0.4), Ingredient("Peanut butter", "15 g", 90, 4, 3, 7.5),
        ], steps: [Step("Pour the milk into the blender first, so nothing sticks."), Step("Add the banana, whey and peanut butter."), Step("Blend until smooth.", 1)],
           tip: "Use a frozen banana for a thicker shake."),
        MealIdea(name: "Green mango shake", photo: "meal-mango-shake", kind: .drink, prep: 3, items: [
            Ingredient("Soy milk", "250 ml", hand: "1 glass", 80, 7, 4, 4.5), whey,
            Ingredient("Frozen mango", "150 g", 90, 1, 22, 0.5), Ingredient("Frozen spinach", "80 g", 20, 2, 2, 0.3),
        ], steps: [Step("Pour in the soy milk, then the spinach and mango, still frozen."), Step("Add the whey."), Step("Blend until no green bits are left.", 2)],
           tip: "You won't taste the spinach. Add a splash of water if it's too thick."),
        MealIdea(name: "Berry kefir", photo: "meal-berry-kefir", kind: .drink, prep: 4, items: [
            Ingredient("Kefir", "300 ml", hand: "1 large glass", 180, 10, 14, 9), whey,
            Ingredient("Frozen berries", "100 g", 50, 1, 11, 0.3), Ingredient("Chia seeds", "10 g", hand: "1 thumb, or a tablespoon", 50, 2, 4, 3),
        ], steps: [Step("Blend the kefir, whey and berries.", 1), Step("Stir in the chia seeds."), Step("Let it stand, so the chia thickens it.", 2)],
           tip: "Chia swells in your stomach too. It keeps you full for longer."),
        MealIdea(name: "Iced protein coffee", photo: "meal-iced-coffee", kind: .drink, prep: 2, items: [
            Ingredient("Semi-skimmed milk", "200 ml", hand: "1 small glass", 95, 7, 10, 3.3), whey, Ingredient("Cold coffee", "1 cup", 2, 0, 0, 0),
        ], extras: "Ice", steps: [Step("Put the milk and whey in a bottle. Shake until there are no lumps."), Step("Add the coffee and ice, and shake again.")],
           tip: "Let hot coffee cool first. Heat makes whey clump."),
        MealIdea(name: "Skyr, berries and oats", photo: "meal-skyr", kind: .fridge, prep: 2, items: [
            Ingredient("Skyr", "250 g", 160, 27, 10, 0.5), Ingredient("Frozen berries", "150 g", 75, 1, 17, 0.5),
            Ingredient("Oats", "40 g", 150, 5, 24, 3),
        ], extras: "A pinch of cinnamon", steps: [Step("Put the skyr in a bowl."), Step("Stir in the oats and berries.")],
           tip: "Make it the night before: the oats go soft and the berries thaw."),
        MealIdea(name: "Cottage cheese on rye", photo: "meal-rye", kind: .fridge, prep: 3, items: [
            Ingredient("Cottage cheese", "200 g", 180, 22, 8, 7), Ingredient("Rye bread", "60 g", hand: "2 thin slices", 150, 5, 29, 1),
            Ingredient("Cherry tomatoes", "150 g", hand: "about 10", 30, 1, 6, 0.3),
        ], extras: "A pinch of salt and pepper", steps: [Step("Toast the bread if you like it crisp."), Step("Halve the tomatoes."), Step("Spread the cottage cheese thickly and top with the tomatoes.")],
           tip: "What doesn't fit on the bread, eat with a spoon."),
        MealIdea(name: "Salmon wrap", photo: "meal-salmon-wrap", kind: .fridge, prep: 3, items: [
            Ingredient("Smoked salmon", "100 g", hand: "3 to 4 slices", 180, 23, 1, 9), wrap,
            Ingredient("Skyr", "50 g", hand: "3 thumbs", 32, 5, 2, 0), Ingredient("Bagged salad", "40 g", 8, 1, 1, 0),
        ], extras: "Lemon, pepper", steps: [Step("Spread the skyr over the wrap."), Step("Lay the salmon and salad in the middle. Add lemon and pepper."), Step("Fold in both ends, then roll it up tightly.")],
           tip: "Ten seconds in the microwave stops the wrap from tearing."),
        MealIdea(name: "Tuna and white beans", photo: "meal-tuna-beans", kind: .fridge, prep: 4, items: [
            Ingredient("Tuna in water", "110 g", hand: "1 can, drained", 120, 27, 0, 1), Ingredient("White beans", "200 g", hand: "most of a can, a bit over 1 fist", 200, 14, 34, 1),
            Ingredient("Cherry tomatoes", "150 g", hand: "about 10", 30, 1, 6, 0.3), oil,
        ], extras: "Lemon, a pinch of salt and pepper", steps: [Step("Drain the tuna. Drain the beans and rinse them under the tap."), Step("Halve the tomatoes."), Step("Mix everything in one bowl with the oil and lemon.")],
           tip: "Keeps for a day in the fridge, so make two."),
        MealIdea(name: "Chicken rice bowl", photo: "meal-chicken-rice", kind: .quick, prep: 3, cook: 2, items: [
            Ingredient("Cooked chicken", "150 g", 250, 43, 0, 8), rice,
            Ingredient("Salad and light dressing", "1 bowl", hand: "3 handfuls, 1 thumb of dressing", 60, 1, 4, 4),
        ], steps: [Step("Microwave the rice.", 2), Step("Slice the chicken. Take the skin off."), Step("Put it all in one bowl and add the dressing.")],
           tip: "A ready roast chicken gives you three of these. Use it within three days."),
        MealIdea(name: "Lentil soup and chicken", photo: "meal-lentil-soup", kind: .quick, prep: 1, cook: 4, items: [
            Ingredient("Ready lentil soup", "400 g", hand: "1 can or carton", 220, 12, 34, 4), Ingredient("Cooked chicken", "100 g", 165, 29, 0, 5),
        ], steps: [Step("Tear the chicken into a deep bowl and pour the soup over it."), Step("Cover and microwave.", 3), Step("Stir, then heat again until it's steaming hot all the way through.", 1)],
           tip: "Squeeze in some lemon at the end."),
        MealIdea(name: "Eggs and spinach toast", photo: "meal-eggs", kind: .quick, prep: 2, cook: 5, items: [
            Ingredient("Eggs", "3", 215, 19, 1.5, 15), Ingredient("Wholegrain toast", "80 g", hand: "2 slices", 195, 8, 35, 2.5),
            Ingredient("Frozen spinach", "80 g", 20, 2, 2, 0.3),
        ], extras: "A pinch of salt and pepper", steps: [Step("Microwave the spinach in a bowl, then pour off the water.", 2), Step("Toast the bread. Beat the eggs into the spinach with salt and pepper."), Step("Microwave 30 seconds at a time and stir each time, until the eggs are set.", 3)],
           tip: "Stop while they still look a little soft. They keep cooking in the bowl."),
        MealIdea(name: "Salmon and green beans", photo: "meal-salmon-beans", kind: .quick, prep: 2, cook: 10, items: [
            Ingredient("Salmon fillet, raw", "150 g", 310, 30, 0, 21), Ingredient("Frozen green beans", "200 g", 60, 4, 9, 0.5), rice,
        ], extras: "Lemon, a pinch of salt", steps: [Step("Pat the salmon dry and salt it. Heat a non-stick pan on medium-high."), Step("Fry it skin side down. It needs no oil.", 6), Step("Meanwhile microwave the beans with a splash of water.", 4), Step("Turn the salmon and microwave the rice. The fish is done when it flakes easily.", 4)],
           tip: "Don't move the fish while the skin crisps."),
        MealIdea(name: "Shrimp stir-fry", photo: "meal-shrimp", kind: .quick, prep: 2, cook: 10, items: [
            Ingredient("Peeled shrimp, raw", "200 g", 170, 40, 0, 1), Ingredient("Frozen stir-fry vegetables", "250 g", 90, 5, 14, 1), rice, oil,
        ], extras: "1 thumb of soy sauce, garlic", steps: [Step("Heat the oil in a large pan on high. Pat the shrimp dry."), Step("Fry the shrimp until pink all over, then take them out.", 3), Step("Fry the vegetables in the same pan.", 5), Step("Microwave the rice. Put the shrimp back with the soy sauce and stir.", 2)],
           tip: "Frozen shrimp thaw in ten minutes in a bowl of cold water."),
        MealIdea(name: "Turkey tomato pasta", photo: "meal-turkey-pasta", kind: .quick, prep: 1, cook: 13, items: [
            Ingredient("Lean turkey mince, raw", "150 g", 185, 32, 0, 6), Ingredient("Pasta, dry", "60 g", 210, 7, 43, 1),
            Ingredient("Tomato passata", "200 g", hand: "1 glass", 60, 3, 10, 0.5), Ingredient("Olive oil", "5 ml", hand: "1 teaspoon", 45, 0, 0, 5),
        ], extras: "Dried oregano, a pinch of salt", steps: [Step("Bring a pan of salted water to the boil. A kettle makes it faster.", 3), Step("Boil the pasta for as long as the pack says.", 10), Step("Meanwhile fry the turkey in the oil and break it up, until no pink is left.", 5), Step("Add the passata and oregano and let it bubble. Stir in the drained pasta.", 4)],
           tip: "Make double the sauce and freeze half."),
        MealIdea(name: "Chicken pepper wrap", photo: "meal-chicken-wrap", kind: .quick, prep: 4, cook: 10, items: [
            Ingredient("Chicken breast, raw", "150 g", 165, 35, 0, 2.5), Ingredient("Peppers and onion", "200 g", hand: "a bit over 1 fist", 65, 2, 13, 0.5), wrap,
            Ingredient("Skyr", "50 g", hand: "3 thumbs", 32, 5, 2, 0), oil,
        ], extras: "Paprika, cumin, a pinch of salt", steps: [Step("Cut the chicken, peppers and onion into thin strips."), Step("Heat the oil on medium-high. Fry the chicken with the spices.", 5), Step("Add the peppers and onion. Cook until the chicken is white all the way through.", 5), Step("Fill the wrap and add the skyr.")],
           tip: "Wash the knife and board after the raw chicken."),
    ]

    static let common: [FoodItem] = [
        FoodItem("Whey, 30 g", 120, 24, 3, 1.5), FoodItem("Skyr, 250 g", 160, 27, 10, 0.5), FoodItem("Egg", 72, 6, 0.5, 5), FoodItem("Banana", 105, 1, 27, 0.4),
        FoodItem("Apple", 95, 0.5, 25, 0.3), FoodItem("Latte, 300 ml", 140, 9, 14, 5), FoodItem("Almonds, 30 g", 175, 6, 6, 15),
        FoodItem("Dark chocolate, 20 g", 120, 2, 8, 8.5), FoodItem("Beer, 330 ml", 140, 1, 11, 0), FoodItem("Wine, 150 ml", 125, 0, 4, 0),
    ]
}
