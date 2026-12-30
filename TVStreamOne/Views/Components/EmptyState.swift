import SwiftUI

/// A friendly message for a screen with nothing to show, with an optional button.
struct EmptyState: View {
    private let icon: String
    private let title: String
    private let message: String?
    private let actionTitle: String?
    private let action: (() -> Void)?

    init(icon: String, title: String, message: String? = nil, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.icon = icon
        self.title = title
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
    }

    var body: some View {
        VStack(spacing: Platform.isTV ? 24 : 14) {
            Image(systemName: icon)
                .font(.system(size: Platform.isTV ? 90 : 52, weight: .light))
                .foregroundStyle(.secondary)
            Text(title)
                .font(Platform.isTV ? .title2 : .title3)
                .fontWeight(.semibold)
                .multilineTextAlignment(.center)
            if let message, !message.isEmpty {
                Text(message)
                    .font(Platform.isTV ? .body : .subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: Platform.isTV ? 900 : 420)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .padding(.top, 6)
            }
        }
        .padding(Platform.isTV ? 60 : 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
