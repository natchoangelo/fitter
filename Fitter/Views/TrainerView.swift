import SwiftData
import SwiftUI

/// Pick photos → the AI trainer says what to work on → you add it to the plan.
struct TrainerView: View {
    var coach: Coach
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage("atHome") private var home = false
    @Query(sort: \BodyShot.date, order: .reverse) private var allShots: [BodyShot]
    @Query(sort: \TrainerReview.date, order: .reverse) private var reviews: [TrainerReview]
    @State private var picked: [PersistentIdentifier] = []
    @State private var again = false
    @State private var busy = false
    @State private var error: String?
    @State private var hasKey = FoodAI.hasKey
    @State private var keySheet = false
    @State private var detail: Exercise?
    @State private var deleting = false
    @State private var work: Task<Void, Never>?

    private var shots: [BodyShot] { allShots.filter { $0.image != nil } }
    private var adult: Bool { Engine.age(born: coach.profile.born, on: coach.now) >= Trainer.minAge }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let r = reviews.first, let a = r.advice, !again { result(r, a) } else { setup }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Trainer").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !reviews.isEmpty, !again {
                    ToolbarItem(placement: .topBarLeading) { Button("Delete review", systemImage: "trash", role: .destructive) { deleting = true } }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .confirmationDialog("Delete this review?", isPresented: $deleting, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { if let r = reviews.first { context.delete(r) } }
            } message: { Text("Its extra sets leave your plan too.") }
        }
        .sheet(item: $detail) { ExerciseSheet(exercise: $0, coach: coach) }
        .sheet(isPresented: $keySheet, onDismiss: { hasKey = FoodAI.hasKey }) { AIKeyView() }
        .onAppear { if picked.isEmpty, let first = ShotDay.group(shots).first?.primary ?? shots.first { picked = [first.persistentModelID] } }
        .onDisappear { work?.cancel() }
    }

    // MARK: Before

    private var setup: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("What should you work on?").font(.title.bold())
            Text("Pick up to \(Trainer.maxPhotos) photos. Front, side and back in shorts work best.").foregroundStyle(.secondary)
            ScrollView(.horizontal) {
                HStack(spacing: 10) { ForEach(shots) { pick($0) } }
            }
            .scrollIndicators(.hidden)
            if !adult {
                Text("Photo reviews are for adults only.").card()
            } else if !hasKey {
                Button { keySheet = true } label: { Text("Add AI key").bold().frame(maxWidth: .infinity).padding(.vertical, 8) }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
            } else {
                Button { work = Task { await review() } } label: {
                    Group { if busy { HStack(spacing: 10) { ProgressView(); Text("Looking at your photos…") } } else { Text(picked.count == 1 ? "Send 1 photo" : "Send \(picked.count) photos") } }
                        .bold().frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).disabled(busy || picked.isEmpty)
            }
            if let error { Text(error).card() }
            Label {
                Text("This sends the photos you picked, your age, sex, height, weight, measurements and a training summary to Anthropic, which can keep them for 30 days. Your face doesn't need to be in them. Nothing is sent until you tap Send.")
            } icon: { Image(systemName: "lock.fill") }
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(20)
    }

    private func pick(_ s: BodyShot) -> some View {
        let id = s.persistentModelID, on = picked.contains(id)
        return Button {
            if on { picked.removeAll { $0 == id } } else if picked.count < Trainer.maxPhotos { picked.append(id) }
        } label: {
            Thumb(data: s.image, symbol: "figure", edge: 420).frame(width: 120, height: 160)
                .overlay(alignment: .bottomLeading) { Text(s.date.formatted(.dateTime.day().month(.abbreviated))).font(.caption2.bold()).foregroundStyle(.white).padding(8).shadow(radius: 3) }
                .clipShape(.rect(cornerRadius: 16))
                .overlay { if on { RoundedRectangle(cornerRadius: 16).strokeBorder(Color.brand, lineWidth: 3) } }
                .overlay(alignment: .topTrailing) {
                    Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3).symbolRenderingMode(.palette)
                        .foregroundStyle(.white, on ? Color.brand : .white).padding(8).shadow(radius: on ? 0 : 3)
                }
        }
        .buttonStyle(PressStyle()).disabled(busy)
        .accessibilityLabel("Photo from \(s.date.formatted(date: .long, time: .omitted))").accessibilityAddTraits(on ? .isSelected : [])
    }

    private func review() async {
        busy = true; error = nil
        defer { busy = false }
        let photos = shots.filter { picked.contains($0.persistentModelID) }.compactMap { s in
            s.image.flatMap(UIImage.init(data:))?.scaled(maxEdge: 1024).jpegData(compressionQuality: 0.8).map { Trainer.Photo(date: s.date, jpeg: $0) }
        }
        do {
            let a = try await Trainer.review(photos: photos, facts: Trainer.facts(coach, last: reviews.first))
            guard !Task.isCancelled else { return }
            if a.usable {
                context.insert(TrainerReview(advice: a))
                withAnimation { again = false }
            } else {
                error = a.problem.isEmpty ? "These photos don't show enough. Try a full-body one." : a.problem
            }
        } catch is CancellationError {} catch {
            guard !Task.isCancelled else { return }
            if case FoodAIError.refused = error { self.error = "The AI declined these photos. Try one in shorts or sportswear." } else { self.error = error.localizedDescription }
        }
    }

    // MARK: After

    private func result(_ r: TrainerReview, _ a: Advice) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                Text(r.date.formatted(.dateTime.day().month(.wide).year())).font(.footnote).foregroundStyle(.secondary)
                Text(a.summary).font(.title3)
                ForEach(a.strengths, id: \.self) { s in
                    Label { Text(s) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.brand) }.font(.subheadline)
                }
                if let f = a.bodyFat {
                    Divider()
                    HStack { Text("Body fat, by eye"); Spacer(); Text("\(f.lowerBound.whole)–\(f.upperBound.whole) %").font(.system(.body, design: .rounded, weight: .semibold)).monospacedDigit() }
                    if let tape = coach.bodyFat { HStack { Text("By tape measure"); Spacer(); Text("\(tape.one) %").monospacedDigit() }.foregroundStyle(.secondary) }
                }
            }
            .card()
            Text("Work on").font(.title3.bold()).padding(.top, 8)
            ForEach(Array(a.focus.enumerated()), id: \.element.id) { i, p in point(i + 1, p) }
            plan(r, a)
            Button { withAnimation { again = true } } label: { Text("New review").frame(maxWidth: .infinity).padding(.vertical, 8) }
                .buttonStyle(.bordered).buttonBorderShape(.capsule).disabled(shots.isEmpty)
            Text("An opinion from photos, not a medical check. Light and pose change a lot, so once a month is plenty.").font(.footnote).foregroundStyle(.secondary)
        }
        .padding(16)
    }

    private func point(_ n: Int, _ p: Advice.Point) -> some View {
        let moves = Plan.strength.flatMap { home ? $0.home : $0.gym }.filter { p.area.exercises.contains($0) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text("\(n)").font(.footnote.bold()).foregroundStyle(.white).frame(width: 26, height: 26).background(Color.brand, in: .circle)
                Text(p.area.name).font(.headline)
            }
            Text(p.seen).foregroundStyle(.secondary)
            Text(p.how)
            ForEach(Exercise.all.filter { moves.contains($0.id) }) { e in
                Divider()
                Button { detail = e } label: {
                    HStack(spacing: 12) {
                        FigureView(exercise: e, animated: false).frame(width: 48, height: 48)
                        Text(e.name).foregroundStyle(Color.primary)
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .card()
    }

    @ViewBuilder private func plan(_ r: TrainerReview, _ a: Advice) -> some View {
        let names = a.muscles.map { $0.name.lowercased() }.joined(separator: " and ")
        if !a.muscles.isEmpty {
            VStack(spacing: 8) {
                if r.inPlan {
                    Label("In your plan", systemImage: "checkmark.circle.fill").bold().foregroundStyle(Color.brand)
                    Button("Remove") { withAnimation { r.inPlan = false } }.font(.subheadline)
                } else {
                    Button {
                        withAnimation { for other in reviews { other.inPlan = other === r } }
                    } label: { Text("Add to my plan").bold().frame(maxWidth: .infinity).padding(.vertical, 8) }
                        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                }
                Text("One extra set on each \(names) exercise.").font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 8)
        }
    }
}
