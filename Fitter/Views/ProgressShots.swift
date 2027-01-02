import AVKit
import PhotosUI
import SwiftData
import SwiftUI

/// Everything you took on one day, oldest first.
struct ShotDay: Identifiable {
    var day: Date
    var shots: [BodyShot]
    var id: Date { day }
    /// The one with the same spot, light and time of day: your choice, or else the first photo.
    var primary: BodyShot? {
        let photos = shots.filter { $0.video == nil && $0.image != nil }
        return photos.first(where: \.primary) ?? photos.first
    }
    /// A day with only videos shows a first frame.
    var cover: BodyShot? { primary ?? shots.first }

    func choose(_ s: BodyShot) { for x in shots { x.primary = x === s } }
    var videos: Int { shots.count { $0.video != nil } }

    var summary: String {
        let p = shots.count - videos
        return [p > 0 ? "\(p) photo\(p == 1 ? "" : "s")" : nil, videos > 0 ? "\(videos) video\(videos == 1 ? "" : "s")" : nil].compactMap { $0 }.joined(separator: ", ")
    }

    /// Newest day first.
    static func group(_ shots: [BodyShot]) -> [ShotDay] {
        Dictionary(grouping: shots) { Calendar.current.startOfDay(for: $0.date) }
            .map { ShotDay(day: $0.key, shots: $0.value.sorted { $0.date < $1.date }) }
            .sorted { $0.day > $1.day }
    }

    /// Now for today. An earlier day gets it right after what it already has.
    static func stamp(for day: Date, after last: Date?, now: Date = .now) -> Date {
        let cal = Calendar.current
        if cal.isDate(day, inSameDayAs: now) { return now }
        let end = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: day))!.addingTimeInterval(-1)
        return min((last ?? cal.date(byAdding: .hour, value: 12, to: cal.startOfDay(for: day))!).addingTimeInterval(1), end)
    }
}

/// A video from the library as a file, so a long one never has to fit in memory.
struct PickedMovie: Transferable {
    var url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { got in
            let copy = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
            try FileManager.default.copyItem(at: got.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

extension URL {
    /// The whole video at 720p, which is a fraction of what the camera app saves.
    func compactVideo() async -> Data? {
        let out = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: out) }
        guard let s = AVAssetExportSession(asset: AVURLAsset(url: self), presetName: AVAssetExportPreset1280x720) else { return nil }
        s.metadataItemFilter = .forSharing() // leaves out where it was filmed
        do { try await s.export(to: out, as: .mp4) } catch { return nil }
        return try? Data(contentsOf: out)
    }
}

/// The add button with camera and library behind it. Takes as many as you like.
struct AddShots<Label: View>: View {
    static var most: Int { 20 }
    var day: Date?
    var added: (BodyShot) -> Void = { _ in }
    @ViewBuilder var label: (String?) -> Label
    @Environment(\.modelContext) private var context
    @State private var camera: Mode?
    @State private var picking = false
    @State private var picks: [PhotosPickerItem] = []
    @State private var progress: (done: Int, of: Int)?
    @State private var failed = 0
    private enum Mode: Int, Identifiable { case photo, video; var id: Int { rawValue } }

    var body: some View {
        Menu {
            if CameraView.available {
                Button("Photo", systemImage: "camera") { camera = .photo }
                Button("Video, up to 15 s", systemImage: "video") { camera = .video }
            }
            Button("From library", systemImage: "photo.on.rectangle") { picking = true }
        } label: { label(progress.map { "\($0.done + 1) of \($0.of)" }) }
            .disabled(progress != nil)
            .fullScreenCover(item: $camera) { m in CameraView(video: m == .video) { s in if let new = save(s) { added(new) } }.ignoresSafeArea() }
            .photosPicker(isPresented: $picking, selection: $picks, maxSelectionCount: Self.most, selectionBehavior: .ordered, matching: .any(of: [.images, .videos]))
            .onChange(of: picks) { _, new in if !new.isEmpty { picks = []; Task { await load(new) } } }
            .alert(failed == 1 ? "One didn't open" : "\(failed) didn't open", isPresented: Binding { failed > 0 } set: { if !$0 { failed = 0 } }) {} message: { Text("Check your connection if it's stored in iCloud, then add it again.") }
    }

    private func load(_ items: [PhotosPickerItem]) async {
        var first: BodyShot?, missed = 0
        for (i, item) in items.enumerated() {
            progress = (i, items.count)
            if let s = await read(item), let new = save(s) { first = first ?? new } else { missed += 1 }
        }
        progress = nil
        failed = missed
        if let first { added(first) }
    }

    private func read(_ item: PhotosPickerItem) async -> Shot? {
        if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
            guard let m = try? await item.loadTransferable(type: PickedMovie.self) else { return nil }
            defer { try? FileManager.default.removeItem(at: m.url) }
            guard let video = await m.url.compactVideo() else { return nil }
            return Shot(image: await m.url.firstFrame(), video: video)
        }
        guard let d = try? await item.loadTransferable(type: Data.self), let i = UIImage(data: d) else { return nil }
        return Shot(image: i)
    }

    private func save(_ s: Shot) -> BodyShot? {
        guard s.image != nil || s.video != nil else { return nil }
        let day = day ?? .now, start = Calendar.current.startOfDay(for: day), end = Calendar.current.date(byAdding: .day, value: 1, to: start)!
        var last = FetchDescriptor<BodyShot>(predicate: #Predicate { $0.date >= start && $0.date < end }, sortBy: [SortDescriptor(\.date, order: .reverse)])
        last.fetchLimit = 1
        let new = BodyShot(date: ShotDay.stamp(for: day, after: (try? context.fetch(last))?.first?.date), image: s.image?.scaled(maxEdge: 1600).jpegData(compressionQuality: 0.8), video: s.video)
        context.insert(new)
        try? context.save() // gives it its lasting id
        return new
    }
}

/// Swipe through one day.
struct ShotDayView: View {
    var day: Date
    var start: PersistentIdentifier?
    @Query(sort: \BodyShot.date) private var all: [BodyShot]
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var shown: PersistentIdentifier?
    @State private var asking = false
    @State private var saving = false
    @State private var saved = false
    @State private var problem: PhotoSaver.Problem?
    @Environment(\.openURL) private var openURL
    private var shots: [BodyShot] { all.filter { Calendar.current.isDate($0.date, inSameDayAs: day) } }

    var body: some View {
        let shots = shots, at = shots.firstIndex { $0.persistentModelID == shown } ?? 0
        let whole = ShotDay(day: day, shots: shots), current = shots.indices.contains(at) ? shots[at] : nil
        NavigationStack {
            TabView(selection: $shown) {
                ForEach(shots) { s in ShotPage(shot: s, active: s.persistentModelID == shown).tag(Optional(s.persistentModelID)) }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .background(.black)
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Text("\(at + 1) of \(shots.count)").font(.subheadline.weight(.semibold)).monospacedDigit()
                    Spacer()
                    if let current, current.video == nil {
                        if current === whole.primary {
                            Label("Primary", systemImage: "star.fill").font(.subheadline.bold()).foregroundStyle(.tint)
                        } else {
                            Button("Make primary", systemImage: "star") { withAnimation { whole.choose(current) }; try? context.save() }.font(.subheadline.bold())
                        }
                    }
                    Spacer()
                    AddShots(day: day, added: { new in withAnimation { shown = new.persistentModelID } }) { busy in
                        Label(busy.map { "Adding \($0)" } ?? "Add", systemImage: "plus").font(.subheadline.bold())
                    }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule)
                }
                .padding(.horizontal, 20).padding(.vertical, 12).background(.black)
            }
            .navigationTitle(day.formatted(.dateTime.day().month().year())).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Delete", systemImage: "trash", role: .destructive) { asking = true } }
                ToolbarItem(placement: .topBarTrailing) { saveMenu(shots, current) }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .confirmationDialog(shots.indices.contains(at) && shots[at].video != nil ? "Delete this video for good?" : "Delete this photo for good?", isPresented: $asking, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { delete(at) }
            }
        }
        .preferredColorScheme(.dark)
        .sensoryFeedback(.success, trigger: saved) { _, new in new }
        .alert(problem == .notAllowed ? "Fitter can't add to Photos" : "Couldn't save", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) {
            if problem == .notAllowed { Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) } }
            Button("OK", role: .cancel) {}
        } message: { Text(problem == .notAllowed ? "Allow it in Settings, under Photos." : "Check that your iPhone has free space, then try again.") }
        .onAppear { if shown == nil { shown = start ?? shots.first?.persistentModelID } }
    }

    @ViewBuilder private func saveMenu(_ shots: [BodyShot], _ current: BodyShot?) -> some View {
        if saving { ProgressView() } else {
            Menu(saved ? "Saved to Photos" : "Save", systemImage: saved ? "checkmark" : "square.and.arrow.down") {
                if let current { Button(current.video == nil ? "Save this photo" : "Save this video", systemImage: current.video == nil ? "photo" : "video") { save([current]) } }
                if shots.count > 1 { Button("Save all \(shots.count)", systemImage: "square.and.arrow.down.on.square") { save(shots) } }
            }
        }
    }

    private func save(_ shots: [BodyShot]) {
        let items = shots.map { PhotoSaver.Item(date: $0.date, image: $0.image, video: $0.video) }
        saving = true
        Task {
            do { try await PhotoSaver.save(items); saved = true } catch { problem = error as? PhotoSaver.Problem ?? .failed }
            saving = false
            guard saved else { return }
            try? await Task.sleep(for: .seconds(5))
            saved = false
        }
    }

    private func delete(_ i: Int) {
        let shots = shots
        guard shots.indices.contains(i) else { return }
        if shots.count == 1 { dismiss() } else { shown = shots[i == 0 ? 1 : i - 1].persistentModelID }
        context.delete(shots[i])
        try? context.save()
    }
}

private struct ShotPage: View {
    var shot: BodyShot
    var active: Bool
    @State private var player: AVPlayer?
    @State private var file: URL?
    var body: some View {
        Group {
            if let player { VideoPlayer(player: player) } else if let d = shot.image, let i = UIImage(data: d) {
                Image(uiImage: i).resizable().scaledToFit().accessibilityLabel(shot.video == nil ? "Progress photo" : "Progress video")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { if active { open() } }
        .onChange(of: active) { _, on in if on { open() } else { player?.pause() } }
        .onDisappear { player?.pause(); player = nil; if let file { try? FileManager.default.removeItem(at: file) }; file = nil }
    }

    private func open() {
        guard player == nil, let v = shot.video else { return }
        // mp4 and mov are close relatives, and the player looks inside.
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
        guard (try? v.write(to: url, options: .completeFileProtection)) != nil else { return }
        file = url
        player = AVPlayer(url: url)
    }
}
