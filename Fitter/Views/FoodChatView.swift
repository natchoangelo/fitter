import PhotosUI
import SwiftData
import SwiftUI

/// Say what you ate → Claude estimates it → you add it.
struct FoodChatView: View {
    @Bindable var chat: FoodChat
    var coach: Coach
    var date: Date
    var restart: () -> Void
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var photos: [FoodChat.Photo] = []
    @State private var picks: [PhotosPickerItem] = []
    @State private var library = false
    @State private var camera = false
    @State private var loading = false
    @State private var photoFailed = false
    @State private var keySheet = false
    @State private var hasKey = FoodAI.hasKey
    @FocusState private var typing: Bool

    private var isToday: Bool { Calendar.current.isDateInToday(date) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if chat.messages.isEmpty { intro }
                    ForEach($chat.messages) { $m in
                        bubble(m)
                        if let meal = Binding($m.meal) { card(meal, id: m.id) }
                    }
                    if chat.busy { ProgressView().frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 6).accessibilityLabel("Working it out") }
                    if let error = chat.error { problem(error) }
                }
                .padding(16)
            }
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
            .scrollDismissesKeyboard(.interactively)
            .background(Color(.systemGroupedBackground))
            .safeAreaInset(edge: .bottom) { if hasKey { input } }
            .navigationTitle(isToday ? "Today" : date.formatted(.dateTime.weekday(.wide))).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !chat.messages.isEmpty { ToolbarItem(placement: .topBarLeading) { Button("New chat", systemImage: "square.and.pencil", action: restart).disabled(chat.busy) } }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .sheet(isPresented: $keySheet, onDismiss: { hasKey = FoodAI.hasKey }) { AIKeyView() }
        .fullScreenCover(isPresented: $camera) { CameraView(video: false) { shot in if let i = shot.image { attach(i) } }.ignoresSafeArea() }
        .photosPicker(isPresented: $library, selection: $picks, maxSelectionCount: max(1, FoodChat.maxPhotos - photos.count), matching: .images)
        .onChange(of: picks) { _, new in if !new.isEmpty { picks = []; Task { await load(new) } } }
        .alert("Couldn't open that photo", isPresented: $photoFailed) {} message: { Text("Check your connection if it's stored in iCloud, then try again.") }
        .onAppear { typing = hasKey }
    }

    private var intro: some View {
        VStack(spacing: 14) {
            Image(systemName: "fork.knife").font(.system(size: 44)).foregroundStyle(Color.food)
            Text("“A piece of frozen salmon, a little rice with spinach, and some green beans.”").font(.title3)
            Text("Add a photo if you like. Rough amounts are fine, but estimates can easily be 20% off.").font(.footnote).foregroundStyle(.secondary)
            if !hasKey { Button("Add AI key") { keySheet = true }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).padding(.top, 8) }
        }
        .multilineTextAlignment(.center).padding(.horizontal, 20).padding(.vertical, 36)
    }

    @ViewBuilder private func bubble(_ m: FoodChat.Message) -> some View {
        if !m.photos.isEmpty {
            HStack(spacing: 6) {
                ForEach(m.photos) { p in
                    let edge: CGFloat = m.photos.count == 1 ? 200 : m.photos.count == 2 ? 130 : 76
                    Image(uiImage: p.image).resizable().scaledToFill().frame(width: edge, height: edge).clipShape(.rect(cornerRadius: 20)).accessibilityLabel("Your photo")
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        if !m.text.isEmpty { words(m) }
    }

    private func words(_ m: FoodChat.Message) -> some View {
        Text(m.text)
            .foregroundStyle(m.mine ? Color.white : Color.primary)
            .padding(.horizontal, 16).padding(.vertical, 11)
            .background(m.mine ? Color.brand : Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: m.mine ? .trailing : .leading)
            .padding(m.mine ? .leading : .trailing, 48)
    }

    private func card(_ meal: Binding<FoodChat.Meal>, id: FoodChat.Message.ID) -> some View {
        let m = meal.wrappedValue
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(m.rows.sum(\.kcal).whole).font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                Text("kcal").foregroundStyle(.secondary)
                Spacer()
                Text("\(m.rows.sum(\.protein_g).whole) g protein").font(.subheadline).foregroundStyle(Color.protein)
            }
            ForEach(meal.rows) { row in
                Divider()
                FoodRowView(row: row, locked: m.replaced || m.inDiary)
            }
            if m.replaced {
                Text("Replaced below").font(.footnote).foregroundStyle(.secondary)
            } else if m.inDiary {
                Label("In your diary", systemImage: "checkmark.circle.fill").bold().foregroundStyle(Color.brand).frame(maxWidth: .infinity).padding(.vertical, 8)
            } else {
                Button { withAnimation { chat.add(id, on: date, in: context) } } label: {
                    Text(m.liveEntry == nil ? "Add" : "Update").bold().frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                if isToday { Text(after(m)).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity) }
            }
        }
        .card()
        .opacity(m.replaced ? 0.45 : 1)
    }

    private func after(_ m: FoodChat.Meal) -> String {
        let left = coach.left + (m.liveEntry?.kcal ?? 0) - m.rows.sum(\.kcal)
        return left >= 0 ? "Leaves \(left.whole) kcal today" : "\((-left).whole) kcal over today"
    }

    private func problem(_ error: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(error)
            if chat.canRetry { Button("Try again") { Task { await chat.answer() } } }
            Button("Change AI key") { keySheet = true }
        }
        .card()
    }

    private var input: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !photos.isEmpty || loading { attached }
            inputRow
        }
        .padding(.horizontal, 12).padding(.vertical, 8).background(.bar)
    }

    private var attached: some View {
        HStack(spacing: 10) {
            ForEach(photos) { p in
                Image(uiImage: p.image).resizable().scaledToFill().frame(width: 64, height: 64).clipShape(.rect(cornerRadius: 14)).accessibilityLabel("Attached photo")
                    .overlay(alignment: .topTrailing) {
                        Button { withAnimation { photos.removeAll { $0.id == p.id } } } label: {
                            Image(systemName: "xmark.circle.fill").font(.title3).symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.6)).padding(3)
                        }
                        .accessibilityLabel("Remove photo")
                    }
            }
            if loading { ProgressView().frame(width: 64, height: 64) }
        }
    }

    private func attach(_ i: UIImage) {
        guard photos.count < FoodChat.maxPhotos, let p = FoodChat.Photo(i) else { return }
        photos.append(p)
    }

    private func load(_ items: [PhotosPickerItem]) async {
        loading = true
        defer { loading = false }
        for item in items {
            if let d = try? await item.loadTransferable(type: Data.self), let i = UIImage(data: d) { attach(i) } else { photoFailed = true }
        }
    }

    private var inputRow: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Menu {
                Button("Photo library", systemImage: "photo.on.rectangle") { library = true }
                if CameraView.available { Button("Take photo", systemImage: "camera") { camera = true } }
            } label: {
                Image(systemName: "plus").font(.body.bold()).foregroundStyle(Color.brand).frame(width: 36, height: 36).background(Color.brand.opacity(0.15), in: .circle)
            }
            .disabled(photos.count >= FoodChat.maxPhotos).accessibilityLabel("Add photo").padding(.bottom, 4)
            TextField("What did you eat?", text: $draft, axis: .vertical).lineLimit(1...5).focused($typing)
                .padding(.horizontal, 16).padding(.vertical, 11)
                .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
            Button {
                let t = draft, p = photos
                draft = ""; photos = []; typing = false // makes room for the answer
                Task { await chat.send(t, photos: p) }
            } label: { Image(systemName: "arrow.up.circle.fill").font(.system(size: 36)) }
                .disabled(chat.busy || loading || (photos.isEmpty && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                .accessibilityLabel("Send").padding(.bottom, 3)
        }
    }
}
