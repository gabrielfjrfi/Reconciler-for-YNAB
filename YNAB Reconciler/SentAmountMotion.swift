import Foundation

/// Where everything in a row of the card after a send is, some time after the card appeared.
/// Every row moves at the same time.
struct SentAmountMotion: Equatable {
    /// When all is still, in seconds from the card appearing.
    static let duration = 3.425

    /// The amount to show now, in cents.
    let cents: Int
    /// The amount's progress from before to now, 0 to 1. Also moves the main chip's width.
    let progress: Double
    /// How far left of the main chip the gray one is: 0 behind it, 1 beside it.
    let grayDistance: Double
    /// How far above its place the gray chip is: 0 in place, 1 is 16 points.
    let grayLift: Double
    let grayOpacity: Double

    init(from previous: Int, to now: Int, elapsed: TimeInterval) {
        /// A step's progress, 0 to 1.
        func step(from start: TimeInterval, for length: TimeInterval) -> Double {
            min(max((elapsed - start) / length, 0), 1)
        }
        // First a pause, so that the amounts before can be read.
        let come = step(from: 0.45, for: 1.4)
        let leave = step(from: 1.85, for: 0.7875)
        let move = step(from: 1.85, for: 1.575)

        progress = Self.inOut(move)
        cents = previous + Int((Double(now - previous) * progress).rounded())
        if now > previous {
            // Comes down into its place, then slides right into the main chip.
            grayDistance = 1 - Self.inOut(leave)
            grayLift = pow(1 - come, 2)
            grayOpacity = come * min(1, grayDistance * 4)
        } else {
            // Slides out of the main chip to the left, then flies off.
            grayDistance = 1 - pow(1 - come, 3)
            grayLift = pow(leave, 2)
            grayOpacity = min(1, grayDistance * 4) * (1 - grayLift)
        }
    }

    /// Slow at both ends.
    private static func inOut(_ p: Double) -> Double {
        p < 0.5 ? 4 * pow(p, 3) : 1 - pow(2 - 2 * p, 3) / 2
    }
}
