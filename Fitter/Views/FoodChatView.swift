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
        .onAppear { typing = hasKey }
    }

    private var intro: some View {
        VStack(spacing: 14) {
            Image(systemName: "fork.knife").font(.system(size: 44)).foregroundStyle(Color.food)
            Text("“A piece of frozen salmon, a little rice with spinach, and some green beans.”").font(.title3)
            Text("Rough amounts are fine. Estimates can easily be 20% off.").font(.footnote).foregroundStyle(.secondary)
            if !hasKey { Button("Add AI key") { keySheet = true }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).padding(.top, 8) }
        }
        .multilineTextAlignment(.center).padding(.horizontal, 20).padding(.vertical, 36)
    }

    private func bubble(_ m: FoodChat.Message) -> some View {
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
        HStack(alignment: .bottom, spacing: 8) {
            TextField("What did you eat?", text: $draft, axis: .vertical).lineLimit(1...5).focused($typing)
                .padding(.horizontal, 16).padding(.vertical, 11)
                .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
            Button {
                let t = draft
                draft = ""; typing = false // makes room for the answer
                Task { await chat.send(t) }
            } label: { Image(systemName: "arrow.up.circle.fill").font(.system(size: 36)) }
                .disabled(chat.busy || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("Send").padding(.bottom, 3)
        }
        .padding(.horizontal, 12).padding(.vertical, 8).background(.bar)
    }
}
