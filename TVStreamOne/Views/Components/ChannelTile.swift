import SwiftUI

/// A card for any playlist entry that does the right thing when chosen:
/// live channel plays, a film opens its page, an episode opens its show's page.
struct ChannelTile: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var catalog: Catalog
    @EnvironmentObject private var player: PlayerCoordinator

    private let channel: Channel
    private let siblings: [Channel]
    private let style: CardStyle?
    private let caption: String?

    init(channel: Channel, siblings: [Channel] = [], style: CardStyle? = nil, caption: String? = nil) {
        self.channel = channel
        self.siblings = siblings
        self.style = style
        self.caption = caption
    }

    var body: some View {
        let kind = ChannelKind(channel)
        Group {
            if let route = route(for: kind) {
                NavigationLink(value: route) { card(kind) }
            } else {
                Button {
                    player.play(channel, siblings: siblings)
                } label: {
                    card(kind)
                }
            }
        }
        .cardButtonStyle()
        .contextMenu { menu(kind) }
        .accessibilityIdentifier("channel-\(channel.name)")
    }

    @MainActor private func route(for kind: ChannelKind) -> Route? {
        switch kind {
        case .channel:
            return nil
        case .video:
            return .movie(channel)
        case .series:
            if let show = catalog.show(containing: channel) {
                return .show(show)
            }
            return nil
        }
    }

    @MainActor private func card(_ kind: ChannelKind) -> some View {
        MediaCard(
            title: channel.name,
            imageURL: channel.logo,
            caption: caption,
            progress: kind == .channel ? nil : library.progress(for: channel)?.fraction,
            isWatched: kind != .channel && library.isWatched(channel),
            isFavorite: library.isFavorite(channel),
            style: style ?? (kind == .channel ? .landscape : .poster),
            lengthOf: kind == .channel ? nil : channel
        )
    }

    @ViewBuilder
    @MainActor private func menu(_ kind: ChannelKind) -> some View {
        Button {
            player.play(channel, siblings: siblings)
        } label: {
            Label("Play", systemImage: "play.fill")
        }
        Button {
            library.toggleFavorite(channel)
        } label: {
            if library.isFavorite(channel) {
                Label("Remove from Favorites", systemImage: "star.slash")
            } else {
                Label("Add to Favorites", systemImage: "star")
            }
        }
        if kind != .channel {
            Button {
                library.setWatched(channel, !library.isWatched(channel))
            } label: {
                if library.isWatched(channel) {
                    Label("Mark as Unwatched", systemImage: "circle")
                } else {
                    Label("Mark as Watched", systemImage: "checkmark.circle")
                }
            }
            if library.progress(for: channel) != nil {
                Button {
                    library.clearProgress(channel)
                    player.play(channel, siblings: siblings)
                } label: {
                    Label("Start from the Beginning", systemImage: "arrow.counterclockwise")
                }
            }
        }
    }
}
