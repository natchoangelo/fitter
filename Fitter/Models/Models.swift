import Foundation
import SwiftData

// Every property has a default and nothing is marked unique,
// so these models can be switched to iCloud sync without a migration.

@Model final class Profile {
    var created: Date = Date()
    var born: Date = Date()
    var sexRaw: String = Sex.male.rawValue
    var heightCm: Double = 175
    var startKg: Double = 80
    var activityRaw: Double = Activity.light.rawValue
    var paceRaw: Double = Pace.steady.rawValue
    /// Monday of the week that `weekPlan` belongs to.
    var weekStart: Date?
    /// Seven plan ids after a swap, empty for rest.
    var weekPlan: [String] = []
    /// Goes to F45 classes. True by default for data from before this was a question.
    var f45: Bool = true
    /// The first body check has been shown.
    var checkupOffered: Bool = false

    init(born: Date, sex: Sex, heightCm: Double, startKg: Double, activity: Activity, pace: Pace) {
        self.born = born
        sexRaw = sex.rawValue
        self.heightCm = heightCm
        self.startKg = startKg
        activityRaw = activity.rawValue
        paceRaw = pace.rawValue
    }

    var sex: Sex { Sex(rawValue: sexRaw) ?? .male }
    var activity: Activity { Activity(rawValue: activityRaw) ?? .light }
    /// The pace as calories: how much more to burn than eat in a week.
    var weekDeficit: Double {
        get { paceRaw * Engine.kcalPerKg }
        set { paceRaw = min(max(newValue, Engine.weekDeficits.lowerBound), Engine.weekDeficits.upperBound) / Engine.kcalPerKg }
    }
    var pace: Pace { Pace(rawValue: paceRaw) ?? .steady }
}

@Model final class WeighIn {
    var date: Date = Date()
    var kg: Double = 0
    var fromHealth: Bool = false
    init(date: Date, kg: Double, fromHealth: Bool = false) {
        self.date = date
        self.kg = kg
        self.fromHealth = fromHealth
    }
}

@Model final class FoodEntry {
    var date: Date = Date()
    var name: String = ""
    var kcal: Double = 0
    var protein: Double = 0
    var carbs: Double = 0
    var fat: Double = 0
    /// See `Hunger`. Nil until asked.
    var hunger: Int?
    @Attribute(.externalStorage) var photo: Data?
    init(date: Date = .now, name: String, kcal: Double, protein: Double, carbs: Double = 0, fat: Double = 0, photo: Data? = nil) {
        self.date = date
        self.name = name
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.photo = photo
    }
}

@Model final class BodyShot {
    var date: Date = Date()
    /// For a video this is its first frame.
    @Attribute(.externalStorage) var image: Data?
    @Attribute(.externalStorage) var video: Data?
    /// Chosen as the day's primary photo. Without a choice it's the first photo of the day.
    var primary: Bool = false
    init(date: Date = .now, image: Data?, video: Data? = nil) {
        self.date = date
        self.image = image
        self.video = video
    }
}

@Model final class Measurement {
    var date: Date = Date()
    var waist: Double?
    var neck: Double?
    var chest: Double?
    var shoulders: Double?
    var arm: Double?
    var thigh: Double?
    var hips: Double?
    var forearm: Double?
    var wrist: Double?
    var calf: Double?
    init(date: Date = .now) { self.date = date }
}

@Model final class WorkoutLog {
    var date: Date = Date()
    var planID: String = ""
    var seconds: Double = 0
    var kcal: Double = 0
    var sets: [SetLog] = []
    init(date: Date = .now, planID: String, seconds: Double, kcal: Double = 0, sets: [SetLog] = []) {
        self.date = date
        self.planID = planID
        self.seconds = seconds
        self.kcal = kcal
        self.sets = sets
    }
}

/// What the AI trainer said about your photos.
@Model final class TrainerReview {
    var date: Date = Date()
    var data: Data = Data()
    /// Its muscle groups get an extra set in the plan.
    var inPlan: Bool = false
    init(date: Date = .now, advice: Advice) {
        self.date = date
        data = (try? JSONEncoder().encode(advice)) ?? Data()
    }
    var advice: Advice? { try? JSONDecoder().decode(Advice.self, from: data) }
}

/// An AI forecast, kept so it can be checked against what really happened.
@Model final class ForecastLog {
    var date: Date = Date()
    /// Trend weight on that day.
    var kg: Double = 0
    var data: Data = Data()
    init(date: Date = .now, kg: Double, forecast: Forecast) {
        self.date = date
        self.kg = kg
        data = (try? JSONEncoder().encode(forecast)) ?? Data()
    }
    var forecast: Forecast? { try? JSONDecoder().decode(Forecast.self, from: data) }
}

/// One line of the chat with the coach, as you see it.
@Model final class ChatLine {
    var date: Date = Date()
    var mine: Bool = false
    var text: String = ""
    @Attribute(.externalStorage) var pictures: Data?
    /// Filled in when this is something the coach did, with `text` as its title.
    var symbol: String = ""
    var detail: String = ""
    var undone: Bool = false
    init(date: Date, mine: Bool, text: String, photos: [Data] = [], symbol: String = "", detail: String = "") {
        self.date = date
        self.mine = mine
        self.text = text
        pictures = photos.isEmpty ? nil : try? PropertyListEncoder().encode(photos)
        self.symbol = symbol
        self.detail = detail
    }
    var photos: [Data] { pictures.flatMap { try? PropertyListDecoder().decode([Data].self, from: $0) } ?? [] }
}

/// A lasting fact about you that the coach wrote down.
@Model final class CoachNote {
    var date: Date = Date()
    var text: String = ""
    init(date: Date = .now, text: String) {
        self.date = date
        self.text = text
    }
}

enum Store {
    static let schema = Schema([Profile.self, WeighIn.self, FoodEntry.self, BodyShot.self, Measurement.self, WorkoutLog.self, TrainerReview.self, ForecastLog.self, ChatLine.self, CoachNote.self])

    /// Change to `.automatic` once the iCloud capability is added (see README).
    static let cloud: ModelConfiguration.CloudKitDatabase = .none

    static func container(inMemory: Bool) throws -> ModelContainer {
        #if DEBUG
        // UI tests keep their own throwaway database: -store <name>
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "-store"), i + 1 < args.count {
            let url = URL.temporaryDirectory.appending(path: "\(args[i + 1]).store")
            return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
        }
        #endif
        return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: cloud))
    }
}
