import Charts
import PhotosUI
import SwiftData
import SwiftUI

struct FoodView: View {
    var coach: Coach
    @Environment(\.modelContext) private var context
    @Query(sort: \FoodEntry.date, order: .reverse) private var entries: [FoodEntry]
    @State private var sheet: Sheet?
    @State private var day = Calendar.current.startOfDay(for: .now)
    @State private var kind: MealIdea.Kind = .drink
    @State private var chat = FoodChat()
    /// Just added with one tap, so it can be taken back.
    @State private var added: FoodEntry?

    enum Sheet: Identifiable {
        case chat, photo, scan, manual, edit(FoodEntry), idea(MealIdea)
        var id: String {
            switch self {
            case .chat: "chat"
            case .photo: "photo"
            case .scan: "scan"
            case .manual: "manual"
            case .edit(let e): "edit\(e.persistentModelID.hashValue)"
            case .idea(let m): "idea\(m.name)"
            }
        }
    }

    private var shown: [FoodEntry] { entries.filter { Calendar.current.isDate($0.date, inSameDayAs: day) } }
    private var isToday: Bool { Calendar.current.isDate(day, inSameDayAs: coach.now) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    week
                    VStack(spacing: 10) {
                        Button { sheet = .chat } label: {
                            Label("What did you eat?", systemImage: "bubble.left.fill").foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).padding(.horizontal, 18)
                                .background(Color(.secondarySystemGroupedBackground), in: .capsule)
                        }
                        HStack(spacing: 10) {
                            way("Photos", "camera.fill", "Snap food", .photo)
                            way("Barcode", "barcode.viewfinder", "Scan barcode", .scan)
                            way("By hand", "square.and.pencil", "Add food by hand", .manual)
                        }
                    }
                    .buttonStyle(PressStyle())
                    again
                    diary
                    ideas
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Food")
            // Left open overnight, the screen moves on to the new day.
            .onChange(of: coach.today) { old, new in if day == old { day = new } }
            .onChange(of: day) { chat = FoodChat(); added = nil }
            .overlay(alignment: .bottom) { if let added { undo(added) } }
            .sheet(item: $sheet) { s in
                switch s {
                case .chat: FoodChatView(chat: chat, coach: coach, date: stamp) { chat = FoodChat() }
                case .photo: FoodPhotoSheet(date: stamp)
                case .scan: ScanSheet(date: stamp) { sheet = .photo }
                case .manual: FoodEditSheet(entry: nil, date: stamp)
                case .edit(let e): FoodEditSheet(entry: e, date: e.date)
                case .idea(let m): MealSheet(meal: m, date: stamp)
                }
            }
        }
    }

    /// New food goes on the day you are looking at.
    private var stamp: Date { isToday ? .now : day.addingTimeInterval(12 * 3600) }

    private var week: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Left this week").font(.footnote).foregroundStyle(.secondary)
                    Text("\((coach.weekBudget - coach.weekEaten).whole) kcal").font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit()
                }
                Spacer()
                Image(systemName: "info.circle").foregroundStyle(.tertiary)
            }
            .explains(coach.weekInsight)
            Chart {
                ForEach(coach.weekDays, id: \.self) { d in
                    BarMark(x: .value("Day", d, unit: .day), y: .value("kcal", coach.kcalByDay[d] ?? 0), width: .ratio(0.6))
                        .foregroundStyle(Color.food.opacity(Calendar.current.isDate(d, inSameDayAs: day) ? 1 : 0.35)).cornerRadius(6)
                }
                RuleMark(y: .value("Target", coach.target)).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4])).foregroundStyle(.secondary)
                    .annotation(position: .top, alignment: .trailing) { Text(coach.target.whole).font(.caption2).foregroundStyle(.secondary) }
            }
            .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true) } }
            .chartYAxis(.hidden)
            .chartYScale(domain: 0...(max(coach.target, coach.weekDays.compactMap { coach.kcalByDay[$0] }.max() ?? 0) * 1.2))
            .chartOverlay { proxy in
                GeometryReader { g in
                    Color.clear.contentShape(.rect).onTapGesture { p in
                        guard let frame = proxy.plotFrame, let d: Date = proxy.value(atX: p.x - g[frame].origin.x) else { return }
                        let start = Calendar.current.startOfDay(for: d)
                        if start <= coach.today, coach.weekDays.contains(start) { withAnimation { day = start } }
                    }
                }
            }
            .frame(height: 130)
            .accessibilityLabel("Calories by day this week")
        }
        .card()
    }

    private func way(_ title: String, _ symbol: String, _ label: String, _ target: Sheet) -> some View {
        Button { sheet = target } label: {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.title3).foregroundStyle(Color.brand).frame(height: 24)
                Text(title).font(.footnote).foregroundStyle(Color.primary)
            }
            .frame(maxWidth: .infinity, minHeight: 68).background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
        }
        .accessibilityLabel(label)
    }

    /// One tap logs it again.
    @ViewBuilder private var again: some View {
        let items = Repeats.likely(entries, on: day, now: coach.now)
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Eat again").font(.headline)
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(items) { i in
                            Button { repeatFood(i) } label: {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(i.name).font(.subheadline).foregroundStyle(Color.primary).lineLimit(1)
                                        Text("\(i.kcal.whole) kcal").font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                                    }
                                    .frame(maxWidth: 170, alignment: .leading).fixedSize(horizontal: true, vertical: false)
                                    Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(Color.brand)
                                }
                                .padding(.horizontal, 14).padding(.vertical, 10)
                                .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18))
                            }
                            .buttonStyle(PressStyle()).accessibilityLabel("Eat again: \(i.name), \(i.kcal.whole) kcal")
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .scrollIndicators(.hidden).padding(.horizontal, -16)
            }
            .padding(.top, 6)
        }
    }

    private func repeatFood(_ i: FoodItem) {
        let e = FoodEntry(date: stamp, name: i.name, kcal: i.kcal, protein: i.protein, carbs: i.carbs, fat: i.fat)
        withAnimation { context.insert(e); added = e }
    }

    private func undo(_ e: FoodEntry) -> some View {
        HStack {
            Text("Added \(e.name)").lineLimit(1)
            Spacer()
            Button("Undo") { withAnimation { added = nil; context.delete(e) } }.bold()
        }
        .font(.subheadline).padding(.horizontal, 18).padding(.vertical, 14)
        .background(.regularMaterial, in: .capsule).shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .padding(.horizontal, 16).padding(.bottom, 10)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .task(id: e.persistentModelID) { try? await Task.sleep(for: .seconds(5)); if !Task.isCancelled { withAnimation { added = nil } } }
    }

    private var diary: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(isToday ? "Today" : day.formatted(.dateTime.weekday(.wide))).font(.headline)
                Spacer()
                Text("\((coach.kcalByDay[day] ?? 0).whole) / \(coach.target.whole)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            .padding(.bottom, 6)
            if shown.isEmpty { Text("Nothing logged yet.").font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 10) }
            ForEach(shown) { e in
                Divider()
                Button { sheet = .edit(e) } label: {
                    HStack(spacing: 12) {
                        Thumb(data: e.photo, symbol: "fork.knife").frame(width: 44, height: 44).clipShape(.rect(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(e.name).foregroundStyle(Color.primary).lineLimit(1)
                            Text("\(e.protein.whole) g protein").font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(e.kcal.whole).font(.system(.body, design: .rounded, weight: .semibold)).monospacedDigit().foregroundStyle(Color.primary)
                    }
                    .padding(.vertical, 9).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .contextMenu { Button("Delete", systemImage: "trash", role: .destructive) { context.delete(e) } }
            }
        }
        .card()
    }

    private var ideas: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Ideas").font(.title3.bold()).padding(.top, 14)
            Picker("Kind", selection: $kind) { ForEach(MealIdea.Kind.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            ForEach(MealIdea.all.filter { $0.kind == kind }) { m in
                Button { sheet = .idea(m) } label: {
                    HStack(spacing: 14) {
                        Image(systemName: m.symbol).font(.title3).foregroundStyle(Color.food).frame(width: 44, height: 44).background(Color.food.opacity(0.14), in: .circle)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.name).font(.headline).foregroundStyle(Color.primary)
                            Text("\(m.minutes) min · \(m.kcal.whole) kcal · \(m.protein.whole) g protein").font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .card()
                }
                .buttonStyle(PressStyle())
            }
            if kind == .drink { Text("Shakes fill you up less than solid food. Two a day is a sensible limit.").font(.footnote).foregroundStyle(.secondary) }
        }
    }
}

/// Decodes a stored photo off the main thread at the size it is shown.
struct Thumb: View {
    var data: Data?
    var symbol: String
    var edge: CGFloat = 300
    @State private var image: UIImage?
    var body: some View {
        Color(.tertiarySystemFill)
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill() } else { Image(systemName: symbol).foregroundStyle(.secondary) }
            }
            .clipped()
            .task(id: data?.count) {
                guard let data else { image = nil; return }
                let edge = edge
                image = await Task.detached { UIImage(data: data)?.scaled(maxEdge: edge) }.value
            }
    }
}

struct MealSheet: View {
    var meal: MealIdea
    var date: Date
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section { Text(meal.how) } header: { Text("\(meal.minutes) min") }
                Section {
                    ForEach(meal.items) { i in
                        HStack { Text(i.name); Spacer(); Text("\(i.kcal.whole)").monospacedDigit().foregroundStyle(.secondary) }
                    }
                    HStack { Text("Total"); Spacer(); Text("\(meal.kcal.whole) kcal").monospacedDigit() }.bold()
                } footer: {
                    Text("Protein \(meal.protein.whole) g · Carbs \(meal.carbs.whole) g · Fat \(meal.fat.whole) g. Brands differ, so check the label once.")
                }
            }
            .navigationTitle(meal.name).navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                Button {
                    context.insert(FoodEntry(date: date, name: meal.name, kcal: meal.kcal, protein: meal.protein, carbs: meal.carbs, fat: meal.fat))
                    dismiss()
                } label: { Text("I ate this").bold().frame(maxWidth: .infinity).padding(.vertical, 8) }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).padding()
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct FoodEditSheet: View {
    var entry: FoodEntry?
    var date: Date
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \FoodEntry.date, order: .reverse) private var past: [FoodEntry]
    @State private var name = ""
    @State private var kcal: Double?
    @State private var protein: Double?
    @State private var carbs = 0.0
    @State private var fat = 0.0

    private var recent: [FoodItem] {
        var seen = Set<String>()
        return past.filter { seen.insert($0.name).inserted }.prefix(8).map { FoodItem($0.name, $0.kcal, $0.protein, $0.carbs, $0.fat) }
    }
    private var valid: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && (0...10000).contains(kcal ?? -1) && (protein ?? 0) >= 0 }

    var body: some View {
        NavigationStack {
            Form {
                if let photo = entry?.photo, let image = UIImage(data: photo) {
                    Image(uiImage: image).resizable().scaledToFill().frame(height: 200).frame(maxWidth: .infinity).clipped().listRowInsets(EdgeInsets())
                }
                Section {
                    TextField("What did you eat?", text: $name)
                    LabeledContent("Calories") { TextField("kcal", value: $kcal, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                    LabeledContent("Protein") { TextField("g", value: $protein, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                }
                if entry == nil {
                    if !recent.isEmpty { picks("Recent", recent) }
                    picks("Common", MealIdea.common)
                } else {
                    Button("Delete", role: .destructive) { if let entry { context.delete(entry) }; dismiss() }
                }
            }
            .navigationTitle(entry == nil ? "Add food" : "Edit food").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(!valid) }
            }
        }
        .onAppear { if let e = entry { name = e.name; kcal = e.kcal.rounded(); protein = e.protein.rounded(); carbs = e.carbs; fat = e.fat } }
    }

    private func picks(_ title: String, _ items: [FoodItem]) -> some View {
        Section(title) {
            ForEach(items) { i in
                Button {
                    context.insert(FoodEntry(date: date, name: i.name, kcal: i.kcal, protein: i.protein, carbs: i.carbs, fat: i.fat))
                    dismiss()
                } label: {
                    HStack { Text(i.name).foregroundStyle(Color.primary); Spacer(); Text("\(i.kcal.whole)").foregroundStyle(.secondary).monospacedDigit(); Image(systemName: "plus.circle.fill") }
                }
            }
        }
    }

    private func save() {
        let e = entry ?? FoodEntry(date: date, name: "", kcal: 0, protein: 0)
        e.name = name.trimmingCharacters(in: .whitespaces); e.kcal = kcal ?? 0; e.protein = protein ?? 0; e.carbs = carbs; e.fat = fat
        if entry == nil { context.insert(e) }
        dismiss()
    }
}

/// One estimated food. Changing the weight scales everything else with it.
struct FoodRow: Identifiable {
    let id = UUID()
    var item: FoodEstimate.Item
    var grams: Double
    init(_ item: FoodEstimate.Item) { self.item = item; grams = max(1, item.grams.rounded()) }
    var ratio: Double { grams / item.grams }
}

extension [FoodRow] {
    func sum(_ k: KeyPath<FoodEstimate.Item, Double>) -> Double { reduce(0) { $0 + $1.item[keyPath: k] * $1.ratio } }
}

struct FoodRowView: View {
    @Binding var row: FoodRow
    var locked = false
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.item.name)
                Text("\((row.item.kcal * row.ratio).whole) kcal").font(.footnote).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
            if locked {
                Text("\(row.grams.whole) g").foregroundStyle(.secondary).monospacedDigit()
            } else {
                Stepper("\(row.grams.whole) g", value: $row.grams, in: 1...5000, step: max(5, (row.item.grams / 10 / 5).rounded() * 5)).fixedSize().monospacedDigit()
            }
        }
    }
}

/// Photos and a few words → estimate → you correct it → saved.
struct FoodPhotoSheet: View {
    var date: Date
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var photos: [FoodChat.Photo] = []
    @State private var picks: [PhotosPickerItem] = []
    @State private var library = false
    @State private var camera = false
    @State private var loading = false
    @State private var note = ""
    @State private var rows: [FoodRow] = []
    @State private var hidden = ""
    /// What the estimate on screen was made from.
    @State private var sent: [String] = []
    @State private var busy = false
    @State private var error: String?
    @State private var manual = false
    @State private var settings = false
    @FocusState private var typing: Bool

    private var question: [String] { [note.trimmingCharacters(in: .whitespacesAndNewlines)] + photos.map(\.id.uuidString) }

    var body: some View {
        NavigationStack {
            Group { if photos.isEmpty && rows.isEmpty && !loading { source } else { form } }
                .navigationTitle("Snap food").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    if !rows.isEmpty { ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(busy) } }
                }
        }
        .fullScreenCover(isPresented: $camera) { CameraView(video: false) { shot in if let i = shot.image { attach(i) } }.ignoresSafeArea() }
        .photosPicker(isPresented: $library, selection: $picks, maxSelectionCount: max(1, FoodChat.maxPhotos - photos.count), matching: .images)
        .sheet(isPresented: $settings) { AIKeyView() }
        .onChange(of: picks) { _, new in if !new.isEmpty { picks = []; Task { await load(new) } } }
        .onAppear { if CameraView.available && photos.isEmpty { camera = true } }
        .interactiveDismissDisabled(!photos.isEmpty)
    }

    private var source: some View {
        VStack(spacing: 14) {
            Image(systemName: "fork.knife").font(.system(size: 60)).foregroundStyle(Color.food).padding(.bottom, 10)
            Text("Put a fork next to the plate to show its size.\nFor a package, take the front and the label.").multilineTextAlignment(.center).foregroundStyle(.secondary)
            if let error { Text(error).font(.footnote).foregroundStyle(.red) }
            if CameraView.available { Button { camera = true } label: { Label("Camera", systemImage: "camera.fill").frame(maxWidth: 240).padding(.vertical, 8) }.buttonStyle(.borderedProminent) }
            Button { library = true } label: { Label("Choose photos", systemImage: "photo.on.rectangle").frame(maxWidth: 240).padding(.vertical, 8) }.buttonStyle(.bordered)
        }
        .buttonBorderShape(.capsule).padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(.systemGroupedBackground))
    }

    private var form: some View {
        Form {
            if !rows.isEmpty { result }
            Section {
                strip
                TextField("What is it, and how much did you eat?", text: $note, axis: .vertical).lineLimit(2...6).focused($typing)
            } footer: { Text("For example: 1 of the 10 in the pack. Up to \(FoodChat.maxPhotos) photos.") }
            if busy {
                HStack(spacing: 12) { ProgressView(); Text("Working it out…").foregroundStyle(.secondary) }
            } else {
                if let error {
                    Section {
                        Text(error)
                        if !FoodAI.hasKey { Button("Add AI key") { settings = true } }
                        Button("Enter it myself") { manual = true }
                    }
                }
                if rows.isEmpty || question != sent {
                    Button { typing = false; Task { await estimate() } } label: {
                        Text(rows.isEmpty ? "Estimate calories" : "Update estimate").bold().frame(maxWidth: .infinity).padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).disabled(photos.isEmpty || loading)
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .sheet(isPresented: $manual) { if let p = photos.first { FoodManualWithPhoto(image: p.image, date: date) { dismiss() } } }
        .onChange(of: settings) { _, open in if !open, FoodAI.hasKey { error = nil } }
    }

    @ViewBuilder private var result: some View {
        Section {
            HStack(alignment: .firstTextBaseline) {
                Text(rows.sum(\.kcal).whole).font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                Text("kcal").foregroundStyle(.secondary)
                Spacer()
                Text("\(rows.sum(\.protein_g).whole) g protein").font(.subheadline).foregroundStyle(Color.protein)
            }
            ForEach($rows) { FoodRowView(row: $0) }.onDelete { rows.remove(atOffsets: $0) }
        } footer: {
            Text("\(hidden.isEmpty ? "" : "Can't see: \(hidden). ")Photo estimates can easily be 20% off. Adjust the grams if you know better.")
        }
    }

    private var strip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(photos) { p in
                    Image(uiImage: p.image).resizable().scaledToFill().frame(width: 104, height: 104).clipShape(.rect(cornerRadius: 16)).accessibilityLabel("Attached photo")
                        .overlay(alignment: .topTrailing) {
                            Button { withAnimation { photos.removeAll { $0.id == p.id } } } label: {
                                Image(systemName: "xmark.circle.fill").font(.title3).symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.6)).padding(5)
                            }
                            .buttonStyle(.plain).accessibilityLabel("Remove photo")
                        }
                }
                if loading { ProgressView().frame(width: 104, height: 104) }
                if photos.count < FoodChat.maxPhotos {
                    Menu {
                        Button("Photo library", systemImage: "photo.on.rectangle") { library = true }
                        if CameraView.available { Button("Take photo", systemImage: "camera") { camera = true } }
                    } label: {
                        Image(systemName: "plus").font(.title2.bold()).foregroundStyle(Color.brand).frame(width: 104, height: 104).background(Color.brand.opacity(0.12), in: .rect(cornerRadius: 16))
                    }
                    .accessibilityLabel("Add photo")
                }
            }
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden).disabled(busy)
    }

    private func attach(_ i: UIImage) {
        guard photos.count < FoodChat.maxPhotos, let p = FoodChat.Photo(i) else { return }
        withAnimation { photos.append(p) }
    }

    private func load(_ items: [PhotosPickerItem]) async {
        loading = true; error = nil
        defer { loading = false }
        for item in items {
            if let d = try? await item.loadTransferable(type: Data.self), let i = UIImage(data: d) { attach(i) } else { error = "Couldn't open one of the photos." }
        }
    }

    private func estimate() async {
        guard !photos.isEmpty, !busy else { return }
        busy = true; error = nil
        defer { busy = false }
        let asked = question
        do {
            let r = try await FoodAI.estimate(photos.map(\.jpeg), note: asked[0])
            withAnimation { rows = r.items.map(FoodRow.init) }
            sent = asked
            hidden = r.hidden.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            if !r.is_food || r.items.isEmpty { error = "No food found in the photos." }
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }

    private func save() {
        let name = rows.prefix(3).map(\.item.name).joined(separator: ", ")
        context.insert(FoodEntry(date: date, name: name, kcal: rows.sum(\.kcal), protein: rows.sum(\.protein_g), carbs: rows.sum(\.carbs_g), fat: rows.sum(\.fat_g), photo: photos.first?.jpeg))
        dismiss()
    }
}

/// Keeps the photo when you type the numbers yourself.
struct FoodManualWithPhoto: View {
    var image: UIImage
    var date: Date
    var done: () -> Void
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var kcal: Double?
    @State private var protein: Double?
    var body: some View {
        NavigationStack {
            Form {
                TextField("What is it?", text: $name)
                LabeledContent("Calories") { TextField("kcal", value: $kcal, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                LabeledContent("Protein") { TextField("g", value: $protein, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
            }
            .navigationTitle("Enter it").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Save") {
                    context.insert(FoodEntry(date: date, name: name, kcal: kcal ?? 0, protein: protein ?? 0, photo: image.jpegData(compressionQuality: 0.7)))
                    dismiss(); done()
                }
                .disabled(name.isEmpty || !(0...10000).contains(kcal ?? -1))
            }
        }
        .presentationDetents([.medium])
    }
}
