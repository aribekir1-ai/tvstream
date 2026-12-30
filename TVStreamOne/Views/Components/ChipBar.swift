import SwiftUI

/// Horizontal filter chips. `nil` means everything.
struct ChipBar: View {
    private let items: [String]
    @Binding private var selection: String?
    private let allTitle: String

    init(items: [String], selection: Binding<String?>, allTitle: String = String(localized: "All")) {
        self.items = items
        self._selection = selection
        self.allTitle = allTitle
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: Platform.isTV ? 20 : 8) {
                chip(allTitle, value: nil)
                ForEach(items, id: \.self) { item in
                    chip(item, value: item)
                }
            }
            .padding(.horizontal, Theme.screenPadding)
            .padding(.vertical, Platform.isTV ? 16 : 4)
        }
        .scrollClipDisabled()
        .frame(height: Platform.isTV ? 100 : 44)
        .tvFocusSection()
    }

    private func chip(_ title: String, value: String?) -> some View {
        Button {
            selection = value
        } label: {
            Text(title).lineLimit(1)
        }
        .buttonStyle(ChipButtonStyle(isSelected: selection == value))
        .accessibilityIdentifier("group-\(title)")
        .accessibilityAddTraits(selection == value ? .isSelected : [])
    }
}

private struct ChipButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        ChipLabel(configuration: configuration, isSelected: isSelected)
    }
}

/// A separate view so it can read the focus state on Apple TV.
private struct ChipLabel: View {
    let configuration: ButtonStyleConfiguration
    let isSelected: Bool
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        configuration.label
            .font(Platform.isTV ? .callout : .subheadline)
            .fontWeight(isSelected ? .semibold : .regular)
            .foregroundStyle(foreground)
            .padding(.horizontal, Platform.isTV ? 28 : 14)
            .padding(.vertical, Platform.isTV ? 14 : 8)
            .background(background, in: Capsule())
            .scaleEffect(isFocused ? 1.08 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }

    private var foreground: Color {
        if isFocused { return .black }
        return isSelected ? .white : .primary
    }

    private var background: Color {
        if isFocused { return .white }
        return isSelected ? Color.accentColor : Color.white.opacity(0.12)
    }
}
