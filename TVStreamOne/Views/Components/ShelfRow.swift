import SwiftUI

/// A titled row that scrolls sideways. Draws nothing when there are no items.
struct ShelfRow<Item: Identifiable, Content: View>: View {
    private let title: String
    private let icon: String?
    private let items: [Item]
    private let content: (Item) -> Content

    init(_ title: String, icon: String? = nil, items: [Item], @ViewBuilder content: @escaping (Item) -> Content) {
        self.title = title
        self.icon = icon
        self.items = items
        self.content = content
    }

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Platform.isTV ? 4 : 10) {
                header
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: Theme.gridSpacing) {
                        ForEach(items) { item in
                            content(item)
                        }
                    }
                    .padding(.horizontal, Theme.screenPadding)
                    .padding(.vertical, Platform.isTV ? 28 : 2)
                }
                .scrollClipDisabled()
            }
            .tvFocusSection()
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            if let icon {
                Image(systemName: icon)
                    .foregroundStyle(.secondary)
            }
            Text(title)
                .fontWeight(.semibold)
        }
        .font(Platform.isTV ? .headline : .title3)
        .padding(.horizontal, Theme.screenPadding)
        .accessibilityAddTraits(.isHeader)
    }
}
