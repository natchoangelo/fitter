import AVKit
import Charts
import PhotosUI
import SwiftData
import SwiftUI

struct BodyView: View {
    var coach: Coach
    @Environment(\.modelContext) private var context
    @Query(sort: \BodyShot.date, order: .reverse) private var shots: [BodyShot]
    @State private var range = 30
    @State private var camera: CameraMode?
    @State private var pick: PhotosPickerItem?
    @State private var picking = false
    @State private var open: BodyShot?
    @State private var comparing = false
    @State private var measuring = false
    @State private var checking = false
    @State private var history = false
    @State private var training = false
    @Query(sort: \TrainerReview.date, order: .reverse) private var reviews: [TrainerReview]

    enum CameraMode: Int, Identifiable { case photo, video; var id: Int { rawValue } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    weightCard
                    composition
                    photos
                    trainer
                    measures
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Body")
            .fullScreenCover(item: $camera) { mode in CameraView(video: mode == .video) { add($0) }.ignoresSafeArea() }
            .photosPicker(isPresented: $picking, selection: $pick, matching: .any(of: [.images, .videos]))
            .onChange(of: pick) { _, new in Task { await load(new) } }
            .sheet(item: $open) { ShotView(shot: $0) }
            .sheet(isPresented: $comparing) { CompareView(shots: shots.filter { $0.image != nil }.reversed()) }
            .sheet(isPresented: $measuring) { MeasureSheet(coach: coach) }
            .sheet(isPresented: $checking) { CheckupView(coach: coach) }
            .sheet(isPresented: $training) { TrainerView(coach: coach) }
            .sheet(isPresented: $history) { WeightHistory() }
        }
    }

    // MARK: Weight

    private var weightCard: some View {
        let from = Calendar.current.date(byAdding: .day, value: -range, to: coach.today)!
        let raw = coach.weights.filter { $0.day >= from }, trend = coach.trend.filter { $0.day >= from }
        let values = (raw + trend).map(\.value)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Trend weight").font(.footnote).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(coach.kg.one) kg").font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit()
                        Text("\((-coach.lost).signed) kg").font(.subheadline.weight(.semibold)).foregroundStyle(coach.lost > 0 ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    }
                }
                .explains(coach.weightInsight)
                Spacer()
                Button("All weigh-ins", systemImage: "list.bullet") { history = true }.labelStyle(.iconOnly)
            }
            if raw.count > 1, let lo = values.min(), let hi = values.max() {
                Chart {
                    ForEach(raw, id: \.day) { PointMark(x: .value("Day", $0.day), y: .value("Scale", $0.value)).symbolSize(22).foregroundStyle(.secondary.opacity(0.45)) }
                    ForEach(trend, id: \.day) { LineMark(x: .value("Day", $0.day), y: .value("Trend", $0.value)).lineStyle(StrokeStyle(lineWidth: 3.5, lineCap: .round)).interpolationMethod(.monotone) }
                }
                .chartYScale(domain: (lo - 0.5)...(hi + 0.5))
                .chartYAxis { AxisMarks(values: .automatic(desiredCount: 4)) }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)) } }
                .frame(height: 180)
                .accessibilityLabel("Weight chart. Dots are weigh-ins, the line is the trend.")
            } else {
                Text("Weigh in for two days to see your line.").font(.subheadline).foregroundStyle(.secondary)
            }
            Picker("Range", selection: $range) { Text("Month").tag(30); Text("3 months").tag(90); Text("Year").tag(365) }.pickerStyle(.segmented)
        }
        .card()
    }

    // MARK: Body check

    private var composition: some View {
        let past = coach.bodyHistory
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Body check").font(.headline)
                Spacer()
                if coach.composition != nil { Text(coach.checkupIn == 0 ? "Due" : "Next in \(coach.checkupIn) days").font(.footnote).foregroundStyle(.secondary) }
            }
            if let c = coach.composition {
                CompositionBar(point: c, change: past.count > 1 ? past.last!.fat - past.first!.fat : nil).explains(fatInsight(c))
                if past.count > 1 {
                    Chart(past, id: \.day) { p in
                        LineMark(x: .value("Day", p.day), y: .value("Body fat", p.fat)).interpolationMethod(.monotone).lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                        PointMark(x: .value("Day", p.day), y: .value("Body fat", p.fat)).symbolSize(40)
                    }
                    .foregroundStyle(Color.food)
                    .chartYScale(domain: (past.map(\.fat).min()! - 1)...(past.map(\.fat).max()! + 1))
                    .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { AxisGridLine(); AxisValueLabel(format: Decimal.FormatStyle.Percent.percent.scale(1)) } }
                    .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)) } }
                    .frame(height: 110).accessibilityLabel("Body fat at every check")
                }
                Divider()
                CompositionRows(coach: coach)
            } else {
                Text("Your scale and a tape show how many of your kilos are fat.").font(.subheadline).foregroundStyle(.secondary)
            }
            Button { checking = true } label: { Text(coach.composition == nil ? "Measure everything" : "New body check").bold().frame(maxWidth: .infinity).padding(.vertical, 4) }
                .modifier(Prominent(on: coach.checkupIn == 0)).buttonBorderShape(.capsule)
        }
        .card()
    }

    private func fatInsight(_ c: BodyPoint) -> Insight {
        let male = coach.profile.sex == .male
        var steps = [("Navy tape method", "\(c.fat.one) %")]
        if let w = coach.waist { steps.append(("Cross-check from waist and height", "\(Engine.relativeFatMass(sex: coach.profile.sex, cm: coach.profile.heightCm, waist: w).one) %")) }
        steps += [("Trend weight", "\(c.kg.one) kg"), ("Fat", "\(c.fatKg.one) kg"), ("Muscle, bone, organs, water", "\(c.leanKg.one) kg"), ("Lean look", male ? "10–15 %" : "18–24 %"), ("Healthy", male ? "up to 20 %" : "up to 30 %")]
        return Insight(title: "Body fat", value: "\(c.fat.one) %",
                       summary: "Worked out from your waist, neck\(male ? "" : ", hips") and height with the US Navy tape method. It works with the tape alone, and is about as good as a smart scale.",
                       steps: steps, note: "It can be 3 to 4 points off. Measure the same way each time and watch the direction.")
    }

    // MARK: Photos

    private var photos: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Progress").font(.headline)
                Spacer()
                if shots.filter({ $0.image != nil }).count > 1 { Button("Compare") { comparing = true }.font(.subheadline.weight(.semibold)) }
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 10) {
                    Menu {
                        if CameraView.available {
                            Button("Photo", systemImage: "camera") { camera = .photo }
                            Button("Video, up to 15 s", systemImage: "video") { camera = .video }
                        }
                        Button("From library", systemImage: "photo.on.rectangle") { picking = true }
                    } label: {
                        VStack(spacing: 8) { Image(systemName: "plus").font(.title2.bold()); Text("Add").font(.footnote) }
                            .frame(width: 105, height: 140).background(Color.brand.opacity(0.14), in: .rect(cornerRadius: 16))
                    }
                    ForEach(shots) { s in
                        Button { open = s } label: {
                            Thumb(data: s.image, symbol: "figure", edge: 420).frame(width: 105, height: 140)
                                .overlay(alignment: .bottomLeading) {
                                    Text(s.date.formatted(.dateTime.day().month(.abbreviated))).font(.caption2.bold()).foregroundStyle(.white).padding(6).shadow(radius: 3)
                                }
                                .overlay(alignment: .topTrailing) { if s.video != nil { Image(systemName: "play.circle.fill").foregroundStyle(.white).padding(6).shadow(radius: 3) } }
                                .clipShape(.rect(cornerRadius: 16))
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel("Progress from \(s.date.formatted(date: .long, time: .omitted))")
                    }
                }
            }
            .scrollIndicators(.hidden).frame(height: 140)
            Text("Same spot, same light, same time of day.").font(.footnote).foregroundStyle(.secondary)
        }
        .card()
    }

    private var trainer: some View {
        let ready = shots.contains { $0.image != nil } || !reviews.isEmpty
        let top = reviews.first?.advice?.focus.prefix(2).map(\.area.name).joined(separator: ", ")
        return Button { training = true } label: {
            HStack(spacing: 14) {
                Image(systemName: "figure.strengthtraining.traditional").font(.title3).foregroundStyle(Color.brand).frame(width: 44, height: 44).background(Color.brand.opacity(0.14), in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Trainer").font(.headline).foregroundStyle(Color.primary)
                    Text(top.map { "Work on: \($0)" } ?? (ready ? "See what to work on" : "Add a progress photo first")).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }
            .card()
        }
        .buttonStyle(PressStyle()).disabled(!ready)
    }

    private func add(_ s: Shot) {
        guard s.image != nil || s.video != nil else { return }
        context.insert(BodyShot(image: s.image?.scaled(maxEdge: 1600).jpegData(compressionQuality: 0.8), video: s.video))
    }

    private func load(_ item: PhotosPickerItem?) async {
        guard let item, let data = try? await item.loadTransferable(type: Data.self) else { return }
        if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
            let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
            try? data.write(to: url, options: .completeFileProtection)
            add(Shot(image: await url.firstFrame(), video: data))
            try? FileManager.default.removeItem(at: url)
        } else if let image = UIImage(data: data) { add(Shot(image: image)) }
        pick = nil
    }

    // MARK: Measurements

    private var measures: some View {
        let style = coach.waistGoal
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Measurements").font(.headline)
                Spacer()
                Button("Update") { measuring = true }.font(.subheadline.weight(.semibold))
            }
            row("Waist", coach.waist, "under \(coach.waistGoal.short)", coach.waist.map { $0 < coach.waistGoal }, insight: coach.waistInsight)
            row("Chest", coach.latest[\.chest], "≈ \((style * 1.3).whole)", nil, insight: look("Chest", 1.3, "Chest about 1.3 × waist gives the classic V shape. Losing waist moves this as much as gaining chest."))
            row("Shoulders", coach.latest[\.shoulders], "≈ \((style * 1.6).whole)", nil, insight: look("Shoulders", 1.6, "Around the widest point, arms down. 1.6 × waist is close to the golden ratio that artists use."))
            row("Arm", coach.latest[\.arm], coach.latest[\.neck].map { "≈ \($0.whole)" } ?? "= neck", nil, insight: Insight(
                title: "Arm", value: "≈ your neck", summary: "An old bodybuilding rule: flexed arm and neck the same size. It is about looks, not health.",
                steps: [("Your neck", coach.latest[\.neck].map { "\($0.short) cm" } ?? "–"), ("Your arm", coach.latest[\.arm].map { "\($0.short) cm" } ?? "–")]))
            row("Thigh", coach.latest[\.thigh], "hold", nil, insight: Insight(
                title: "Thigh", value: "Keep it", summary: "There is no ideal number. If your waist shrinks while your thighs hold steady, you are losing fat and keeping muscle."))
            row("Neck", coach.latest[\.neck], "fixed", nil, insight: Insight(
                title: "Neck", value: "Barely changes", summary: "Needed for your body fat: the bigger the gap between waist and neck, the more fat you carry."))
            row("Hips", coach.latest[\.hips], "shrinks", nil, insight: Insight(
                title: "Hips", value: "Follows fat", summary: "Mostly bone, glutes and fat. It goes down slower than your waist, and that's fine."))
            row("Forearm", coach.latest[\.forearm], "hold", nil, insight: Insight(
                title: "Forearm", value: "Keep it", summary: "Little fat sits here, so it mostly shows muscle. Rows and dumbbells build it."))
            row("Calf", coach.latest[\.calf], "hold", nil, insight: Insight(
                title: "Calf", value: "Keep it", summary: "Incline walks train it. In older age, a strong calf goes with living longer."))
            row("Wrist", coach.latest[\.wrist], "fixed", nil, insight: Insight(
                title: "Wrist", value: "Doesn't change", summary: "It's nearly all bone. Measured once, it tells your frame size."))
        }
        .card()
    }

    private func look(_ name: String, _ ratio: Double, _ text: String) -> Insight {
        Insight(title: name, value: "≈ \((coach.waistGoal * ratio).whole) cm", summary: text,
                steps: [("Your waist goal", "\(coach.waistGoal.short) cm"), ("Ratio", "× \(ratio.formatted())"), ("Target", "≈ \((coach.waistGoal * ratio).whole) cm")],
                note: "This is a style guide. Only the waist target is about health.")
    }

    private func row(_ name: String, _ value: Double?, _ goal: String, _ ok: Bool?, unit: String = "cm", target: String? = nil, insight: Insight) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Text(name)
                if let site = Site(rawValue: name.lowercased()), let c = coach.change(site), abs(c) >= 0.05 { Text(c.signed).font(.footnote).monospacedDigit().foregroundStyle(.secondary) }
                if ok == true { Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint).font(.footnote) }
                Spacer()
                Text(value.map { "\($0.short) \(unit)" } ?? "–").font(.system(.body, design: .rounded, weight: .semibold)).monospacedDigit()
                Text(target ?? goal).font(.footnote).foregroundStyle(.secondary).frame(width: 84, alignment: .trailing)
            }
            .padding(.vertical, 11)
        }
        .accessibilityElement(children: .combine)
        .explains(insight)
    }
}

private struct Prominent: ViewModifier {
    var on: Bool
    func body(content: Content) -> some View { if on { content.buttonStyle(.borderedProminent) } else { content.buttonStyle(.bordered) } }
}

struct MeasureSheet: View {
    var coach: Coach
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var all: [Measurement]
    @State private var values: [Site: Double] = [:]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(Site.allCases) { s in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) { Text(s.name); Text(s.tip).font(.caption).foregroundStyle(.secondary) }
                            Spacer()
                            TextField(coach.latest[s.key]?.short ?? "cm", value: $values[s], format: .number)
                                .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 80)
                        }
                    }
                } footer: { Text("Once a week is enough. Leave blank what you skip.") }
            }
            .navigationTitle("Measure").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(values.isEmpty || !values.allSatisfy { $0.key.range.contains($0.value) }) }
            }
        }
    }

    private func save() {
        let m = all.first { Calendar.current.isDateInToday($0.date) } ?? {
            let new = Measurement()
            context.insert(new)
            return new
        }()
        for (site, v) in values { m[keyPath: site.key] = v }
        dismiss()
    }
}

struct WeightHistory: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \WeighIn.date, order: .reverse) private var all: [WeighIn]
    @State private var editing: WeighIn?
    var body: some View {
        NavigationStack {
            List {
                ForEach(all) { w in
                    Button { editing = w } label: {
                        HStack {
                            Text(w.date.formatted(.dateTime.weekday().day().month())).foregroundStyle(Color.primary)
                            if w.fromHealth { Image(systemName: "heart.fill").font(.caption2).foregroundStyle(.pink).accessibilityLabel("From Apple Health") }
                            Spacer()
                            Text("\(w.kg.one) kg").monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { for i in $0 { Health.ignoredDays.insert(Calendar.current.startOfDay(for: all[i].date)); context.delete(all[i]) } }
            }
            .navigationTitle("Weigh-ins").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .sheet(item: $editing) { WeighInSheet(start: $0.kg, date: $0.date) }
        }
    }
}

struct ShotView: View {
    var shot: BodyShot
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var file: URL?
    @State private var asking = false
    var body: some View {
        NavigationStack {
            Group {
                if let player { VideoPlayer(player: player) } else if let d = shot.image, let i = UIImage(data: d) { Image(uiImage: i).resizable().scaledToFit() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(.black)
            .navigationTitle(shot.date.formatted(.dateTime.day().month().year())).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Delete", systemImage: "trash", role: .destructive) { asking = true } }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .confirmationDialog("Delete this for good?", isPresented: $asking, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { context.delete(shot); dismiss() }
            }
        }
        .onAppear {
            guard let v = shot.video else { return }
            let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
            guard (try? v.write(to: url, options: .completeFileProtection)) != nil else { return }
            file = url
            player = AVPlayer(url: url)
        }
        .onDisappear { player?.pause(); if let file { try? FileManager.default.removeItem(at: file) } }
    }
}

/// Drag the line to wipe between two dates.
struct CompareView: View {
    var shots: [BodyShot]
    @State private var a = 0
    @State private var b = 0
    @State private var split = 0.5
    @State private var before: UIImage?
    @State private var after: UIImage?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                GeometryReader { g in
                    ZStack {
                        photo(before, g.size)
                        photo(after, g.size).mask(alignment: .trailing) { Rectangle().frame(width: g.size.width * (1 - split)) }
                        Rectangle().fill(.white).frame(width: 3).overlay { Image(systemName: "arrow.left.and.right.circle.fill").font(.title).foregroundStyle(.black, .white) }
                            .position(x: g.size.width * split, y: g.size.height / 2)
                    }
                    .contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 0).onChanged { split = min(max($0.location.x / g.size.width, 0.02), 0.98) })
                }
                .clipShape(.rect(cornerRadius: 24))
                HStack { picker("Before", $a); Spacer(); picker("After", $b) }
            }
            .padding()
            .navigationTitle("Compare").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .onAppear { b = shots.count - 1; load() }
        .onChange(of: a) { load() }
        .onChange(of: b) { load() }
    }
    private func load() {
        before = shots[a].image.flatMap(UIImage.init(data:))
        after = shots[b].image.flatMap(UIImage.init(data:))
    }
    private func photo(_ i: UIImage?, _ size: CGSize) -> some View {
        Group { if let i { Image(uiImage: i).resizable().scaledToFill() } else { Color(.tertiarySystemFill) } }
            .frame(width: size.width, height: size.height).clipped()
    }
    private func picker(_ name: String, _ s: Binding<Int>) -> some View {
        Picker(name, selection: s) { ForEach(shots.indices, id: \.self) { Text(shots[$0].date.formatted(.dateTime.day().month().year())).tag($0) } }
    }
}
