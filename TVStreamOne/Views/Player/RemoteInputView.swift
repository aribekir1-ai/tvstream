import GameController
import SwiftUI
import UIKit

#if os(tvOS)
enum RemoteCommand {
    case playPause
    case openOptions
    case hideControls
    /// -1 for back, 1 for forward. `repeats` counts up while the button is held.
    case skip(direction: Int, repeats: Int)
    case wheel(turns: Double, speed: Double)
    /// Fraction of the touch surface's width, and widths per second.
    case slide(Double, speed: Double)
    case cancelScrub
}

/// Full-screen focus target that turns Siri Remote presses into commands.
/// Menu/Back is only handled while scrubbing; otherwise it reaches the navigation stack.
struct RemoteInputView: UIViewRepresentable {
    let isActive: Bool
    let isScrubbing: Bool
    /// Held arrows repeat faster while paused, so the handle glides along the bar.
    let isPaused: Bool
    let status: String
    let onCommand: (RemoteCommand) -> Void

    func makeUIView(context: Context) -> InputView {
        let view = InputView()
        view.isAccessibilityElement = true
        view.accessibilityIdentifier = "player"
        view.accessibilityLabel = "Player"
        return view
    }

    func updateUIView(_ view: InputView, context: Context) {
        view.onCommand = onCommand
        view.accessibilityValue = status
        view.isScrubbing = isScrubbing
        view.isPaused = isPaused
        if view.isActive != isActive {
            view.isActive = isActive
        }
    }

    static func dismantleUIView(_ view: InputView, coordinator: ()) {
        view.stopRepeating()
        view.stopTracking()
    }

    final class InputView: UIView {
        var onCommand: (RemoteCommand) -> Void = { _ in }
        var isActive = true {
            didSet {
                if !isActive { stopRepeating() }
                setNeedsFocusUpdate()
            }
        }
        var isScrubbing = false {
            didSet { cancelRecognizer.isEnabled = isScrubbing }
        }
        var isPaused = false
        private var repeatTimer: Timer?
        private var tracker = WheelTracker()
        private lazy var cancelRecognizer = UITapGestureRecognizer(target: self, action: #selector(cancelled))

        override var canBecomeFocused: Bool { isActive }

        override init(frame: CGRect) {
            super.init(frame: frame)
            for direction in [UISwipeGestureRecognizer.Direction.down, .up] {
                let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))
                swipe.direction = direction
                addGestureRecognizer(swipe)
            }
            cancelRecognizer.allowedPressTypes = [NSNumber(value: UIPress.PressType.menu.rawValue)]
            cancelRecognizer.isEnabled = false
            addGestureRecognizer(cancelRecognizer)

            NotificationCenter.default.addObserver(
                self, selector: #selector(trackControllers), name: .GCControllerDidConnect, object: nil
            )
            trackControllers()
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        @objc private func swiped(_ recognizer: UISwipeGestureRecognizer) {
            // Circling the ring also looks like a swipe down or up.
            if isActive, !isScrubbing, !tracker.startedOnRing {
                onCommand(recognizer.direction == .up ? .hideControls : .openOptions)
            }
        }

        @objc private func cancelled() { onCommand(.cancelScrub) }

        // MARK: Touch surface

        /// UIKit only reports relative movement, so the wheel needs GameController's
        /// absolute finger position.
        @objc private func trackControllers() {
            for controller in GCController.controllers() {
                guard let pad = controller.microGamepad else { continue }
                pad.reportsAbsoluteDpadValues = true
                pad.dpad.valueChangedHandler = { [weak self] _, x, y in
                    self?.touchMoved(x: Double(x), y: Double(y), time: ProcessInfo.processInfo.systemUptime)
                }
            }
        }

        func stopTracking() {
            for controller in GCController.controllers() {
                controller.microGamepad?.dpad.valueChangedHandler = nil
                controller.microGamepad?.reportsAbsoluteDpadValues = false
            }
        }

        private func touchMoved(x: Double, y: Double, time: TimeInterval) {
            guard let movement = tracker.move(x: x, y: y, time: time), isActive else { return }
            switch movement {
            case .turn(let turns, let speed): onCommand(.wheel(turns: turns, speed: speed))
            case .slide(let fraction, let speed): onCommand(.slide(fraction, speed: speed))
            }
        }

        #if DEBUG
        /// The simulator has no touch surface, so UI tests replay a clockwise circle.
        private func simulateWheel() {
            for step in 0...72 {
                let angle = -Double(step) * 2 * .pi / 36
                touchMoved(x: 0.9 * cos(angle), y: 0.9 * sin(angle), time: Double(step) * 0.05)
            }
            touchMoved(x: 0, y: 0, time: 4)
        }

        /// A slow slide across the middle, to the right and a little back.
        private func simulateSlide() {
            var time = 0.0
            for step in Array(0...40) + Array((30..<40).reversed()) {
                touchMoved(x: Double(step) * 0.02 - 0.4, y: 0.01, time: time)
                time += 0.05
            }
            touchMoved(x: 0, y: 0, time: time)
        }
        #endif

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            var unhandled = Set<UIPress>()
            for press in presses {
                switch press.type {
                #if DEBUG
                case .playPause where UserDefaults.standard.bool(forKey: "simulateWheel"): simulateWheel()
                case .playPause where UserDefaults.standard.bool(forKey: "simulateSlide"): simulateSlide()
                #endif
                case .playPause, .select: onCommand(.playPause)
                case .downArrow: onCommand(.openOptions)
                case .upArrow: onCommand(.hideControls)
                case .leftArrow: startRepeating(direction: -1)
                case .rightArrow: startRepeating(direction: 1)
                default: unhandled.insert(press)
                }
            }
            if !unhandled.isEmpty { super.pressesBegan(unhandled, with: event) }
        }

        override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            stopRepeating()
            super.pressesEnded(presses, with: event)
        }

        override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            stopRepeating()
            super.pressesCancelled(presses, with: event)
        }

        private func startRepeating(direction: Int) {
            stopRepeating()
            tracker.ignoreTouch()
            onCommand(.skip(direction: direction, repeats: 0))
            var repeats = 0
            let timer = Timer(
                fire: Date().addingTimeInterval(isPaused ? 0.4 : 0.3),
                interval: isPaused ? 0.1 : 0.3,
                repeats: true
            ) { [weak self] _ in
                repeats += 1
                self?.onCommand(.skip(direction: direction, repeats: repeats))
            }
            RunLoop.main.add(timer, forMode: .common)
            repeatTimer = timer
        }

        func stopRepeating() {
            repeatTimer?.invalidate()
            repeatTimer = nil
        }
    }
}
#endif
