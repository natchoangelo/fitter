import SwiftData
import SwiftUI

/// Where the tape goes, on a front view. Drawn in a 200 × 360 box.
struct TapeFigure: View {
    /// Nil shows the plain figure.
    var site: Site?
    /// Moves in on the tape instead of showing the whole body.
    var close = false

    /// Right half of the outline, measured from the middle.
    private static let half: [CGPoint] = [(8, 50), (9, 62), (30, 72), (37, 84), (34, 104), (29, 128), (28, 142), (33, 166), (34, 184), (30, 215), (23, 250), (23, 282), (14, 330), (22, 343), (6, 343), (6, 326), (7, 285), (6, 250), (2, 196)].map { CGPoint(x: $0.0, y: $0.1) }

    private static func band(_ s: Site) -> (x: Double, y: Double, half: Double) {
        switch s {
        case .neck: (0, 56, 10)
        case .shoulders: (0, 84, 54)
        case .chest: (0, 102, 36)
        case .waist: (0, 140, 30)
        case .hips: (0, 178, 36)
        case .arm: (47, 112, 10)
        case .forearm: (53, 152, 9)
        case .wrist: (57, 182, 7)
        case .thigh: (17, 212, 17)
        case .calf: (15, 280, 11)
        }
    }

    var body: some View {
        Canvas { ctx, size in
            let k = close ? size.height / 130 : min(size.width / 200, size.height / 360)
            let focus = close ? site.map(Self.band) : nil
            ctx.translateBy(x: size.width / 2, y: size.height / 2)
            ctx.scaleBy(x: k, y: k)
            ctx.translateBy(x: -(focus?.x ?? 0) * 0.6, y: -(focus?.y ?? 180))
            let skin = GraphicsContext.Shading.color(Color(.systemGray3))
            ctx.fill(Path(ellipseIn: CGRect(x: -16, y: 8, width: 32, height: 42)), with: skin)
            let points = Self.half + Self.half.reversed().map { CGPoint(x: -$0.x, y: $0.y) }
            var body = Path()
            func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
            body.move(to: middle(points.last!, points[0]))
            for (i, p) in points.enumerated() { body.addQuadCurve(to: middle(p, points[(i + 1) % points.count]), control: p) }
            ctx.fill(body, with: skin)
            for side in [-1.0, 1.0] {
                var upper = Path(), lower = Path()
                upper.move(to: CGPoint(x: side * 40, y: 86)); upper.addLine(to: CGPoint(x: side * 51, y: 136))
                lower.move(to: CGPoint(x: side * 51, y: 136)); lower.addLine(to: CGPoint(x: side * 58, y: 192))
                ctx.stroke(upper, with: skin, style: StrokeStyle(lineWidth: 18, lineCap: .round))
                ctx.stroke(lower, with: skin, style: StrokeStyle(lineWidth: 13, lineCap: .round))
            }
            if let site {
                let b = Self.band(site)
                let tape = Path(ellipseIn: CGRect(x: b.x - b.half, y: b.y - max(3, b.half * 0.16), width: b.half * 2, height: max(6, b.half * 0.32)))
                ctx.stroke(tape, with: .color(.brand), lineWidth: close ? 3.5 : 5)
            }
        }
        .aspectRatio(close ? nil : 200 / 360, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// Scale first, then the tape from neck to calf. Every step is saved right away.
struct CheckupView: View {
    var coach: Coach
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var measurements: [Measurement]
    @Query private var weighIns: [WeighIn]
    /// -1 is the start page, 0 the scale, then the tape, then the result.
    @State private var step = -1
    @State private var text = ""
    @FocusState private var typing: Bool

    private let sites = Site.tour
    private var site: Site? { sites.indices.contains(step - 1) ? sites[step - 1] : nil }
    private var range: ClosedRange<Double> { site?.range ?? 30...300 }
    private var number: Double? { try? Double(text, format: .number) }
    private var valid: Bool { number.map(range.contains) ?? false }
    private var finished: Bool { step > sites.count }

    var body: some View {
        NavigationStack {
            Group {
                if step < 0 { intro } else if finished { result } else { page }
            }
            .padding(20)
            .toolbar {
                if step >= 0, !finished {
                    ToolbarItem(placement: .cancellationAction) { Button("Back", systemImage: "chevron.left") { go(step - 1) } }
                    ToolbarItem(placement: .principal) { Text("\(step + 1) of \(sites.count + 1)").font(.headline).monospacedDigit() }
                    ToolbarItem(placement: .primaryAction) { Button("Stop") { dismiss() } }
                }
            }
        }
        .interactiveDismissDisabled(step >= 0 && !finished)
        .onAppear { coach.profile.checkupOffered = true }
    }

    private var intro: some View {
        VStack(spacing: 16) {
            TapeFigure(site: .waist)
            Text("Body check").font(.largeTitle.bold())
            Text("Your scale, a tape measure and 5 minutes. You get your body fat, and how many kilos are fat and how many aren't.").foregroundStyle(.secondary).multilineTextAlignment(.center)
            Text("Best in the morning, before breakfast. Tape snug, not tight.").font(.footnote).foregroundStyle(.secondary)
            big("Start") { go(0) }
            Button("Later") { dismiss() }.padding(.bottom, 4)
        }
    }

    private var page: some View {
        VStack(spacing: 12) {
            if let site { TapeFigure(site: site, close: true).frame(minHeight: 70, maxHeight: 260).clipShape(.rect(cornerRadius: 24)).id(site) } else {
                Image(systemName: "scalemass.fill").font(.system(size: 90)).foregroundStyle(.tint).frame(minHeight: 70, maxHeight: 260)
            }
            Text(site?.name ?? "Weight").font(.title.bold())
            Text(site?.tip ?? "After the toilet, before breakfast").foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                TextField(before ?? "0", text: $text)
                    .keyboardType(.decimalPad).multilineTextAlignment(.center).focused($typing).fixedSize()
                    .font(.system(size: 54, weight: .bold, design: .rounded)).monospacedDigit()
                    .accessibilityLabel(site?.name ?? "Weight")
                Text(site == nil ? "kg" : "cm").foregroundStyle(.secondary)
            }
            Text(!text.isEmpty && !valid ? "Should be between \(range.lowerBound.whole) and \(range.upperBound.whole)" : before.map { "Last time \($0)" } ?? " ").font(.footnote).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            HStack(spacing: 12) {
                Button { go(step + 1) } label: { Text("Skip").bold().frame(maxWidth: .infinity).padding(.vertical, 10) }.buttonStyle(.bordered)
                Button { save(); go(step + 1) } label: { Text("Next").bold().frame(maxWidth: .infinity).padding(.vertical, 10) }.buttonStyle(.borderedProminent).disabled(!valid)
            }
            .buttonBorderShape(.capsule)
        }
        .onAppear { typing = true }
        .sensoryFeedback(.selection, trigger: step)
    }

    private var before: String? { site.map { coach.latest[$0.key]?.short } ?? coach.weights.last?.value.one }

    private var result: some View {
        VStack(spacing: 16) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Your body").font(.largeTitle.bold()).padding(.top, 12)
                    if let c = coach.composition {
                        CompositionBar(point: c).card()
                        CompositionRows(coach: coach).card()
                    } else {
                        Text(coach.profile.sex == .male ? "Body fat needs your waist and neck." : "Body fat needs your waist, neck and hips.").foregroundStyle(.secondary)
                    }
                    Text("Next check in \(Coach.checkupDays) days. The direction matters more than the number.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            big("Done") { dismiss() }
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea().padding(-20))
    }

    private func big(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).bold().frame(maxWidth: .infinity).padding(.vertical, 10) }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
    }

    private func go(_ n: Int) {
        step = n
        text = ""
        if n >= 0, n <= sites.count { text = today(n).map(\.short) ?? ""; typing = true } else { typing = false }
    }

    private var todays: Measurement? { measurements.first { Calendar.current.isDateInToday($0.date) } }

    /// What you already entered today.
    private func today(_ n: Int) -> Double? { n == 0 ? coach.todayKg : todays?[keyPath: sites[n - 1].key] }

    private func save() {
        guard valid, let number else { return }
        if let site {
            let m = todays ?? { let new = Measurement(); context.insert(new); return new }()
            m[keyPath: site.key] = number
        } else if let w = weighIns.first(where: { Calendar.current.isDateInToday($0.date) }) { w.kg = number } else { context.insert(WeighIn(date: .now, kg: number)) }
        try? context.save()
    }
}

struct CompositionBar: View {
    var point: BodyPoint
    var change: Double?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(point.fat.one) %").font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit()
                Text("body fat").foregroundStyle(.secondary)
                Spacer()
                if let change, abs(change) >= 0.05 { Text("\(change.signed) pts").font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(change < 0 ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)) }
            }
            GeometryReader { g in
                HStack(spacing: 3) {
                    Capsule().fill(Color.food).frame(width: max(8, (g.size.width - 3) * point.fat / 100))
                    Capsule().fill(Color.brand)
                }
            }
            .frame(height: 14)
            HStack {
                key("Fat", point.fatKg, .food)
                Spacer()
                key("Everything else", point.leanKg, .brand)
            }
        }
        .accessibilityElement(children: .combine)
    }
    private func key(_ name: String, _ kg: Double, _ tint: Color) -> some View {
        HStack(spacing: 6) { Circle().fill(tint).frame(width: 9, height: 9); Text(name).foregroundStyle(.secondary); Text("\(kg.one) kg").bold().monospacedDigit() }.font(.footnote)
    }
}

/// What the tape says besides body fat.
struct CompositionRows: View {
    var coach: Coach
    var body: some View {
        let cm = coach.profile.heightCm, sex = coach.profile.sex
        VStack(spacing: 0) {
            if let c = coach.composition {
                let goal = Engine.leanGoal(sex), at = Engine.weight(leanKg: c.leanKg, fat: goal), index = Engine.leanIndex(leanKg: c.leanKg, cm: cm)
                row("Weight at \(goal.whole)% fat", "\(at.one) kg", Insight(title: "Weight at \(goal.whole)% fat", value: "\(at.one) kg",
                    summary: "If you lose only fat and keep all your muscle, this is where you'd look lean. Protein and strength training are what keep the muscle.",
                    steps: [("Weight without fat", "\(c.leanKg.one) kg"), ("÷ (100% − \(goal.whole)%)", "\(at.one) kg"), ("Fat to lose", "\(max(0, c.kg - at).one) kg")],
                    note: "As body fat is an estimate, this can be off by 3 or 4 kg."))
                Divider()
                row("Muscle index", index.one, Insight(title: "Muscle index", value: index.one,
                    summary: "Your weight without fat, for your height. The goal while getting lean: don't let it fall.",
                    steps: [("Weight without fat", "\(c.leanKg.one) kg"), ("÷ height²", "\(index.one) kg/m²"), ("Typical", sex == .male ? "18–20" : "14–17"), ("Well trained", sex == .male ? "21–23" : "17–19")],
                    note: "Also called FFMI. It includes bones, organs and water."))
            }
            if let waist = coach.waist, let hips = coach.latest[\.hips] {
                let r = waist / hips, limit = Engine.waistHipLimit(sex)
                Divider()
                row("Waist ÷ hips", r.two, Insight(title: "Waist ÷ hips", value: r.two,
                    summary: "Shows whether fat sits around your belly, the kind that's hardest on your heart.",
                    steps: [("Waist", "\(waist.short) cm"), ("÷ hips", "\(hips.short) cm"), ("Higher risk from", limit.two)]), ok: r < limit)
            }
            if let wrist = coach.latest[\.wrist] {
                let f = Engine.frame(sex: sex, cm: cm, wrist: wrist)
                Divider()
                row("Bone frame", f, Insight(title: "Bone frame", value: f,
                    summary: "Bones don't shrink. A larger frame carries a few kilos more at the same leanness, so don't copy someone else's goal weight.",
                    steps: [("Height", "\(cm.short) cm"), ("÷ wrist", "\(wrist.short) cm"), ("Ratio", (cm / wrist).one)]))
            }
        }
    }

    private func row(_ name: String, _ value: String, _ insight: Insight, ok: Bool? = nil) -> some View {
        HStack {
            Text(name)
            if ok == true { Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint).font(.footnote) }
            Spacer()
            Text(value).font(.system(.body, design: .rounded, weight: .semibold)).monospacedDigit()
        }
        .padding(.vertical, 11).accessibilityElement(children: .combine).explains(insight)
    }
}
