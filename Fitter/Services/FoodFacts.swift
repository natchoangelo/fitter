import Foundation

/// A packaged food. All values are for 100 g, or 100 ml for drinks.
struct Product: Equatable {
    var name: String
    var brand: String
    var unit: String
    var kcal: Double
    var protein: Double?
    var carbs: Double?
    var fat: Double?
    /// The whole pack, in `unit`.
    var pack: Double?
    var serving: Double?

    func share(eaten: Double, of pieces: Double) -> Double? {
        guard let pack, eaten > 0, pieces > 0 else { return nil }
        return pack * eaten / pieces
    }
    /// Servings in the pack, when they divide it evenly: 400 g of bread at 57 g is 7.
    var servings: Double? {
        guard let pack, let serving else { return nil }
        let n = (pack / serving).rounded()
        return n >= 2 && abs(pack / serving - n) <= 0.15 ? n : nil
    }
    var usual: Double { serving ?? pack.flatMap { $0 <= 150 ? $0 : nil } ?? 100 }
}

enum FoodFactsError: LocalizedError {
    case unknown, noCalories, offline, busy
    var errorDescription: String? {
        switch self {
        case .unknown: "This product isn't in the database."
        case .noCalories: "This product is in the database, but without its calories."
        case .offline: "No connection. Try again."
        case .busy: "The food database isn't answering. Try again in a moment."
        }
    }
}

/// Looks up a barcode in Open Food Facts, a free database kept by volunteers. Only the barcode number is sent.
enum FoodFacts {
    /// The last digit checks the others, which catches misreads and typing mistakes.
    static func valid(_ code: String) -> Bool {
        let d = code.compactMap { $0.isASCII ? $0.wholeNumberValue : nil }
        guard d.count == code.count, [8, 12, 13].contains(d.count), d.contains(where: { $0 > 0 }) else { return false }
        return d.reversed().enumerated().reduce(0) { $0 + $1.element * ($1.offset % 2 == 0 ? 1 : 3) } % 10 == 0
    }

    static func product(_ code: String) async throws -> Product {
        #if DEBUG
        if CommandLine.arguments.contains("-fakeai") { return try parse(fake) }
        #endif
        // Without `quantity` the server leaves out `product_quantity` as well.
        let fields = "product_name,brands,quantity,product_quantity,product_quantity_unit,serving_quantity,serving_quantity_unit,nutriments"
        var request = URLRequest(url: URL(string: "https://world.openfoodfacts.org/api/v2/product/\(code).json?fields=\(fields)")!)
        request.timeoutInterval = 20
        request.setValue("Fitter/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) } catch is CancellationError { throw CancellationError() } catch { throw FoodFactsError.offline }
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: return try parse(data)
        case 404: throw FoodFactsError.unknown
        default: throw FoodFactsError.busy
        }
    }

    static func parse(_ data: Data) throws -> Product {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw FoodFactsError.busy }
        guard let p = root["product"] as? [String: Any] else { throw FoodFactsError.unknown }
        let n = p["nutriments"] as? [String: Any] ?? [:]
        // Volunteers type these in, so numbers sometimes arrive as text.
        func number(_ v: Any?, _ range: ClosedRange<Double>) -> Double? {
            let d = (v as? NSNumber)?.doubleValue ?? (v as? String).flatMap(Double.init)
            return d.flatMap { range.contains($0) ? $0 : nil }
        }
        func words(_ k: String) -> String { (p[k] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        let kj = number(n["energy-kj_100g"], 0...4000) ?? number(n["energy_100g"], 0...4000)
        // Pure fat is 900 kcal. More than that is a mistake.
        guard let kcal = number(n["energy-kcal_100g"], 0...950) ?? kj.map({ $0 / 4.184 }) else { throw FoodFactsError.noCalories }
        let brand = words("brands").split(separator: ",").first.map(String.init) ?? "", name = words("product_name")
        return Product(name: name.isEmpty ? (brand.isEmpty ? "Packaged food" : brand) : name, brand: brand,
                       unit: words("product_quantity_unit") == "ml" || words("serving_quantity_unit") == "ml" ? "ml" : "g", kcal: kcal,
                       protein: number(n["proteins_100g"], 0...100), carbs: number(n["carbohydrates_100g"], 0...100), fat: number(n["fat_100g"], 0...100),
                       pack: number(p["product_quantity"], 1...20000), serving: number(p["serving_quantity"], 1...2000))
    }

    #if DEBUG
    private static let fake = Data("""
    {"product":{"product_name":"Oat biscuits","brands":"Test Bakery","product_quantity":"250","product_quantity_unit":"g","serving_quantity":25,
    "nutriments":{"energy-kcal_100g":480,"proteins_100g":8,"carbohydrates_100g":60,"fat_100g":22}},"status":1}
    """.utf8)
    #endif
}
