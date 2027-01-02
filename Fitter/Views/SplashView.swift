import SwiftUI

/// Opens the app: the rings of the icon draw themselves, then the middle opens onto the screen behind.
struct SplashView: View {
    var done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var tracks = false
    @State private var outer = 0.0
    @State private var inner = 0.0
    @State private var open = 0.0
    @State private var gone = false

    /// Measures of the icon, for rings 200 points wide.
    private let line = 25.0, wide = 175.0, narrow = 104.0, hole = 79.0, zoom = 27.0

    var body: some View {
        ZStack {
            Color("LaunchBackground")
                .overlay { Circle().frame(width: hole * zoom, height: hole * zoom).scaleEffect(open).blendMode(.destinationOut) }
                .compositingGroup()
            ZStack {
                ring(wide, outer, Color(red: 0.22, green: 0.84, blue: 0.58))
                ring(narrow, inner, Color(red: 1, green: 0.62, blue: 0.25))
            }
            .scaleEffect(tracks ? 1 + zoom * open : 0.85)
            .opacity(tracks ? 1 - open * 2 : 0)
        }
        .opacity(gone ? 0 : 1)
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .task { await play() }
    }

    private func ring(_ size: Double, _ part: Double, _ color: Color) -> some View {
        ZStack {
            Circle().stroke(color.opacity(0.2), lineWidth: line)
            // A round end would show as a dot at zero.
            Circle().trim(from: 0, to: part).stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90)).opacity(part > 0 ? 1 : 0)
        }
        .frame(width: size, height: size)
    }

    private func play() async {
        if still {
            tracks = true; outer = 0.78; inner = 0.56
            try? await Task.sleep(for: .seconds(0.5))
            withAnimation(.easeOut(duration: 0.3)) { gone = true } completion: { done() }
            return
        }
        withAnimation(.easeOut(duration: 0.25)) { tracks = true }
        withAnimation(.spring(duration: 0.75, bounce: 0.15).delay(0.1)) { outer = 0.78 }
        withAnimation(.spring(duration: 0.75, bounce: 0.15).delay(0.22)) { inner = 0.56 }
        try? await Task.sleep(for: .seconds(0.95))
        withAnimation(.easeIn(duration: 0.4)) { open = 1 } completion: { done() }
    }
}
