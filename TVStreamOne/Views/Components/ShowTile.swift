import SwiftUI

/// A poster card for a series. Opens the show's page.
struct ShowTile: View {
    @EnvironmentObject private var library: LibraryStore

    private let show: Show

    init(show: Show) {
        self.show = show
    }

    var body: some View {
        NavigationLink(value: Route.show(show)) {
            MediaCard(
                title: show.title,
                imageURL: show.logo,
                caption: caption,
                isWatched: isWatched,
                style: .poster
            )
        }
        .cardButtonStyle()
        .accessibilityIdentifier("show-\(show.title)")
    }

    private var caption: String {
        let count = show.episodes.count
        return count == 1 ? String(localized: "1 episode") : String(localized: "\(count) episodes")
    }

    /// Long shows are not checked, to keep scrolling smooth.
    @MainActor private var isWatched: Bool {
        guard !show.episodes.isEmpty, show.episodes.count <= 60 else { return false }
        for episode in show.episodes where !library.isWatched(episode.channel) {
            return false
        }
        return true
    }
}
