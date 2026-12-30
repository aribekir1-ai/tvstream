import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: PlaylistStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var additions: AdditionsStore
    @EnvironmentObject private var catalog: Catalog
    @EnvironmentObject private var player: PlayerCoordinator

    /// Everything the screen shows, worked out once per change instead of in `body`.
    private struct Shelves {
        var continueWatching: [Channel] = []
        var favorites: [Channel] = []
        var recentlyAdded: [Channel] = []
        var recents: [Channel] = []
        var live: [Channel] = []
        var movies: [Channel] = []
        var shows: [Show] = []

        var isEmpty: Bool {
            continueWatching.isEmpty && favorites.isEmpty && recentlyAdded.isEmpty && recents.isEmpty
                && live.isEmpty && movies.isEmpty && shows.isEmpty
        }
    }

    private struct Key: Equatable {
        let catalog: Int
        let library: Int
        let additions: Int
    }

    private static let shelfLimit = 30
    private static let pickLimit = 20

    @State private var shelves = Shelves()

    init() {}

    var body: some View {
        VStack(spacing: 0) {
            UpdateBar(progress: store.progress, isUpdating: store.isLoading)
                .padding(.horizontal, Theme.screenPadding)
            if shelves.isEmpty {
                emptyState
            } else {
                content
            }
        }
        #if os(iOS)
        .navigationTitle("Home")
        #endif
        .task(id: Key(catalog: catalog.revision, library: library.revision, additions: additions.revision)) {
            shelves = makeShelves()
        }
    }

    // MARK: - Content

    private var content: some View {
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: Platform.isTV ? 30 : 26) {
                if let latest = shelves.continueWatching.first {
                    hero(latest)
                }
                ShelfRow(String(localized: "Continue Watching"), icon: "play.circle", items: shelves.continueWatching) { channel in
                    ChannelTile(channel: channel)
                }
                ShelfRow(String(localized: "Favorites"), icon: "star", items: shelves.favorites) { channel in
                    ChannelTile(channel: channel, siblings: shelves.favorites)
                }
                ShelfRow(String(localized: "Recently Added"), icon: "sparkles", items: shelves.recentlyAdded) { channel in
                    ChannelTile(channel: channel)
                }
                ShelfRow(String(localized: "Recent Channels"), icon: "clock", items: shelves.recents) { channel in
                    ChannelTile(channel: channel, siblings: shelves.recents)
                }
                ShelfRow(String(localized: "Live TV"), icon: "tv", items: shelves.live) { channel in
                    ChannelTile(channel: channel, siblings: shelves.live, style: .landscape)
                }
                ShelfRow(String(localized: "Movies"), icon: "film", items: shelves.movies) { channel in
                    ChannelTile(channel: channel, style: .poster)
                }
                ShelfRow(String(localized: "Series"), icon: "rectangle.stack", items: shelves.shows) { show in
                    ShowTile(show: show)
                }
            }
            .padding(.top, Platform.isTV ? 20 : 12)
            .padding(.bottom, 40)
        }
    }

    // MARK: - Hero

    @MainActor private func hero(_ channel: Channel) -> some View {
        let progress = library.progress(for: channel)
        return HStack(alignment: .center, spacing: Platform.isTV ? 50 : 16) {
            heroPoster(channel)
            VStack(alignment: .leading, spacing: Platform.isTV ? 18 : 10) {
                Text("Continue Watching")
                    .font(Platform.isTV ? .callout : .caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Text(channel.name)
                    .font(Platform.isTV ? .title2 : .title3)
                    .fontWeight(.bold)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                if !channel.group.isEmpty {
                    Text(channel.group)
                        .font(Platform.isTV ? .body : .subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let progress, progress.duration > 0 {
                    ProgressView(value: progress.fraction)
                        .frame(maxWidth: Platform.isTV ? 520 : 260)
                    Text(Self.remainingText(progress))
                        .font(Platform.isTV ? .caption : .caption)
                        .foregroundStyle(.secondary)
                }
                Button {
                    player.play(channel, siblings: [])
                } label: {
                    Label("Resume", systemImage: "play.fill")
                        .padding(.horizontal, Platform.isTV ? 20 : 8)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("hero-resume")
            }
            Spacer(minLength: 0)
        }
        .padding(Platform.isTV ? 40 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.white.opacity(0.07),
            in: RoundedRectangle(cornerRadius: Theme.cornerRadius * 1.5, style: .continuous)
        )
        .padding(.horizontal, Theme.screenPadding)
        .tvFocusSection()
    }

    private func heroPoster(_ channel: Channel) -> some View {
        let width: CGFloat = Platform.isTV ? 240 : (Platform.isPad ? 150 : 104)
        return Color.white.opacity(0.08)
            .frame(width: width, height: width * 1.5)
            .overlay {
                if let logo = channel.logo {
                    AsyncImage(url: logo) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else {
                            Image(systemName: "film")
                                .font(.title2)
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Image(systemName: "film")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
    }

    private static func remainingText(_ progress: LibraryStore.Progress) -> String {
        let minutes = max((progress.duration - progress.position) / 60_000, 1)
        return String(localized: "\(minutes) min left")
    }

    // MARK: - Empty

    @ViewBuilder
    private var emptyState: some View {
        if store.isLoading || catalog.isBuilding {
            VStack(spacing: 20) {
                ProgressView()
                Text("Loading your playlist…")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = store.errorMessage, !error.isEmpty {
            EmptyState(
                icon: "wifi.exclamationmark",
                title: String(localized: "The playlist could not be loaded"),
                message: error,
                actionTitle: String(localized: "Try again"),
                action: reload
            )
        } else {
            EmptyState(
                icon: "tv",
                title: String(localized: "Nothing to show yet"),
                message: String(localized: "Your playlist is empty. Check the playlist in Settings, or try loading it again."),
                actionTitle: String(localized: "Try again"),
                action: reload
            )
        }
    }

    @MainActor private func reload() {
        Task { await store.load() }
    }

    // MARK: - Data

    /// Only short prefixes and id lookups, so it is cheap even for huge playlists.
    @MainActor private func makeShelves() -> Shelves {
        let snapshot = catalog.snapshot
        var result = Shelves()
        result.continueWatching = Array(
            catalog.channels(withIDs: library.continueWatching).prefix(Self.shelfLimit)
        )
        result.favorites = Array(catalog.channels(withIDs: library.favorites).prefix(Self.shelfLimit))
        result.recents = Array(catalog.channels(withIDs: library.recents).prefix(Self.shelfLimit))
        // Ask for more than we show: some may sit in hidden groups.
        let newIDs = additions.items.prefix(Self.shelfLimit * 3).map { $0.channel.id }
        result.recentlyAdded = Array(catalog.channels(withIDs: newIDs).prefix(Self.shelfLimit))
        result.live = Array(snapshot.live.prefix(Self.pickLimit))
        result.movies = Array(snapshot.movies.prefix(Self.pickLimit))
        result.shows = Array(snapshot.shows.prefix(Self.pickLimit))
        return result
    }
}
