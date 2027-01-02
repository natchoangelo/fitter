import SwiftUI

/// AI costs per month and per feature.
struct SpendingView: View {
    private var spending: Spending { .shared }
    private let now = Spending.key(.now)
    private var past: [String] { spending.months.keys.filter { $0 != now }.sorted(by: >) }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("This month").font(.subheadline).foregroundStyle(.secondary)
                    Text(spending.total(now).usd.dollars).font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
                    Text(answers(spending.total(now).calls)).font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.vertical, 6).accessibilityElement(children: .combine)
                ForEach(Spending.Feature.allCases) { row($0, now) }
            } footer: {
                if let d = spending.since { Text("Counted since \(d.formatted(.dateTime.day().month(.wide).year())).") } else { Text("Counting starts with your next AI answer.") }
            }
            if !past.isEmpty {
                Section("Earlier") {
                    ForEach(past, id: \.self) { m in
                        DisclosureGroup { ForEach(Spending.Feature.allCases) { row($0, m) } } label: {
                            LabeledContent(Spending.start(m).formatted(.dateTime.month(.wide).year()), value: spending.total(m).usd.dollars).monospacedDigit()
                        }
                    }
                }
            }
            Section {
                Link("Open your Anthropic account", destination: URL(string: "https://platform.claude.com")!)
            } footer: {
                Text("Worked out on this phone from what each answer used and Anthropic's prices, before tax. Your Anthropic account has the exact bill, and you can set a monthly limit there.")
            }
        }
        .navigationTitle("AI costs").navigationBarTitleDisplayMode(.inline)
    }

    private func answers(_ n: Int) -> String { n == 1 ? "1 AI answer" : "\(n) AI answers" }

    @ViewBuilder private func row(_ f: Spending.Feature, _ month: String) -> some View {
        let s = spending.sum(f, month)
        if s.calls > 0 {
            LabeledContent {
                Text(s.usd.dollars).monospacedDigit()
            } label: {
                Label { VStack(alignment: .leading, spacing: 2) { Text(f.name); Text("\(answers(s.calls)), about \((s.usd / Double(s.calls)).dollars) each").font(.footnote).foregroundStyle(.secondary) } } icon: { Image(systemName: f.symbol) }
            }
            .accessibilityElement(children: .combine)
        }
    }
}
