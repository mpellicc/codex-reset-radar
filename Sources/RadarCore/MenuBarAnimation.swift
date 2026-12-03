import Foundation

/// Pure animation curves and state transitions for the menu bar item.
public enum MenuBarAnimation {
    public static let sweepDuration: TimeInterval = 0.65
    public static let bounceDuration: TimeInterval = 0.45
    public static let imminentStepDuration: TimeInterval = 0.5
    public static let hourglassRestDuration: TimeInterval = 1.5
    public static let hourglassTurnDuration: TimeInterval = 0.5

    public struct RingOpacities: Equatable, Sendable {
        public let dot: Double
        public let inner: Double
        public let outer: Double
        public let needle: Double

        public static let full = RingOpacities(dot: 1, inner: 1, outer: 1, needle: 1)

        public init(dot: Double, inner: Double, outer: Double, needle: Double = 1) {
            self.dot = dot
            self.inner = inner
            self.outer = outer
            self.needle = needle
        }
    }

    /// True only when a previously loaded `latest_reset.id` changes to a different non-nil id.
    /// The initial status load is history, not a landing.
    public static func didLand(previousID: String?, currentID: String?) -> Bool {
        guard let previousID, let currentID else { return false }
        return previousID != currentID
    }

    /// Clockwise rotation angle (`0 ... 2π`) for a single eased radar sweep (`progress` in `0 ... 1`).
    public static func sweepAngle(progress: Double) -> Double {
        let t = min(max(progress, 0), 1)
        return 2 * .pi * easeInOutCubic(t)
    }

    /// Scale factor (`1.0` at start and end) for the single bounce when a reset lands.
    public static func bounceScale(progress: Double) -> Double {
        let t = min(max(progress, 0), 1)
        guard t > 0, t < 1 else { return 1 }
        return 1 + 0.22 * sin(t * 2 * .pi) * (1 - t)
    }

    /// Iterative ring illumination from the centre out while a reset is within the reminder lead time.
    public static func imminentOpacities(step: Int) -> RingOpacities {
        let dim = 0.28
        switch ((step % 4) + 4) % 4 {
        case 0: return RingOpacities(dot: 1, inner: dim, outer: dim)
        case 1: return RingOpacities(dot: dim, inner: 1, outer: dim)
        case 2: return RingOpacities(dot: dim, inner: dim, outer: 1)
        default: return .full
        }
    }

    /// Clockwise rotation angle (`0 ... π`) of the past-due hourglass within its repeating rest-and-turn cycle.
    public static func hourglassAngle(elapsed: TimeInterval) -> Double {
        let cycle = hourglassRestDuration + hourglassTurnDuration
        let local = elapsed.truncatingRemainder(dividingBy: cycle)
        guard local > hourglassRestDuration else { return 0 }
        let t = (local - hourglassRestDuration) / hourglassTurnDuration
        return .pi * easeInOutCubic(t)
    }

    private static func easeInOutCubic(_ t: Double) -> Double {
        t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }
}
