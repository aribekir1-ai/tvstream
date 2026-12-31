import SwiftUI

/// Shown when a stream doesn't play: the reason, what to do, and all technical details.
struct FailureView: View {
    let name: String
    /// What the player said, until the check is done.
    let message: String
    /// nil while the reason is still being looked for.
    let report: StreamReport?
    let onRetry: () -> Void
    let onBack: () -> Void

    @State private var showDetails = false

    var body: some View {
        Group {
            if showDetails, let report {
                FailureDetailsView(name: name, message: message, report: report) { showDetails = false }
            } else {
                summary
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
        #if DEBUG
        .onChange(of: report) { _, found in
            // Lets the simulator check take a picture of the details.
            if found != nil, UserDefaults.standard.bool(forKey: "debugDetails") { showDetails = true }
        }
        #endif
    }

    private var summary: some View {
        VStack(spacing: Platform.isTV ? 30 : 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: Platform.isTV ? 80 : 40))
            Text(name)
                .font(Platform.isTV ? .title3 : .headline)
                .lineLimit(2)
            Text(report?.reason ?? message)
                .font(Platform.isTV ? .headline : .body)
                .accessibilityIdentifier("failure-reason")
            if let report {
                if let advice = report.advice {
                    Text(advice)
                        .font(Platform.isTV ? .body : .subheadline)
                        .foregroundStyle(.secondary)
                }
            } else {
                HStack(spacing: 14) {
                    ProgressView()
                    Text("Finding out why…").foregroundStyle(.secondary)
                }
            }
            HStack(spacing: Platform.isTV ? 30 : 12) {
                Button("Try again", action: onRetry)
                Button("Details") { showDetails = true }
                    .disabled(report == nil)
                    .accessibilityIdentifier("failure-details")
                Button("Back", action: onBack)
            }
            .buttonStyle(.bordered)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: Platform.isTV ? 1200 : 560)
        .padding(Platform.isTV ? 60 : 24)
    }
}

private struct FailureDetailsView: View {
    let name: String
    let message: String
    let report: StreamReport
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Platform.isTV ? 24 : 10) {
            HStack {
                Text("Details").font(Platform.isTV ? .title2 : .headline)
                Spacer()
                Button("Close", action: onClose)
                    .accessibilityIdentifier("failure-close")
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Platform.isTV ? 6 : 8) {
                    row(String(localized: "Title"), name)
                    row(String(localized: "Reason"), report.reason)
                    row(String(localized: "Player"), message)
                    ForEach(Array(report.facts.enumerated()), id: \.offset) { _, fact in
                        row(fact.title, fact.value)
                    }
                    if !report.log.isEmpty {
                        Text("Player messages")
                            .font(.headline)
                            .padding(.top, 16)
                        // Numbered apart from the facts above: rows with equal IDs disappear.
                        ForEach(report.log.indices.map { $0 + 1000 }, id: \.self) { row in
                            DetailRow(title: nil, value: report.log[row - 1000])
                        }
                    }
                }
                .padding(.vertical, 12)
            }
        }
        .padding(.horizontal, Platform.isTV ? 90 : 24)
        .padding(.vertical, Platform.isTV ? 60 : 24)
        .onExit(perform: onClose)
    }

    private func row(_ title: String, _ value: String) -> some View {
        DetailRow(title: title, value: value)
    }
}

/// On Apple TV every row takes focus, because that is how the remote scrolls.
private struct DetailRow: View {
    let title: String?
    let value: String
    @FocusState private var isFocused: Bool

    private var rowFont: Font { Platform.isTV ? .callout : .footnote }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            if let title {
                Text(title)
                    .font(rowFont)
                    .foregroundStyle(.secondary)
                    .frame(width: Platform.isTV ? 380 : 120, alignment: .leading)
            }
            Text(value)
                .font(title == nil ? Font.system(.caption, design: .monospaced) : rowFont)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Platform.isTV ? 16 : 0)
        .padding(.vertical, Platform.isTV ? 8 : 0)
        .background(.white.opacity(isFocused ? 0.18 : 0), in: RoundedRectangle(cornerRadius: 10))
        #if os(tvOS)
        .focusable()
        .focused($isFocused)
        #endif
    }
}
