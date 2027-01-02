import Foundation

/// How the Today tab talks to you.
enum Tone: String, CaseIterable, Identifiable {
    case off, firm, brutal
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

/// One line a day, picked from what you did or didn't do. It pushes you to train and log,
/// never to eat less than the target, and stops calling you fat once you aren't.
enum Motivation {
    enum Mood: CaseIterable { case lean, trained, over, late, fat }

    static func mood(_ c: Coach) -> Mood {
        let there = c.waist.map { $0 < c.waistGoal } ?? (Engine.bmi(kg: c.kg, cm: c.profile.heightCm) < Engine.healthyBMI)
        if there { return .lean }
        if !c.done(c.now).isEmpty { return .trained }
        if c.left < -100 { return .over }
        if c.plannedToday != nil, Calendar.current.component(.hour, from: c.now) >= 17 { return .late }
        return .fat
    }

    /// The same line all day. `skip` moves on to the next one.
    static func line(_ c: Coach, tone: Tone, skip: Int = 0) -> String? {
        let all = lines(mood(c), c, tone)
        guard !all.isEmpty else { return nil }
        return all[((Calendar.current.ordinality(of: .day, in: .era, for: c.now) ?? 0) + skip) % all.count]
    }

    static func lines(_ mood: Mood, _ c: Coach, _ tone: Tone) -> [String] {
        let plan = Plan.noun(c.plannedToday)
        let toGo = c.kgToWaistGoal.flatMap { $0 >= 1 ? $0.whole : nil }
        switch (tone, mood) {
        case (.off, _): return []
        case (.brutal, .fat):
            return ["You're still fat, loser. Go move.",
                    "Get your fat ass off the couch.",
                    "Still a fat bastard. Still your own damn fault. Fix it.",
                    "Move, you lazy sack of shit.",
                    "Your belly enters the room before you do. Do something, fatso.",
                    "Stop bullshitting yourself. You know exactly what to do.",
                    "Your belly called. It says you're doing nothing about it.",
                    "The couch has a dent shaped like you. Get up.",
                    "Nobody is coming to lose it for you.",
                    "Abs? Yes, somewhere under all that.",
                    "You didn't get fat in a day. You won't get lean on excuses."]
                + (toGo.map { ["About \($0) cm of belly still to go. It isn't leaving by itself."] } ?? ["You haven't measured your waist. Scared of the tape?"])
                + (c.lost >= 1 ? ["\(c.lost.one) kg gone. Cute. Keep going, fatty."] : [])
        case (.brutal, .late):
            return ["It's evening and no \(plan) yet. Pathetic. Shoes on.",
                    "No \(plan) yet? Lazy bastard. Shoes on, now.",
                    "Cut the crap and do the damn \(plan).",
                    "All day to do one \(plan) and you did fuck all.",
                    "Still no \(plan). Your excuses are in better shape than you.",
                    "\(c.plannedToday == Plan.f45ID ? 45 : 20) minutes. You've scrolled longer than that on the toilet.",
                    "Future you is fat and blames you. Go do the \(plan)."]
        case (.brutal, .over):
            return ["Over target. Did you chew, or just inhale it?",
                    "Over target, you greedy bastard. Back on plan tomorrow.",
                    "Holy shit, did you eat the plate too? Normal meals tomorrow.",
                    "That wasn't a meal, that was an event. Back on plan tomorrow, loser.",
                    "The fridge needs a break from you. Normal meals tomorrow, no starving."]
        case (.brutal, .trained):
            return ["You trained. Fine. Slightly less of a loser today.",
                    "Hell yes, fatso. Do it again tomorrow.",
                    "You moved your fat ass. About damn time.",
                    "Look at you, doing the bare minimum. Same again tomorrow.",
                    "Good. Your belly is nervous now.",
                    "One workout done. Don't frame it, repeat it."]
        case (.brutal, .lean):
            return ["Not fat any more. Annoying, I had more jokes.",
                    "Holy shit, you did it. Don't screw it up now.",
                    "You actually did it. Now don't get lazy.",
                    "Goal reached. Old you would be out of breath reading this."]
        case (.firm, .fat):
            return ["Not there yet. Today counts.", "Small steps, every day. Take one now.", "You don't need motivation. You need to start."]
                + (toGo.map { ["About \($0) cm of waist to go."] } ?? [])
        case (.firm, .late): return ["The day isn't over. Your \(plan) is waiting.", "20 minutes is enough. Start now."]
        case (.firm, .over): return ["Over today. Back on plan tomorrow.", "One day doesn't ruin a week. Two can."]
        case (.firm, .trained): return ["Done. That's how it works.", "Good work. Same again tomorrow."]
        case (.firm, .lean): return ["You made it. Now keep it.", "Goal reached. Stay strong."]
        }
    }
}
