import SwiftData
import SwiftUI

/// Your trainer and nutritionist, in one chat.
struct CompanionView: View {
    var coach: Coach
    @Environment(Health.self) private var health
    @Environment(\.modelContext) private var context
    @State private var chat: Companion?
    @State private var hasKey = FoodAI.hasKey
    @State private var keySheet = false
    @State private var notes = false
    @State private var clearing = false

    var body: some View {
        NavigationStack {
            Group { if let chat { talk(chat) } else { Color(.systemGroupedBackground) } }
                .navigationTitle("Coach").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        if chat?.messages.isEmpty == false { Button("Clear chat", systemImage: "square.and.pencil") { clearing = true }.disabled(chat?.busy == true) }
                    }
                    ToolbarItem(placement: .topBarTrailing) { Button("What I know about you", systemImage: "person.text.rectangle") { notes = true } }
                }
        }
        .onAppear { if chat == nil { chat = Companion(context) }; hasKey = FoodAI.hasKey }
        .sheet(isPresented: $keySheet, onDismiss: { hasKey = FoodAI.hasKey }) { AIKeyView() }
        .sheet(isPresented: $notes) { NotesView { chat?.notesEdited() } }
        .confirmationDialog("Clear this chat?", isPresented: $clearing, titleVisibility: .visible) {
            Button("Clear chat", role: .destructive) { withAnimation { chat?.clear() } }
        } message: { Text("Your diary and what your coach knows about you stay.") }
    }

    private func talk(_ chat: Companion) -> some View {
        ScrollView {
            VStack(spacing: 12) {
                if chat.messages.isEmpty { intro(chat) }
                ForEach(chat.messages) { m in
                    if let d = m.deed { deed(d, m, chat) } else { ChatBubble(text: m.text, mine: m.mine, photos: m.photos) }
                }
                if chat.busy { ProgressView().frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 6).accessibilityLabel("Your coach is thinking") }
                if let e = chat.error, !chat.busy { problem(e, chat) }
            }
            .padding(16)
        }
        .defaultScrollAnchor(chat.messages.isEmpty ? .top : .bottom, for: .initialOffset)
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
        .scrollDismissesKeyboard(.interactively)
        .background(Color(.systemGroupedBackground))
        .safeAreaInset(edge: .bottom) { if hasKey { ChatInput(prompt: "Ask, or tell me what you ate", busy: chat.busy) { say($0, $1, chat) } } }
    }

    private func say(_ text: String, _ photos: [FoodChat.Photo], _ chat: Companion) {
        chat.vitals = .init(health)
        Task { await chat.send(text, photos: photos) }
    }

    private func intro(_ chat: Companion) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "bubble.left.and.text.bubble.right.fill").font(.system(size: 44)).foregroundStyle(.tint).padding(.bottom, 4)
            Text("Your trainer and nutritionist").font(.title2.bold())
            Text("Ask anything, or send a photo of your meal and I'll log it. I know your numbers, and I learn from what you tell me.").foregroundStyle(.secondary)
            if hasKey {
                VStack(spacing: 10) {
                    ForEach(starters, id: \.self) { s in
                        Button { say(s, [], chat) } label: { Text(s).frame(maxWidth: .infinity).padding(.vertical, 6) }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                    }
                }
                .padding(.top, 12)
            } else {
                Button("Add AI key") { keySheet = true }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).padding(.top, 8)
            }
            Text("Each message sends your words, photos and a summary of your Fitter data to Anthropic. AI can be wrong, and it isn't a doctor.").font(.footnote).foregroundStyle(.secondary).padding(.top, 8)
        }
        .multilineTextAlignment(.center).padding(.horizontal, 12).padding(.vertical, 24)
    }

    private var starters: [String] {
        let training = coach.plannedToday != nil && coach.done(coach.now).isEmpty
        return ["What should I eat next?", "How am I really doing?", training ? "Walk me through today's training" : "What can I do better this week?"]
    }

    private func deed(_ d: Companion.Deed, _ m: Companion.Message, _ chat: Companion) -> some View {
        HStack(spacing: 14) {
            Image(systemName: d.symbol).font(.title3).foregroundStyle(d.undone ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.tint)).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(d.title).font(.headline).strikethrough(d.undone)
                Text(d.undone ? "Undone" : d.detail).font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if chat.canUndo(m) { Button("Undo") { withAnimation { chat.undo(m) } }.buttonStyle(.bordered).buttonBorderShape(.capsule).disabled(chat.busy) }
        }
        .card()
    }

    private func problem(_ error: String, _ chat: Companion) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(error)
            if chat.canRetry { Button("Try again") { Task { await chat.answer() } } }
            Button("Change AI key") { keySheet = true }
        }
        .card()
    }
}

/// Everything the coach wrote down. Swipe to delete.
struct NotesView: View {
    @Query(sort: \CoachNote.date, order: .reverse) private var notes: [CoachNote]
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var new = ""
    var edited: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Add something, like “bad left knee”", text: $new, axis: .vertical).onSubmit(add)
                    if !new.trimmingCharacters(in: .whitespaces).isEmpty { Button("Add", action: add) }
                } footer: { Text("Your coach also adds notes by itself while you chat. They stay on this phone and are sent along when you write to your coach.") }
                if !notes.isEmpty {
                    Section("Notes") {
                        ForEach(notes) { Text($0.text) }.onDelete { for i in $0 { context.delete(notes[i]) }; edited() }
                    }
                }
                Section { Text("It can also see your profile, food, weight, measurements, training and weak spots, and today's numbers from Apple Health. It never sees your body photos unless you send one here.").font(.subheadline).foregroundStyle(.secondary) } header: { Text("From the app") }
            }
            .navigationTitle("What I know about you").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func add() {
        let t = String(new.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        guard !t.isEmpty else { return }
        withAnimation { context.insert(CoachNote(text: t)) }
        new = ""
        edited()
    }
}
