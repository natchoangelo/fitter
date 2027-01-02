import PhotosUI
import SwiftUI

/// Words and up to four photos, for both chats.
struct ChatInput: View {
    var prompt: String
    var busy: Bool
    var startTyping = false
    var send: (String, [FoodChat.Photo]) -> Void
    @State private var draft = ""
    @State private var photos: [FoodChat.Photo] = []
    @State private var picks: [PhotosPickerItem] = []
    @State private var library = false
    @State private var camera = false
    @State private var loading = false
    @State private var photoFailed = false
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !photos.isEmpty || loading { attached }
            inputRow
        }
        .padding(.horizontal, 12).padding(.vertical, 8).background(.bar)
        .fullScreenCover(isPresented: $camera) { CameraView(video: false) { shot in if let i = shot.image { attach(i) } }.ignoresSafeArea() }
        .photosPicker(isPresented: $library, selection: $picks, maxSelectionCount: max(1, FoodChat.maxPhotos - photos.count), matching: .images)
        .onChange(of: picks) { _, new in if !new.isEmpty { picks = []; Task { await load(new) } } }
        .alert("Couldn't open that photo", isPresented: $photoFailed) {} message: { Text("Check your connection if it's stored in iCloud, then try again.") }
        .onAppear { if startTyping { typing = true } }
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
            TextField(prompt, text: $draft, axis: .vertical).lineLimit(1...5).focused($typing)
                .padding(.horizontal, 16).padding(.vertical, 11)
                .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
            Button {
                let t = draft, p = photos
                draft = ""; photos = []; typing = false // makes room for the answer
                send(t, p)
            } label: { Image(systemName: "arrow.up.circle.fill").font(.system(size: 36)) }
                .disabled(busy || loading || (photos.isEmpty && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                .accessibilityLabel("Send").padding(.bottom, 3)
        }
    }
}

struct ChatBubble: View {
    var text: String
    var mine: Bool
    var photos: [FoodChat.Photo] = []

    var body: some View {
        if !photos.isEmpty {
            HStack(spacing: 6) {
                ForEach(photos) { p in
                    let edge: CGFloat = photos.count == 1 ? 200 : photos.count == 2 ? 130 : 76
                    Image(uiImage: p.image).resizable().scaledToFill().frame(width: edge, height: edge).clipShape(.rect(cornerRadius: 20)).accessibilityLabel("Your photo")
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        if !text.isEmpty {
            Text(mine ? AttributedString(text) : Self.styled(text))
                .foregroundStyle(mine ? Color.white : Color.primary)
                .padding(.horizontal, 16).padding(.vertical, 11)
                .background(mine ? Color.brand : Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
                .padding(mine ? .leading : .trailing, 48)
        }
    }

    /// Bold and simple lists. Links stay plain text.
    static func styled(_ s: String) -> AttributedString {
        let dots = s.split(separator: "\n", omittingEmptySubsequences: false).map { $0.hasPrefix("- ") ? "•  " + $0.dropFirst(2) : String($0) }.joined(separator: "\n")
        guard var a = try? AttributedString(markdown: dots, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else { return AttributedString(s) }
        for r in a.runs where r.link != nil { a[r.range].link = nil }
        return a
    }
}
