import CoreGraphics
import Foundation

/// A body position seen from the side. Units are metres, floor at y = 0, facing right.
/// Knees and elbows are solved from these points, so limbs keep their length as they move.
struct Pose {
    var hip: CGPoint
    /// Degrees from upright. Positive leans forward.
    var torso: Double
    var nearHand: CGPoint
    var farHand: CGPoint
    var nearFoot: CGPoint
    var farFoot: CGPoint

    init(_ hx: Double, _ hy: Double, torso: Double, hand: (Double, Double), farHand: (Double, Double)? = nil,
         foot: (Double, Double), farFoot: (Double, Double)? = nil) {
        hip = CGPoint(x: hx, y: hy)
        self.torso = torso
        nearHand = CGPoint(x: hand.0, y: hand.1)
        let fh = farHand ?? (hand.0 + 0.04, hand.1)
        self.farHand = CGPoint(x: fh.0, y: fh.1)
        nearFoot = CGPoint(x: foot.0, y: foot.1)
        let ff = farFoot ?? (foot.0 + 0.07, foot.1)
        self.farFoot = CGPoint(x: ff.0, y: ff.1)
    }
}

enum Prop {
    case dumbbells
    case bench(Double, Double, Double)
    case backrest(Double, Double, Double, Double)
    case cable(Double, Double)
    case band(Double, Double)
    case bandUnderFoot
}

enum Part { case torso, upperArm, forearm, thigh, shin }

struct Exercise: Identifiable {
    var id: String
    var name: String
    var works: String
    var sets = 3
    var reps: ClosedRange<Int>
    /// Held for seconds instead of counted.
    var hold = false
    /// Reps are done on each side before the set is finished.
    var eachSide = false
    /// Starting weight. Nil means no weight to log.
    var startKg: Double?
    var step: Double = 2
    var cues: [String]
    var easier: String
    /// The next step for exercises without a weight to add.
    var harder: String?
    /// You lift yourself too, so a heavier dumbbell is a small change.
    var liftsBody = false
    var from: Pose
    var to: Pose
    /// Hands stay at a fixed spot (true) or move with the shoulders (false).
    var handsFixed = false
    var farHandFixed = false
    var props: [Prop] = []
    var parts: Set<Part>

    var target: String { "\(reps.lowerBound)–\(reps.upperBound) " + (hold ? "sec" : eachSide ? "each side" : "reps") }
    var videoURL: URL {
        var c = URLComponents(string: "https://www.youtube.com/results")!
        c.queryItems = [URLQueryItem(name: "search_query", value: "\(name) proper form beginner")]
        return c.url!
    }

    static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    static let all: [Exercise] = [
        Exercise(id: "goblet", name: "Goblet squat", works: "Thighs, glutes", reps: 8...12, startKg: 8,
                 cues: ["Hold one dumbbell at your chest", "Sit down between your knees", "Push the floor away"],
                 easier: "Sit onto a bench and stand up again.", liftsBody: true,
                 from: Pose(0, 0.90, torso: 3, hand: (0.17, -0.20), foot: (0, 0.05)),
                 to: Pose(-0.28, 0.47, torso: 32, hand: (0.22, -0.16), foot: (0, 0.05)),
                 props: [.dumbbells], parts: [.thigh]),
        Exercise(id: "squat", name: "Bodyweight squat", works: "Thighs, glutes", reps: 10...15,
                 cues: ["Feet shoulder-width apart", "Reach forward for balance", "Heels stay on the floor"],
                 easier: "Sit onto a chair and stand up again.",
                 harder: "Now hold a full water bottle or a dumbbell at your chest.",
                 from: Pose(0, 0.90, torso: 3, hand: (0.42, -0.25), foot: (0, 0.05)),
                 to: Pose(-0.28, 0.47, torso: 34, hand: (0.52, 0.05), foot: (0, 0.05)), parts: [.thigh]),
        Exercise(id: "bench", name: "Dumbbell bench press", works: "Chest, triceps", reps: 8...12, startKg: 8,
                 cues: ["Feet flat, shoulder blades back", "Lower to chest height", "Press up, don't lock hard"],
                 easier: "Use lighter dumbbells or press from the floor.",
                 from: Pose(0.15, 0.50, torso: -90, hand: (0.02, 0.54), foot: (0.62, 0.05)),
                 to: Pose(0.15, 0.50, torso: -90, hand: (0.24, 0.11), foot: (0.62, 0.05)),
                 props: [.bench(-0.66, 0.24, 0.41), .dumbbells], parts: [.upperArm]),
        Exercise(id: "row1", name: "One-arm dumbbell row", works: "Back, biceps", reps: 8...12, eachSide: true, startKg: 10,
                 cues: ["One hand on the bench", "Flat back, like a table", "Pull your elbow to your hip"],
                 easier: "Use a lighter dumbbell and pause at the top.",
                 from: Pose(-0.25, 0.82, torso: 75, hand: (0, -0.54), farHand: (0.38, 0.46), foot: (-0.22, 0.05), farFoot: (-0.38, 0.05)),
                 to: Pose(-0.25, 0.82, torso: 75, hand: (-0.24, -0.13), farHand: (0.38, 0.46), foot: (-0.22, 0.05), farFoot: (-0.38, 0.05)),
                 farHandFixed: true, props: [.bench(0.22, 0.95, 0.42), .dumbbells], parts: [.torso]),
        Exercise(id: "plank", name: "Forearm plank", works: "Core", reps: 20...45, hold: true,
                 cues: ["Elbows under shoulders", "Squeeze your glutes", "Keep breathing"],
                 easier: "Drop your knees to the floor.",
                 harder: "Now lift one foot, and switch halfway.",
                 from: Pose(-0.05, 0.285, torso: 86, hand: (0.27, -0.27), foot: (-0.88, 0.12), farFoot: (-0.87, 0.12)),
                 to: Pose(-0.05, 0.31, torso: 87, hand: (0.27, -0.28), foot: (-0.88, 0.12), farFoot: (-0.87, 0.12)), parts: [.torso]),
        Exercise(id: "rdl", name: "Romanian deadlift", works: "Hamstrings, glutes", reps: 8...12, startKg: 10,
                 cues: ["Soft knees, then freeze them", "Push your hips back", "Weights slide down your legs"],
                 easier: "Practise without weight, hips touching a wall behind you.", liftsBody: true,
                 from: Pose(0, 0.90, torso: 2, hand: (0.08, -0.53), foot: (0, 0.05)),
                 to: Pose(-0.25, 0.82, torso: 68, hand: (-0.05, -0.54), foot: (0, 0.05)),
                 props: [.dumbbells], parts: [.thigh]),
        Exercise(id: "pulldown", name: "Lat pulldown", works: "Back, biceps", reps: 8...12, startKg: 25, step: 5,
                 cues: ["Chest up, lean back slightly", "Elbows down to your ribs", "Let the bar rise slowly"],
                 easier: "Use less weight and count three seconds up.",
                 from: Pose(-0.1, 0.50, torso: 0, hand: (0.14, 0.53), foot: (0.32, 0.05)),
                 to: Pose(-0.1, 0.50, torso: -10, hand: (0.22, 0.04), foot: (0.32, 0.05)),
                 props: [.bench(-0.32, 0.1, 0.41), .cable(0.12, 2.04)], parts: [.torso]),
        Exercise(id: "press", name: "Seated shoulder press", works: "Shoulders, triceps", reps: 8...12, startKg: 6,
                 cues: ["Back against the bench", "Press up, slightly forward", "Lower to ear height"],
                 easier: "Press one arm at a time.",
                 from: Pose(-0.1, 0.50, torso: -4, hand: (0.15, 0.12), foot: (0.34, 0.05)),
                 to: Pose(-0.1, 0.50, torso: -4, hand: (0.05, 0.54), foot: (0.34, 0.05)),
                 props: [.bench(-0.3, 0.12, 0.41), .backrest(-0.24, 0.45, -0.30, 1.05), .dumbbells], parts: [.upperArm]),
        Exercise(id: "deadbug", name: "Dead bug", works: "Core", reps: 8...12, eachSide: true,
                 cues: ["Press your lower back down", "Opposite arm and leg move", "Go slowly, breathe out"],
                 easier: "Move only your legs.",
                 harder: "Now pause for 2 seconds at the bottom.",
                 from: Pose(0.1, 0.11, torso: -90, hand: (0, 0.54), foot: (0.52, 0.55)),
                 to: Pose(0.1, 0.11, torso: -90, hand: (-0.50, 0.14), farHand: (0.04, 0.54), foot: (0.52, 0.55), farFoot: (0.93, 0.18)),
                 parts: [.torso]),
        Exercise(id: "lunge", name: "Reverse lunge", works: "Thighs, glutes, balance", reps: 8...10, eachSide: true, startKg: 4,
                 cues: ["Step back, not forward", "Front heel stays down", "Finish one leg, then switch"],
                 easier: "Hold a wall and go half as deep.", liftsBody: true,
                 from: Pose(0.12, 0.90, torso: 3, hand: (0.04, -0.54), foot: (0.16, 0.05), farFoot: (0.10, 0.05)),
                 to: Pose(-0.06, 0.53, torso: 6, hand: (0.04, -0.54), foot: (0.22, 0.05), farFoot: (-0.50, 0.10)),
                 props: [.dumbbells], parts: [.thigh]),
        Exercise(id: "incline", name: "Incline dumbbell press", works: "Upper chest, shoulders", reps: 8...12, startKg: 6,
                 cues: ["Bench at 30 to 45 degrees", "Wrists above elbows", "Press straight up"],
                 easier: "Lower the bench angle.",
                 from: Pose(0.1, 0.49, torso: -48, hand: (0.05, 0.54), foot: (0.56, 0.05)),
                 to: Pose(0.1, 0.49, torso: -48, hand: (0.24, 0.12), foot: (0.56, 0.05)),
                 props: [.bench(-0.12, 0.28, 0.40), .backrest(-0.06, 0.42, -0.55, 0.86), .dumbbells], parts: [.upperArm]),
        Exercise(id: "seatedrow", name: "Seated cable row", works: "Back, biceps", reps: 8...12, startKg: 20, step: 5,
                 cues: ["Sit tall, don't rock", "Pull to your belly button", "Squeeze your shoulder blades"],
                 easier: "Use less weight and pause at your belly.",
                 from: Pose(-0.4, 0.50, torso: 8, hand: (0.50, -0.18), foot: (0.38, 0.26)),
                 to: Pose(-0.4, 0.50, torso: -3, hand: (0.15, -0.28), foot: (0.38, 0.26)),
                 props: [.bench(-0.62, -0.18, 0.41), .backrest(0.47, 0.04, 0.55, 0.46), .cable(1.0, 0.72)], parts: [.torso]),
        Exercise(id: "curl", name: "Dumbbell curl", works: "Biceps", sets: 2, reps: 10...15, startKg: 6,
                 cues: ["Elbows stay by your sides", "Curl without swinging", "Lower slowly"],
                 easier: "Curl one arm at a time.",
                 from: Pose(0, 0.90, torso: 0, hand: (0.07, -0.53), foot: (0, 0.05)),
                 to: Pose(0, 0.90, torso: 0, hand: (0.19, -0.11), foot: (0, 0.05)),
                 props: [.dumbbells], parts: [.upperArm]),
        Exercise(id: "pushup", name: "Incline push-up", works: "Chest, triceps, core", reps: 6...12,
                 cues: ["Hands on a sturdy table or sofa", "Body in one straight line", "Chest to the edge, then push"],
                 easier: "Use something higher, like a kitchen counter or wall.",
                 harder: "Now put your hands on something lower.",
                 from: Pose(-0.095, 0.607, torso: 49.6, hand: (0.5, 0.45), foot: (-0.75, 0.11), farFoot: (-0.74, 0.11)),
                 to: Pose(0.039, 0.393, torso: 66.5, hand: (0.5, 0.45), foot: (-0.75, 0.11), farFoot: (-0.74, 0.11)),
                 handsFixed: true, props: [.bench(0.42, 1.0, 0.41)], parts: [.upperArm]),
        Exercise(id: "bridge", name: "Glute bridge", works: "Glutes, hamstrings", reps: 10...15,
                 cues: ["Heels close to your hips", "Lift until your body is straight", "Squeeze for one second"],
                 easier: "Lift only halfway.",
                 harder: "Now do it on one leg.",
                 from: Pose(0.05, 0.11, torso: -90, hand: (0.09, 0.05), foot: (0.45, 0.05)),
                 to: Pose(0.013, 0.346, torso: -117, hand: (0.09, 0.05), foot: (0.45, 0.05)),
                 handsFixed: true, parts: [.thigh]),
        Exercise(id: "bandrow", name: "Band row", works: "Back, biceps", reps: 12...15,
                 cues: ["Fix the band in a closed door", "Pull elbows back", "Squeeze your shoulder blades"],
                 easier: "Stand closer to the door.",
                 harder: "Now stand further from the door, or use a stronger band.",
                 from: Pose(-0.2, 0.88, torso: -2, hand: (0.53, -0.10), foot: (-0.15, 0.05)),
                 to: Pose(-0.2, 0.88, torso: -5, hand: (0.15, -0.26), foot: (-0.15, 0.05)),
                 props: [.band(1.02, 1.15)], parts: [.torso]),
        Exercise(id: "bandpull", name: "Band pulldown", works: "Back, biceps", reps: 12...15,
                 cues: ["Fix the band at the top of a door", "Elbows down to your ribs", "Let it rise slowly"],
                 easier: "Use a lighter band.",
                 harder: "Now use a stronger band.",
                 from: Pose(-0.2, 0.88, torso: 6, hand: (0.36, 0.40), foot: (-0.15, 0.05)),
                 to: Pose(-0.2, 0.88, torso: 0, hand: (0.22, -0.06), foot: (-0.15, 0.05)),
                 props: [.band(0.75, 2.04)], parts: [.torso]),
        Exercise(id: "bandpress", name: "Band shoulder press", works: "Shoulders, triceps", reps: 10...15,
                 cues: ["Stand on the band", "Squeeze your glutes", "Press up, slightly forward"],
                 easier: "Press one arm at a time.",
                 harder: "Now use a stronger band, or stand wider on it.",
                 from: Pose(0, 0.90, torso: 0, hand: (0.15, 0.06), foot: (0, 0.05)),
                 to: Pose(0, 0.90, torso: 0, hand: (0.06, 0.53), foot: (0, 0.05)),
                 props: [.bandUnderFoot], parts: [.upperArm]),
        Exercise(id: "bandcurl", name: "Band curl", works: "Biceps", sets: 2, reps: 12...15,
                 cues: ["Stand on the band", "Elbows stay by your sides", "Lower slowly"],
                 easier: "Stand on the band with one foot.",
                 harder: "Now use a stronger band, or stand wider on it.",
                 from: Pose(0, 0.90, torso: 0, hand: (0.09, -0.52), foot: (0, 0.05)),
                 to: Pose(0, 0.90, torso: 0, hand: (0.19, -0.11), foot: (0, 0.05)),
                 props: [.bandUnderFoot], parts: [.upperArm]),
    ]
}

/// What the trainer can tell you to work on. Each muscle group has gym and home exercises in the plan.
enum Focus: String, Codable, CaseIterable, Identifiable {
    case chest, back, shoulders, arms, core, legs, glutes, fat
    var id: String { rawValue }
    var name: String {
        switch self {
        case .glutes: "Glutes and hamstrings"
        case .legs: "Thighs"
        case .fat: "Losing fat"
        default: rawValue.capitalized
        }
    }
    var exercises: Set<String> {
        switch self {
        case .chest: ["bench", "incline", "pushup"]
        case .back: ["row1", "pulldown", "seatedrow", "bandrow", "bandpull"]
        case .shoulders: ["press", "bandpress"]
        case .arms: ["curl", "bandcurl"]
        case .core: ["plank", "deadbug"]
        case .legs: ["goblet", "squat", "lunge"]
        case .glutes: ["rdl", "bridge"]
        case .fat: []
        }
    }
}

struct StrengthDay: Identifiable {
    var id: String
    var name: String
    var gym: [String]
    var home: [String]
}

struct WalkLevel {
    var kmh: Double
    var incline: Double
    var minutes: Double
}

enum Plan {
    static let strength = [
        StrengthDay(id: "A", name: "Strength A", gym: ["goblet", "bench", "row1", "plank"], home: ["squat", "pushup", "bandrow", "plank"]),
        StrengthDay(id: "B", name: "Strength B", gym: ["rdl", "pulldown", "press", "deadbug"], home: ["bridge", "bandpull", "bandpress", "deadbug"]),
        StrengthDay(id: "C", name: "Strength C", gym: ["lunge", "incline", "seatedrow", "curl"], home: ["lunge", "pushup", "bandrow", "bandcurl"]),
    ]
    static let walkID = "walk"
    static let f45ID = "f45"
    /// A class with warm-up and cool-down.
    static let f45Minutes = 45.0
    /// Short walks on a walk day, instead of one long one.
    static let walksADay = 2

    /// Two muscle groups at most, so sessions stay short.
    static let maxFocus = 2

    /// A day's exercises, with one extra set for what the trainer said to work on.
    static func exercises(_ day: StrengthDay, home: Bool, focus: [Focus] = []) -> [Exercise] {
        let more = focus.filter { $0 != .fat }.prefix(maxFocus).reduce(into: Set<String>()) { $0.formUnion($1.exercises) }
        return (home ? day.home : day.gym).compactMap { Exercise.byID[$0] }.map { e in
            var e = e
            if more.contains(e.id) { e.sets += 1 }
            return e
        }
    }

    /// Monday first.
    static func week(f45: Bool) -> [String?] { f45 ? ["A", walkID, f45ID, walkID, f45ID, "B", nil] : ["A", walkID, "B", walkID, "C", walkID, nil] }

    static func name(_ id: String) -> String {
        id == walkID ? "Incline walk" : id == f45ID ? "F45" : strength.first { $0.id == id }?.name ?? "Workout"
    }

    static func symbol(_ id: String) -> String {
        id == walkID ? "figure.walk.treadmill" : id == f45ID ? "figure.highintensity.intervaltraining" : "dumbbell.fill"
    }
    /// In the middle of a sentence.
    static func noun(_ id: String?) -> String { id == walkID ? "walk" : id == f45ID ? "F45 session" : "workout" }

    static let levels = [
        WalkLevel(kmh: 4.5, incline: 5, minutes: 20),
        WalkLevel(kmh: 4.8, incline: 7, minutes: 25),
        WalkLevel(kmh: 5.0, incline: 10, minutes: 25),
        WalkLevel(kmh: 5.2, incline: 12, minutes: 25),
    ]
    /// Moves up after every 6 walks. Twice a day, so they get steeper and not longer.
    static func level(walksDone: Int) -> Int { min(walksDone / 6, levels.count - 1) }

    /// 3 min warm-up, then about 40 s a set (70 s if each side) and 75 s rest.
    static func minutes(_ exercises: [Exercise]) -> Int {
        let seconds = exercises.reduce(0) { $0 + $1.sets * (($1.eachSide ? 70 : 40) + 75) }
        return Int((3 + Double(seconds) / 60).rounded())
    }
}
