import SwiftUI

/// The page of one film: artwork, details, play buttons and similar films.
struct MovieDetailView: View {
    @EnvironmentObject private var store: PlaylistStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var catalog: Catalog
    @EnvironmentObject private var player: PlayerCoordinator

    private let channel: Channel
    @State private var info: MediaInfo?
    @State private var related: [Channel] = []

    init(channel: Channel) {
        self.channel = channel
    }

    private var progress: LibraryStore.Progress? { library.progress(for: channel) }
    private var isWatched: Bool { library.isWatched(channel) }
    private var isFavorite: Bool { library.isFavorite(channel) }

    private var posterWidth: CGFloat {
        if Platform.isTV { return 400 }
        return Platform.isPad ? 260 : 190
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Platform.isTV ? 50 : 24) {
                header
                    .screenPadding()
                if !related.isEmpty {
                    ShelfRow(String(localized: "More like this"), icon: "square.stack", items: related) { item in
                        ChannelTile(channel: item, style: .poster)
                    }
                }
            }
            .padding(.vertical, Platform.isTV ? 40 : 16)
        }
        .background(alignment: .top) { backdrop }
        .navigationTitle(Platform.isTV ? "" : channel.name)
        .inlineTitle()
        .task(id: channel.id) { await loadInfo() }
        .task(id: RelatedKey(id: channel.id, revision: catalog.revision)) { await loadRelated() }
    }

    private struct RelatedKey: Hashable {
        let id: String
        let revision: Int
    }

    // MARK: Layout

    @ViewBuilder
    private var header: some View {
        if Platform.isPhone {
            VStack(alignment: .center, spacing: 18) {
                poster
                details
            }
        } else {
            HStack(alignment: .top, spacing: Platform.isTV ? 60 : 28) {
                poster
                details
            }
        }
    }

    private var poster: some View {
        AsyncImage(url: info?.cover ?? channel.logo) { phase in
            if let image = phase.image {
                image
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.white.opacity(0.08)
                    Image(systemName: "film")
                        .font(.system(size: posterWidth * 0.25))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: posterWidth, height: posterWidth * 1.5)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
        .shadow(radius: 12)
        .accessibilityHidden(true)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: Platform.isTV ? 22 : 12) {
            Text(channel.name)
                .font(Platform.isPhone ? .title2 : .largeTitle)
                .bold()
                .lineLimit(3)

            if !metaLine.isEmpty {
                Text(metaLine)
                    .font(Platform.isTV ? .headline : .subheadline)
                    .foregroundStyle(.secondary)
            }

            if isWatched {
                Label("Watched", systemImage: "checkmark.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if let progress = progress {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: progress.fraction)
                    Text("\(Self.clock(progress.position)) of \(Self.clock(progress.duration))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: Platform.isPhone ? .infinity : 500)
            }

            actions
                .tvFocusSection()

            if let plot = info?.plot, !plot.isEmpty {
                Text(plot)
                    .font(.body)
                    .lineLimit(Platform.isTV ? 7 : nil)
            }

            if let director = info?.director, !director.isEmpty {
                factRow(String(localized: "Director"), director)
            }
            if let cast = info?.cast, !cast.isEmpty {
                factRow(String(localized: "Cast"), cast)
            }
            if !channel.group.isEmpty {
                factRow(String(localized: "Group"), channel.group)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func factRow(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(Platform.isTV ? .body : .subheadline)
                .lineLimit(3)
        }
    }

    @ViewBuilder
    private var actions: some View {
        if Platform.isPhone {
            VStack(spacing: 10) {
                playButton
                restartButton
                HStack(spacing: 10) {
                    favoriteButton
                    watchedButton
                }
            }
        } else {
            VStack(alignment: .leading, spacing: Platform.isTV ? 20 : 10) {
                HStack(spacing: Platform.isTV ? 24 : 12) {
                    playButton
                    restartButton
                }
                HStack(spacing: Platform.isTV ? 24 : 12) {
                    favoriteButton
                    watchedButton
                }
            }
        }
    }

    private var playButton: some View {
        Button {
            player.play(channel)
        } label: {
            Label(progress == nil ? String(localized: "Play") : String(localized: "Resume"),
                  systemImage: "play.fill")
                .frame(maxWidth: Platform.isPhone ? .infinity : nil)
        }
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier("movie-play")
    }

    @ViewBuilder
    private var restartButton: some View {
        if progress != nil {
            Button {
                library.clearProgress(channel)
                player.play(channel)
            } label: {
                Label("Start from the beginning", systemImage: "arrow.counterclockwise")
                    .frame(maxWidth: Platform.isPhone ? .infinity : nil)
            }
            .buttonStyle(.bordered)
        }
    }

    private var favoriteButton: some View {
        Button {
            library.toggleFavorite(channel)
        } label: {
            Label(isFavorite ? String(localized: "Remove favorite") : String(localized: "Favorite"),
                  systemImage: isFavorite ? "heart.fill" : "heart")
                .frame(maxWidth: Platform.isPhone ? .infinity : nil)
        }
        .buttonStyle(.bordered)
    }

    private var watchedButton: some View {
        Button {
            if isWatched {
                library.setWatched(channel, false)
            } else {
                library.finish(channel)
            }
        } label: {
            Label(isWatched ? String(localized: "Mark unwatched") : String(localized: "Mark watched"),
                  systemImage: isWatched ? "checkmark.circle.fill" : "checkmark.circle")
                .frame(maxWidth: Platform.isPhone ? .infinity : nil)
        }
        .buttonStyle(.bordered)
    }

    @ViewBuilder
    private var backdrop: some View {
        if let url = info?.backdrop {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: Platform.isTV ? 700 : 360)
            .clipped()
            .opacity(0.22)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    // MARK: Data

    private var metaLine: String {
        var parts: [String] = []
        if let year = info?.year, !year.isEmpty { parts.append(year) }
        if let duration = info?.duration, !duration.isEmpty { parts.append(duration) }
        if let genre = info?.genre, !genre.isEmpty { parts.append(genre) }
        if let rating = info?.rating, !rating.isEmpty, rating != "0" { parts.append("★ " + rating) }
        return parts.joined(separator: " · ")
    }

    @MainActor
    private func loadInfo() async {
        let found = await XtreamInfo.movie(channel, playlistURL: store.shownURL)
        if Task.isCancelled { return }
        info = found
    }

    /// Up to 20 other films of the same group.
    @MainActor
    private func loadRelated() async {
        let movies = catalog.snapshot.movies
        let current = channel
        let picked: [Channel] = await Task.detached(priority: .utility) { () -> [Channel] in
            var result: [Channel] = []
            for movie in movies where movie.group == current.group && movie.id != current.id {
                result.append(movie)
                if result.count >= 20 { break }
            }
            return result
        }.value
        if Task.isCancelled { return }
        related = picked
    }

    /// Milliseconds as 1:02:03 or 2:03.
    private static func clock(_ milliseconds: Int) -> String {
        let total = max(milliseconds, 0) / 1000
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}
