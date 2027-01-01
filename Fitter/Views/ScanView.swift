import AVFoundation
import SwiftData
import SwiftUI
import VisionKit

/// Barcode → product → how much of it you ate → saved.
struct ScanSheet: View {
    var date: Date
    /// The product isn't known: read the label from photos instead.
    var onPhotos: () -> Void
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var camera = false
    @State private var code = ""
    @State private var busy = false
    @State private var error: String?
    @State private var product: Product?
    @State private var amount: Double?
    @State private var eaten: Double?
    @State private var pieces: Double?
    @State private var pack: Double?

    private var ratio: Double { (amount ?? 0) / 100 }

    var body: some View {
        NavigationStack {
            Group { if let product { form(product) } else { scan } }
                .navigationTitle(product == nil ? "Scan barcode" : "How much?").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    if let product { ToolbarItem(placement: .confirmationAction) { Button("Save") { save(product) }.disabled(!(1...5000).contains(amount ?? 0)) } }
                }
        }
        .task {
            guard DataScannerViewController.isSupported, await AVCaptureDevice.requestAccess(for: .video) else { return }
            camera = DataScannerViewController.isAvailable
        }
    }

    private var scan: some View {
        Form {
            if busy {
                HStack(spacing: 12) { ProgressView(); Text("Looking it up…").foregroundStyle(.secondary) }
            } else if let error {
                Section {
                    Text(error)
                    Button("Take photos of the label") { onPhotos() }
                    Button("Try again") { self.error = nil }
                }
            } else if camera {
                BarcodeCamera { c in Task { await look(c) } }.frame(height: 300).listRowInsets(EdgeInsets())
            }
            Section {
                HStack {
                    TextField("Barcode number", text: $code).keyboardType(.numberPad)
                    Button("Find") { Task { await look(code) } }.disabled(busy || !FoodFacts.valid(code))
                }
            } footer: {
                Text("\(camera ? "Hold the barcode in the picture, or type" : "Type") the number under it. Only that number is sent, to the free database Open Food Facts.")
            }
        }
    }

    private func form(_ p: Product) -> some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(p.name).font(.headline)
                    if !p.brand.isEmpty, p.brand != p.name { Text(p.brand).font(.footnote).foregroundStyle(.secondary) }
                    HStack(alignment: .firstTextBaseline) {
                        Text((p.kcal * ratio).whole).font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                        Text("kcal").foregroundStyle(.secondary)
                        Spacer()
                        Text(p.protein.map { "\(($0 * ratio).whole) g protein" } ?? "Protein not listed").font(.subheadline).foregroundStyle(Color.protein)
                    }
                }
            }
            Section {
                field("Pieces eaten", $eaten)
                field("Pieces in the pack", $pieces)
                field("Pack size in \(p.unit)", $pack)
            } footer: { Text(p.servings.map { "One serving is \(p.serving?.short ?? "") \(p.unit), so the pack holds about \($0.whole). If a serving is 2 slices or pieces, change the numbers." } ?? "Ate 1 of 10? Fill in 1 and 10.\(pack == nil ? " The pack size isn't in the database, so copy it from the pack." : "")") }
            Section {
                field("Amount in \(p.unit)", $amount)
                if let s = p.serving { Button("One serving, \(s.whole) \(p.unit)") { set(s, pieces: p.servings == nil ? nil : 1, of: p.servings) } }
                if let pack { Button("Whole pack, \(pack.whole) \(p.unit)") { set(pack, pieces: pieces, of: pieces) } }
            } footer: {
                Text("\(p.kcal.whole) kcal per 100 \(p.unit). From Open Food Facts, filled in by volunteers, so compare it with the label once.")
            }
        }
        .onChange(of: [eaten, pieces, pack]) {
            var mine = p
            mine.pack = pack
            if let e = eaten, let n = pieces, let g = mine.share(eaten: e, of: n) { amount = (g * 10).rounded() / 10 }
        }
    }

    private func field(_ name: String, _ value: Binding<Double?>) -> some View {
        LabeledContent(name) { TextField(name, value: value, format: .number, prompt: Text("–")).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
    }

    private func set(_ v: Double, pieces n: Double?, of all: Double?) { eaten = n; pieces = all; withAnimation { amount = v } }

    private func look(_ c: String) async {
        guard !busy, FoodFacts.valid(c) else { return }
        code = c; busy = true; error = nil
        defer { busy = false }
        do {
            let p = try await FoodFacts.product(c)
            amount = p.usual; pack = p.pack; pieces = p.servings; eaten = pieces == nil ? nil : 1
            withAnimation { product = p }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }

    private func save(_ p: Product) {
        context.insert(FoodEntry(date: date, name: p.name, kcal: p.kcal * ratio, protein: (p.protein ?? 0) * ratio, carbs: (p.carbs ?? 0) * ratio, fat: (p.fat ?? 0) * ratio))
        dismiss()
    }
}

/// Apple's live scanner, food barcodes only.
private struct BarcodeCamera: UIViewControllerRepresentable {
    var onCode: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let c = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8])], isHighlightingEnabled: true)
        c.delegate = context.coordinator
        DispatchQueue.main.async { try? c.startScanning() }
        return c
    }
    func updateUIViewController(_ c: DataScannerViewController, context _: Context) { if !c.isScanning { try? c.startScanning() } }
    static func dismantleUIViewController(_ c: DataScannerViewController, coordinator _: Coordinator) { c.stopScanning() }
    func makeCoordinator() -> Coordinator { Coordinator(onCode) }

    @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        private let onCode: (String) -> Void
        init(_ f: @escaping (String) -> Void) { onCode = f }
        func dataScanner(_: DataScannerViewController, didAdd items: [RecognizedItem], allItems _: [RecognizedItem]) {
            for case .barcode(let b) in items { if let c = b.payloadStringValue, FoodFacts.valid(c) { return onCode(c) } }
        }
    }
}
