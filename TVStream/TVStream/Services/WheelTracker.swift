import Foundation

/// Turns finger positions on the Siri Remote into wheel turns and slides.
/// Coordinates run from -1 to 1 with up positive; (0, 0) means the finger lifted.
struct WheelTracker {
    enum Movement {
        /// Full turns, clockwise positive, and how fast in turns per second.
        case turn(Double, speed: Double)
        /// Fraction of the pad's width, right positive, and how fast in widths per second.
        case slide(Double, speed: Double)
    }

    private enum Mode { case undecided, wheel, slide }

    /// True while a touch that began on the outer ring lasts.
    private(set) var startedOnRing = false
    private var mode = Mode.undecided
    private var last: (x: Double, y: Double, time: TimeInterval)?
    private var turned = 0.0
    private var moved = (x: 0.0, y: 0.0)
    /// Set once a slide counts, so it can go back past its start.
    private var isSliding = false
    private var slideSpeed = 0.0
    private var isIgnored = false

    /// An arrow was pressed with this touch, so its movement is only the thumb rolling.
    mutating func ignoreTouch() {
        if last != nil { isIgnored = true }
    }

    mutating func move(x: Double, y: Double, time: TimeInterval) -> Movement? {
        guard x != 0 || y != 0 else {
            self = WheelTracker()
            return nil
        }
        let radius = (x * x + y * y).squareRoot()
        defer { last = (x, y, time) }
        if isIgnored { return nil }
        guard let last else {
            startedOnRing = radius > 0.6
            mode = startedOnRing ? .undecided : .slide
            return nil
        }

        // Cutting through the middle is a slide, not a turn.
        if mode == .undecided, radius < 0.4 { mode = .slide }

        if mode == .slide {
            let dx = x - last.x
            moved = (moved.x + dx, moved.y + y - last.y)
            // Ignore a resting thumb and up/down swipes.
            if !isSliding, abs(moved.x) > 0.1, abs(moved.x) > abs(moved.y) { isSliding = true }
            guard isSliding else { return nil }
            // Smoothed, because single readings jump around.
            slideSpeed = slideSpeed * 0.7 + abs(dx / 2) / max(time - last.time, 0.005) * 0.3
            return .slide(dx / 2, speed: slideSpeed)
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
