import SwiftUI
import UIKit

enum RemoteCommand {
    case playPause
    case openOptions
    /// -1 for back, 1 for forward. `repeats` counts up while the button is held.
    case skip(direction: Int, repeats: Int)
}

/// Full-screen focus target that turns Siri Remote presses into commands.
/// Menu/Back isn't handled here, so it reaches the navigation stack.
struct RemoteInputView: UIViewRepresentable {
    let isActive: Bool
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
        if view.isActive != isActive {
            view.isActive = isActive
        }
    }

    static func dismantleUIView(_ view: InputView, coordinator: ()) {
        view.stopRepeating()
    }

    final class InputView: UIView {
        var onCommand: (RemoteCommand) -> Void = { _ in }
        var isActive = true {
            didSet {
                if !isActive { stopRepeating() }
                setNeedsFocusUpdate()
            }
        }
        private var repeatTimer: Timer?

        override var canBecomeFocused: Bool { isActive }

        override init(frame: CGRect) {
            super.init(frame: frame)
            for direction in [UISwipeGestureRecognizer.Direction.down, .up] {
                let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped))
                swipe.direction = direction
                addGestureRecognizer(swipe)
            }
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        @objc private func swiped() {
            if isActive { onCommand(.openOptions) }
        }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            var unhandled = Set<UIPress>()
            for press in presses {
                switch press.type {
                case .playPause, .select: onCommand(.playPause)
                case .upArrow, .downArrow: onCommand(.openOptions)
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
            onCommand(.skip(direction: direction, repeats: 0))
            var repeats = 0
            repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
                repeats += 1
                self?.onCommand(.skip(direction: direction, repeats: repeats))
            }
        }

        func stopRepeating() {
            repeatTimer?.invalidate()
            repeatTimer = nil
        }
    }
}
