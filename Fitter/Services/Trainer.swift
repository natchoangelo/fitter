import Foundation

/// The trainer's answer. Saved as it is, so keep old fields readable.
struct Advice: Codable {
    struct Point: Codable, Identifiable {
        var area: Focus
        var seen: String
        var how: String
        var id: String { area.rawValue }
    }
    /// False when the photos don't show enough, with the reason in `problem`.
    var usable: Bool
    var problem: String
    var summary: String
    var strengths: [String]
    var body_fat_low: Double
    var body_fat_high: Double
    /// Most important first.
    var focus: [Point]

    /// The muscle groups that get an extra set.
    var muscles: [Focus] { Array(focus.map(\.area).filter { $0 != .fat }.prefix(Plan.maxFocus)) }
    var bodyFat: ClosedRange<Double>? { body_fat_low >= 3 && body_fat_high <= 65 && body_fat_low <= body_fat_high ? body_fat_low...body_fat_high : nil }
}

/// Body photos and measurements → what to work on more.
enum Trainer {
    static let maxPhotos = 4
    static let minAge = 18

    struct Photo {
        var date: Date
        var jpeg: Data
    }

    private static let rules = """
    You are a fitness trainer inside a training app. The person asked for your honest view of their own progress photos. \
    They are a beginner who wants to get lean and trains 20 to 40 minutes a day in a small gym or at home. The app's plan \
    is full-body strength, incline walks and, if they go to them, F45 group classes, 6 days a week. Say what they should work on more, from the photos and \
    the numbers together.

    Look at proportions, where fat sits, which muscle groups are less developed than the others, left and right, and \
    posture. Say only what you can really see. Light, pose, pump and camera angle fool the eye, and clothes hide a lot, so \
    say so when it matters and don't guess about parts that aren't shown. When numbers and photos disagree, trust the \
    numbers. With photos from different dates, say what changed.

    "focus": 1 to 3 areas, most important first, each area once. "seen" is the evidence in one short sentence. "how" is \
    one practical tip in one short sentence. Use "fat" when losing fat matters more than any muscle, and remember that \
    nobody can choose where fat goes first. Never use "fat" for someone who is already lean or underweight.
    "strengths": 1 or 2 true things that are good already, a few words each.
    "summary": two short sentences, the big picture.
    "body_fat_low" and "body_fat_high": your honest range in percent, usually 4 or 5 points wide. Use 0 for both if you can't tell.
    "usable": false if the photos don't show enough of a body to judge, or the person may be under 18. Then say why and \
    what photo would help in "problem", and return empty lists. Otherwise leave "problem" empty.

    Tone: a good trainer, direct and kind. Talk about training, never about attractiveness. No shaming, no flattery, no \
    extreme diets. You don't diagnose: if something looks like a health matter, say in the summary that a doctor should \
    look at it. Plain words, no jargon, no markdown.
    """

    static func body(photos: [Photo], facts: String) -> [String: Any] {
        let text: [String: Any] = ["type": "string"], number: [String: Any] = ["type": "number"]
        let point: [String: Any] = [
            "type": "object", "additionalProperties": false, "required": ["area", "seen", "how"],
            "properties": ["area": ["type": "string", "enum": Focus.allCases.map(\.rawValue)], "seen": text, "how": text] as [String: Any],
        ]
        var content: [[String: Any]] = []
        for (i, p) in photos.sorted(by: { $0.date < $1.date }).enumerated() {
            content.append(["type": "text", "text": "Photo \(i + 1), \(p.date.formatted(.iso8601.year().month().day()))"])
            content.append(FoodAI.image(p.jpeg))
        }
        content.append(["type": "text", "text": facts])
        return FoodAI.request([["role": "user", "content": content]], fields: [
            "usable": ["type": "boolean"], "problem": text, "summary": text, "strengths": ["type": "array", "items": text],
            "body_fat_low": number, "body_fat_high": number, "focus": ["type": "array", "items": point],
        ], system: rules, effort: "medium")
    }

    static func parse(_ data: Data) throws -> Advice {
        var a: Advice = try FoodAI.decode(data)
        var seen = Set<Focus>()
        a.focus = Array(a.focus.filter { seen.insert($0.area).inserted }.prefix(3))
        if a.usable, a.focus.isEmpty { throw FoodAIError.unreadable }
        return a
    }

    static func review(photos: [Photo], facts: String) async throws -> Advice {
        try parse(await FoodAI.send(JSONSerialization.data(withJSONObject: body(photos: photos, facts: facts)), for: .trainer))
    }

    /// The numbers that go along with the photos. Nothing that names the person.
    static func facts(_ c: Coach, last: TrainerReview? = nil) -> String {
        let p = c.profile
        var lines = [
            "\(p.sex.label), \(Engine.age(born: p.born, on: c.now)) years, \(p.heightCm.short) cm",
            "Trend weight \(c.kg.one) kg, change since the start \((-c.lost).signed) kg",
        ]
        for s in Site.allCases {
            if let v = c.latest[s.key] { lines.append("\(s == .arm ? "Flexed arm" : s.name) \(v.short) cm" + (s == .waist ? ", goal under \(c.waistGoal.short) cm" : "")) }
        }
        if let f = c.bodyFat { lines.append("Body fat from the tape measure, US Navy method: \(f.one)%") }
        let month = c.workouts.filter { $0.date > c.now.addingTimeInterval(-28 * 86400) }
        let walks = month.filter { $0.planID == Plan.walkID }.count
        let classes = month.filter { $0.planID == Plan.f45ID }.count
        lines.append("Normal week: \(c.profile.f45 ? "2 strength sessions, 2 F45 classes, 2 walk days" : "3 strength sessions, 3 walk days")")
        lines.append("Last 4 weeks: \(month.count - walks - classes) strength sessions, \(classes) F45 classes, \(walks) walks")
        for e in Exercise.all { if let best = c.best(e.id) { lines.append("\(e.name): estimated one-rep max \(best.whole) kg") } }
        if let last, let a = last.advice { lines.append("Your last review, \(last.date.formatted(.iso8601.year().month().day())), said to work on: \(a.focus.map(\.area.rawValue).joined(separator: ", "))") }
        return lines.joined(separator: "\n")
    }
}
