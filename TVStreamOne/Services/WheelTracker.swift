import Foundation

/// Turns finger positions on the Siri Remote into wheel turns and swipes.
/// Coordinates run from -1 to 1 with up positive; (0, 0) means the finger lifted.
struct WheelTracker {
    enum Movement {
        /// Full turns, clockwise positive, and how fast in turns per second.
        case turn(Double, speed: Double)
        /// Fraction of the pad's width, right positive.
        case swipe(Double)
    }

    private enum Mode { case undecided, wheel, swipe }

    /// True while a touch that began on the outer ring lasts.
    private(set) var startedOnRing = false
    private var mode = Mode.undecided
    private var last: (x: Double, y: Double, time: TimeInterval)?
    private var turned = 0.0
    private var moved = (x: 0.0, y: 0.0)

    mutating func move(x: Double, y: Double, time: TimeInterval) -> Movement? {
        guard x != 0 || y != 0 else {
            self = WheelTracker()
            return nil
        }
        let radius = (x * x + y * y).squareRoot()
        defer { last = (x, y, time) }
        guard let last else {
            startedOnRing = radius > 0.6
            mode = startedOnRing ? .undecided : .swipe
            return nil
        }

        // Cutting through the middle is a swipe, not a turn.
        if mode == .undecided, radius < 0.4 { mode = .swipe }

        if mode == .swipe {
            let dx = x - last.x
            moved = (moved.x + dx, moved.y + y - last.y)
            // Ignore a resting thumb and up/down swipes.
            guard abs(moved.x) > 0.2, abs(moved.x) > abs(moved.y) else { return nil }
            return .swipe(dx / 2)
        }

        var delta = atan2(y, x) - atan2(last.y, last.x)
        if delta > .pi { delta -= 2 * .pi }
        if delta < -.pi { delta += 2 * .pi }
        guard radius > 0.35, abs(delta) < 1.5 else { return nil }
        turned += delta
        // About 30 degrees before it counts, so clicking the ring doesn't scrub.
        guard mode == .wheel || abs(turned) > 0.5 else { return nil }
        mode = .wheel
        let turns = -delta / (2 * .pi)
        return .turn(turns, speed: abs(turns) / max(time - last.time, 0.005))
    }
}
