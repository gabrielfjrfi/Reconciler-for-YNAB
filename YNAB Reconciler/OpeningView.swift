import SwiftUI

/// The greeting on the opening screen, by the time on the person's clock.
nonisolated enum Greeting {
    static func text(at date: Date, calendar: Calendar = .current) -> String {
        switch calendar.component(.hour, from: date) {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        default: "Good evening"
        }
    }
}

/// What Reconcile shows before the first refresh: a greeting and how to begin, with no old results.
struct OpeningView: View {
    /// What to do next, or nil while another prompt on the screen says it.
    let hint: String?
    /// The moving arrow, for a hint that is about pulling down.
    let showsArrow: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var greetingSize = 44
    @ScaledMetric(relativeTo: .body) private var hintSize = 18

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Follows the clock while the app stays open on this screen.
            TimelineView(.everyMinute) { context in
                Text(Greeting.text(at: context.date))
                    .font(.system(size: greetingSize, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
            }
            // Larger than this, "afternoon" would break in the middle of the word.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)

            if let hint {
                HStack(spacing: 12) {
                    if showsArrow {
                        PullArrow()
                    }
                    Text(hint)
                        .font(.system(size: hintSize))
                        .foregroundStyle(.white.opacity(0.9))
                }
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A small arrow that moves softly down and back. It stays still with Reduce Motion on.
private struct PullArrow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var size = 36

    var body: some View {
        if reduceMotion {
            arrow
        } else {
            arrow.phaseAnimator([0.0, 5.0]) { content, distance in
                content.offset(y: distance)
            } animation: { _ in
                .easeInOut(duration: 1.3)
            }
        }
    }

    private var arrow: some View {
        Image(systemName: "arrow.down")
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(.white.opacity(0.13), in: Circle())
            .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("Opening") {
    OpeningView(hint: "Pull down to see where you stand", showsArrow: true)
        .padding()
        .frame(maxHeight: .infinity)
        .background(AppGradientBackground())
}
#endif
