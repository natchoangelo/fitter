import Foundation

enum DayKind: String, CaseIterable, Identifiable {
    case strength, f45, walk, rest
    var id: String { rawValue }
    var name: String { rawValue.capitalized }
    init(_ plan: String?) { self = plan == nil ? .rest : plan == Plan.walkID ? .walk : plan == Plan.f45ID ? .f45 : .strength }
}

extension Coach {
    var normalWeek: [String?] { Plan.week(f45: profile.f45) }

    /// This week's plan, Monday first. Swaps last until Sunday, then the normal week is back.
    var weekPlan: [String?] {
        guard let s = profile.weekStart, Calendar.current.isDate(s, inSameDayAs: weekDays[0]), profile.weekPlan.count == 7 else { return normalWeek }
        return profile.weekPlan.map { $0.isEmpty ? nil : $0 }
    }

    /// Days you can still change.
    func open(_ i: Int) -> Bool { weekDays[i] >= today && done(weekDays[i]).isEmpty }

    /// Something is done, but today's second walk is still open. Any other workout can replace the walks.
    func halfway(_ day: Date) -> Bool {
        let logs = done(day)
        guard day == today, plannedToday == Plan.walkID, !logs.isEmpty else { return false }
        return logs.count < Plan.walksADay && logs.allSatisfy { $0.planID == Plan.walkID }
    }

    /// Makes day `i` a different kind of day by trading places with another open day,
    /// so the week keeps its strength sessions, F45 classes, walks and rest day. `with` is that other day.
    func swapped(_ i: Int, to kind: DayKind) -> (plan: [String?], with: Int?) {
        var w = weekPlan
        guard DayKind(w[i]) != kind else { return (w, nil) }
        let others = w.indices.filter { $0 != i && open($0) && DayKind(w[$0]) == kind }
        if let j = others.first(where: { $0 > i }) ?? others.first {
            w.swapAt(i, j)
            return (w, j)
        }
        switch kind {
        case .rest: w[i] = nil
        case .walk: w[i] = Plan.walkID
        case .f45: w[i] = Plan.f45ID
        case .strength:
            // Nothing left to trade: take the session you haven't done for longest.
            func last(_ id: String) -> Date { workouts.filter { $0.planID == id }.map(\.date).max() ?? .distantPast }
            let ids = Plan.strength.map(\.id), free = ids.filter { !w.contains($0) }
            w[i] = (free.isEmpty ? ids : free).min { last($0) < last($1) }
        }
        return (w, nil)
    }
}
