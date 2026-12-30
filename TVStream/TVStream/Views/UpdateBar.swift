import SwiftUI

/// A thin line across the top of the main screen while the playlist updates. It always
/// takes up the same space, so nothing moves when it comes and goes.
struct UpdateBar: View {
    @ObservedObject var progress: UpdateProgress
    let isUpdating: Bool

    var body: some View {
        ZStack {
            if isUpdating {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Color.secondary.opacity(0.3)
                        if let fraction = progress.fraction {
                            Color.accentColor
                                .frame(width: geometry.size.width * fraction)
                                .animation(.linear(duration: 0.2), value: fraction)
                        } else {
                            sweep(across: geometry.size.width)
                        }
                    }
                }
                .clipShape(Capsule())
                .accessibilityElement()
                .accessibilityLabel(Text("Updating playlist…"))
                .accessibilityIdentifier("update-progress")
            }
        }
        .frame(height: 6)
    }

    /// Shown while there's no size to measure against.
    private func sweep(across width: CGFloat) -> some View {
        TimelineView(.animation) { context in
            let phase = context.date.timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: 1.6) / 1.6
            Color.accentColor
                .frame(width: width * 0.25)
                .offset(x: width * (phase * 1.25 - 0.25))
        }
    }
}
