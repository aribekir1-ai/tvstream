import SwiftUI

/// Asks for a 4-digit PIN with an on-screen number pad, so it works with the remote too.
/// `onSubmit` returns false when the PIN is wrong; the pad then clears and asks again.
struct PINEntryView: View {
    private let title: String
    private let onSubmit: (String) -> Bool
    private let onCancel: () -> Void

    @State private var digits = ""
    @State private var failed = false

    init(title: String, onSubmit: @escaping (String) -> Bool, onCancel: @escaping () -> Void) {
        self.title = title
        self.onSubmit = onSubmit
        self.onCancel = onCancel
    }

    private static let rows: [[String]] = [
        ["1", "2", "3"],
        ["4", "5", "6"],
        ["7", "8", "9"],
        ["delete", "0", "cancel"]
    ]

    #if os(tvOS)
    private let keyWidth: CGFloat = 150
    private let keyHeight: CGFloat = 80
    private let spacing: CGFloat = 24
    #else
    private let keyWidth: CGFloat = 84
    private let keyHeight: CGFloat = 60
    private let spacing: CGFloat = 14
    #endif

    var body: some View {
        VStack(spacing: spacing * 1.5) {
            Text(title)
                .font(.title2)
                .multilineTextAlignment(.center)

            HStack(spacing: spacing) {
                ForEach(0..<4, id: \.self) { index in
                    Image(systemName: index < digits.count ? "circle.fill" : "circle")
                        .font(.title3)
                }
            }
            .accessibilityLabel(Text("\(digits.count) of 4 digits entered"))

            Text(failed ? String(localized: "Wrong PIN. Try again.") : " ")
                .font(.callout)
                .foregroundStyle(.red)

            VStack(spacing: spacing) {
                ForEach(Self.rows, id: \.self) { row in
                    HStack(spacing: spacing) {
                        ForEach(row, id: \.self) { key in
                            keyButton(key)
                        }
                    }
                }
            }
        }
        .padding(spacing * 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func keyButton(_ key: String) -> some View {
        if key == "delete" {
            Button {
                if !digits.isEmpty { digits.removeLast() }
            } label: {
                Image(systemName: "delete.left")
                    .frame(width: keyWidth, height: keyHeight)
            }
            .accessibilityLabel(Text("Delete"))
        } else if key == "cancel" {
            Button {
                onCancel()
            } label: {
                Image(systemName: "xmark")
                    .frame(width: keyWidth, height: keyHeight)
            }
            .accessibilityLabel(Text("Cancel"))
        } else {
            Button {
                press(key)
            } label: {
                Text(key)
                    .font(.title2)
                    .frame(width: keyWidth, height: keyHeight)
            }
            .accessibilityIdentifier("pin-\(key)")
        }
    }

    private func press(_ digit: String) {
        guard digits.count < 4 else { return }
        digits.append(digit)
        guard digits.count == 4 else { return }
        let pin = digits
        digits = ""
        failed = !onSubmit(pin)
    }
}

/// Two steps: choose a PIN, then repeat it.
struct NewPINView: View {
    let onDone: (String) -> Void
    let onCancel: () -> Void

    @State private var first: String?
    @State private var mismatch = false

    var body: some View {
        if let first {
            PINEntryView(
                title: String(localized: "Enter the PIN again"),
                onSubmit: { pin in
                    guard pin == first else { return false }
                    onDone(pin)
                    return true
                },
                onCancel: onCancel
            )
            .id("repeat")
        } else {
            PINEntryView(
                title: String(localized: "Choose a 4-digit PIN"),
                onSubmit: { pin in
                    first = pin
                    return true
                },
                onCancel: onCancel
            )
            .id("choose")
        }
    }
}
