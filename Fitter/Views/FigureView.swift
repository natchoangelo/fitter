import SwiftUI

/// Draws an exercise as a moving figure. Coloured limbs show where you should feel it.
struct FigureView: View {
    var exercise: Exercise
    var animated = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if animated && !reduceMotion {
                TimelineView(.animation) { timeline in
                    canvas(ghost: false, t: Self.phase(timeline.date.timeIntervalSinceReferenceDate))
                }
            } else {
                canvas(ghost: true, t: 1)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityLabel("\(exercise.name) demonstration")
    }

    /// 1.2 s each way with a short pause at both ends.
    static func phase(_ time: Double) -> Double {
        let p = time.truncatingRemainder(dividingBy: 3.2)
        func ease(_ x: Double) -> Double { x * x * (3 - 2 * x) }
        switch p {
        case ..<1.2: return ease(p / 1.2)
        case ..<1.6: return 1
        case ..<2.8: return 1 - ease((p - 1.6) / 1.2)
        default: return 0
        }
    }

    private func canvas(ghost: Bool, t: Double) -> some View {
        Canvas { ctx, size in
            let space = FigureSpace(size: size)
            space.floor(&ctx)
            if ghost {
                var faded = ctx
                faded.opacity = 0.22
                Skeleton(exercise, 0).draw(&faded, space, exercise)
            }
            Skeleton(exercise, t).draw(&ctx, space, exercise)
        }
    }
}

struct FigureSpace {
    var size: CGSize
    var scale: CGFloat { size.width / 2.3 }
    func point(_ p: CGPoint) -> CGPoint {
        CGPoint(x: size.width / 2 + p.x * scale, y: size.height - (p.y + 0.14) * scale)
    }
    func floor(_ ctx: inout GraphicsContext) {
        line(&ctx, [CGPoint(x: -1.1, y: -0.02), CGPoint(x: 1.1, y: -0.02)], 0.02, .secondary.opacity(0.35))
    }
    func line(_ ctx: inout GraphicsContext, _ pts: [CGPoint], _ width: CGFloat, _ color: Color) {
        var path = Path()
        path.addLines(pts.map(point))
        ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width * scale, lineCap: .round, lineJoin: .round))
    }
    func dot(_ ctx: inout GraphicsContext, _ p: CGPoint, _ r: CGFloat, _ color: Color) {
        let c = point(p), s = r * scale
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - s, y: c.y - s, width: s * 2, height: s * 2)), with: .color(color))
    }
}

struct Skeleton {
    static let upperArm = 0.29, forearm = 0.27, thigh = 0.44, shin = 0.42, torso = 0.52

    var hip, shoulder, head: CGPoint
    var nearElbow, nearHand, farElbow, farHand: CGPoint
    var nearKnee, nearFoot, farKnee, farFoot: CGPoint

    init(_ e: Exercise, _ t: Double) {
        func mix(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
        let a = e.from, b = e.to
        let angle = (a.torso + (b.torso - a.torso) * t) * .pi / 180
        self.init(hip: mix(a.hip, b.hip), angle: angle,
                  nearHand: mix(a.nearHand, b.nearHand), farHand: mix(a.farHand, b.farHand),
                  nearFoot: mix(a.nearFoot, b.nearFoot), farFoot: mix(a.farFoot, b.farFoot),
                  nearFixed: e.handsFixed, farFixed: e.handsFixed || e.farHandFixed)
    }

    init(hip: CGPoint, angle: Double, nearHand: CGPoint, farHand: CGPoint, nearFoot: CGPoint, farFoot: CGPoint,
         nearFixed: Bool, farFixed: Bool) {
        self.hip = hip
        let s = CGPoint(x: hip.x + sin(angle) * Self.torso, y: hip.y + cos(angle) * Self.torso)
        shoulder = s
        head = CGPoint(x: hip.x + sin(angle) * (Self.torso + 0.19), y: max(0.11, hip.y + cos(angle) * (Self.torso + 0.19)))
        let n = nearFixed ? nearHand : CGPoint(x: s.x + nearHand.x, y: s.y + nearHand.y)
        let f = farFixed ? farHand : CGPoint(x: s.x + farHand.x, y: s.y + farHand.y)
        (nearElbow, self.nearHand) = Self.joint(s, n, Self.upperArm, Self.forearm, -1)
        (farElbow, self.farHand) = Self.joint(s, f, Self.upperArm, Self.forearm, -1)
        (nearKnee, self.nearFoot) = Self.joint(hip, nearFoot, Self.thigh, Self.shin, 1)
        (farKnee, self.farFoot) = Self.joint(hip, farFoot, Self.thigh, Self.shin, 1)
    }

    /// Two-bone solver: finds the middle joint, and pulls the end in if it is out of reach.
    static func joint(_ a: CGPoint, _ end: CGPoint, _ l1: Double, _ l2: Double, _ side: Double) -> (CGPoint, CGPoint) {
        var dx = end.x - a.x, dy = end.y - a.y
        var d = max(hypot(dx, dy), 0.001)
        var c = end
        let reach = (l1 + l2) * 0.999
        if d > reach {
            dx *= reach / d; dy *= reach / d; d = reach
            c = CGPoint(x: a.x + dx, y: a.y + dy)
        }
        let along = (l1 * l1 - l2 * l2 + d * d) / (2 * d)
        let h = sqrt(max(0, l1 * l1 - along * along)) * side
        return (CGPoint(x: a.x + dx / d * along - dy / d * h, y: a.y + dy / d * along + dx / d * h), c)
    }

    func draw(_ ctx: inout GraphicsContext, _ s: FigureSpace, _ e: Exercise) {
        let gear = Color.secondary
        for prop in e.props {
            switch prop {
            case let .bench(x1, x2, y):
                s.line(&ctx, [CGPoint(x: x1 + 0.06, y: 0), CGPoint(x: x1 + 0.06, y: y)], 0.035, gear.opacity(0.4))
                s.line(&ctx, [CGPoint(x: x2 - 0.06, y: 0), CGPoint(x: x2 - 0.06, y: y)], 0.035, gear.opacity(0.4))
                s.line(&ctx, [CGPoint(x: x1, y: y), CGPoint(x: x2, y: y)], 0.075, gear.opacity(0.55))
            case let .backrest(x1, y1, x2, y2):
                s.line(&ctx, [CGPoint(x: x1, y: y1), CGPoint(x: x2, y: y2)], 0.075, gear.opacity(0.55))
            case let .cable(x, y), let .band(x, y):
                s.line(&ctx, [nearHand, CGPoint(x: x, y: y)], 0.02, gear)
                s.dot(&ctx, CGPoint(x: x, y: y), 0.04, gear)
            case .bandUnderFoot:
                s.line(&ctx, [nearHand, CGPoint(x: nearFoot.x + 0.06, y: 0.02)], 0.022, gear)
            case .dumbbells: break
            }
        }
        limbs(&ctx, s, e.parts)
        if e.props.contains(where: { if case .dumbbells = $0 { true } else { false } }) {
            s.dot(&ctx, nearHand, 0.085, .primary)
            s.dot(&ctx, nearHand, 0.035, Color(.systemBackground))
        }
    }

    func limbs(_ ctx: inout GraphicsContext, _ s: FigureSpace, _ parts: Set<Part>) {
        let skin = Color(.systemGray2), back = Color(.systemGray4), hot = Color.brand
        func c(_ p: Part) -> Color { parts.contains(p) ? hot : skin }
        func foot(_ knee: CGPoint, _ ankle: CGPoint) -> [CGPoint] {
            // Toes point 90° from the shin, on the side the body faces.
            let d = max(hypot(ankle.x - knee.x, ankle.y - knee.y), 0.001)
            let flat = ankle.y < 0.13 && ankle.y < knee.y - 0.1
            let dir = flat ? CGPoint(x: 1, y: -0.2) : CGPoint(x: -(ankle.y - knee.y) / d, y: (ankle.x - knee.x) / d)
            return [ankle, CGPoint(x: ankle.x + dir.x * 0.11, y: ankle.y + dir.y * 0.11)]
        }
        s.line(&ctx, [shoulder, farElbow, farHand], 0.085, back)
        s.line(&ctx, [hip, farKnee], 0.13, back)
        s.line(&ctx, [farKnee, farFoot], 0.10, back)
        s.line(&ctx, foot(farKnee, farFoot), 0.075, back)
        s.line(&ctx, [hip, shoulder], 0.19, c(.torso))
        s.dot(&ctx, head, 0.115, skin)
        s.line(&ctx, foot(nearKnee, nearFoot), 0.08, c(.shin))
        s.line(&ctx, [nearKnee, nearFoot], 0.105, c(.shin))
        s.line(&ctx, [hip, nearKnee], 0.14, c(.thigh))
        s.line(&ctx, [nearElbow, nearHand], 0.085, c(.forearm))
        s.line(&ctx, [shoulder, nearElbow], 0.10, c(.upperArm))
    }
}

/// Walking figure on a tilted treadmill.
struct WalkFigure: View {
    var incline: Double
    var moving = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: !moving || reduceMotion)) { timeline in
            Canvas { ctx, size in
                let s = FigureSpace(size: size)
                s.floor(&ctx)
                let slope = incline / 100 * 1.6 // drawn a little steeper so it reads
                func deck(_ x: Double) -> Double { 0.14 + (x + 0.8) * slope }
                let cycle = moving && !reduceMotion ? timeline.date.timeIntervalSinceReferenceDate / 1.1 : 0.1
                func foot(_ offset: Double) -> CGPoint {
                    let p = (cycle + offset).truncatingRemainder(dividingBy: 1)
                    if p < 0.6 { // on the belt, sliding back
                        let x = 0.30 - p
                        return CGPoint(x: x, y: deck(x) + 0.07)
                    }
                    let q = (p - 0.6) / 0.4 // swinging forward
                    let x = -0.30 + 0.60 * q
                    return CGPoint(x: x, y: deck(x) + 0.07 + 0.11 * sin(q * .pi))
                }
                let swing = sin(cycle * 2 * .pi)
                s.line(&ctx, [CGPoint(x: -0.8, y: 0), CGPoint(x: -0.8, y: deck(-0.8))], 0.04, .secondary.opacity(0.4))
                s.line(&ctx, [CGPoint(x: 0.75, y: 0), CGPoint(x: 0.75, y: deck(0.75))], 0.04, .secondary.opacity(0.4))
                s.line(&ctx, [CGPoint(x: -0.85, y: deck(-0.85)), CGPoint(x: 0.85, y: deck(0.85))], 0.08, .secondary.opacity(0.55))
                s.line(&ctx, [CGPoint(x: 0.78, y: deck(0.78)), CGPoint(x: 0.88, y: deck(0.78) + 1.0), CGPoint(x: 0.70, y: deck(0.78) + 1.04)], 0.045, .secondary.opacity(0.55))
                let hip = CGPoint(x: 0, y: deck(0) + 0.86)
                let lean = (4 + incline * 0.5) * .pi / 180
                Skeleton(hip: hip, angle: lean,
                         nearHand: CGPoint(x: 0.14 - 0.24 * swing, y: -0.42), farHand: CGPoint(x: 0.14 + 0.24 * swing, y: -0.42),
                         nearFoot: foot(0), farFoot: foot(0.5), nearFixed: false, farFixed: false)
                    .limbs(&ctx, s, [.thigh, .shin])
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityLabel("Incline walking demonstration")
    }
}
