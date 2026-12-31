import SwiftUI

/// The page of one series: details, "play next episode", seasons and episodes.
struct ShowDetailView: View {
    @EnvironmentObject private var store: PlaylistStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerCoordinator

    private let show: Show
    @State private var info: MediaInfo?
    @State private var pickedSeason: Int?

    init(show: Show) {
        self.show = show
    }

    private var posterWidth: CGFloat {
        if Platform.isTV { return 360 }
        return Platform.isPad ? 240 : 170
    }

    /// The episode to continue with: one in progress, else the first unwatched, else the first.
    private var nextEpisode: ShowEpisode? {
        if let started = show.episodes.first(where: { library.progress(for: $0.channel) != nil }) {
            return started
        }
        if let fresh = show.episodes.first(where: { !library.isWatched($0.channel) }) {
            return fresh
        }
        return show.episodes.first
    }

    private var season: Int {
        if let picked = pickedSeason, show.seasons.contains(picked) { return picked }
        return nextEpisode?.season ?? show.seasons.first ?? 1
    }

    private var isFavorite: Bool {
        guard let first = show.episodes.first else { return false }
        return library.isFavorite(first.channel)
    }

    var body: some View {
        let shownSeason = season
        let episodes = show.episodes(inSeason: shownSeason)
        return ScrollView {
            VStack(alignment: .leading, spacing: Platform.isTV ? 40 : 20) {
                header
                if show.seasons.count > 1 {
                    seasonPicker(selected: shownSeason)
                }
                seasonTitle(shownSeason, episodes: episodes)
                LazyVStack(alignment: .leading, spacing: Platform.isTV ? 16 : 6) {
                    ForEach(episodes) { episode in
                        episodeRow(episode)
                    }
                }
                .tvFocusSection()
            }
            .screenPadding()
            .padding(.vertical, Platform.isTV ? 40 : 16)
        }
        .background(alignment: .top) { backdrop }
        .navigationTitle(Platform.isTV ? "" : show.title)
        .inlineTitle()
        .task(id: show.id) { await loadInfo() }
    }

    // MARK: Header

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
        AsyncImage(url: info?.cover ?? show.logo) { phase in
            if let image = phase.image {
                image
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.white.opacity(0.08)
                    Image(systemName: "tv")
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
            Text(show.title)
                .font(Platform.isPhone ? .title2 : .largeTitle)
                .bold()
                .lineLimit(3)

            Text(metaLine)
                .font(Platform.isTV ? .headline : .subheadline)
                .foregroundStyle(.secondary)

            actions
                .tvFocusSection()

            if let plot = info?.plot, !plot.isEmpty {
                Text(plot)
                    .font(.body)
                    .lineLimit(Platform.isTV ? 6 : nil)
            }
            if let director = info?.director, !director.isEmpty {
                factRow(String(localized: "Director"), director)
            }
            if let cast = info?.cast, !cast.isEmpty {
                factRow(String(localized: "Cast"), cast)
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
                playNextButton
                favoriteButton
            }
        } else {
            HStack(spacing: Platform.isTV ? 24 : 12) {
                playNextButton
                favoriteButton
            }
        }
    }

    @ViewBuilder
    private var playNextButton: some View {
        if let episode = nextEpisode {
            Button {
                play(episode)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "play.fill")
                    VStack(alignment: .leading, spacing: 2) {
                        if library.progress(for: episode.channel) != nil {
                            Text("Continue watching")
                        } else {
                            Text("Play next episode")
                        }
                        Text("Season \(episode.season) · Episode \(episode.number)")
                            .font(.caption)
                            .opacity(0.8)
                    }
                }
                .frame(maxWidth: Platform.isPhone ? .infinity : nil)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("show-play-next")
        }
    }

    @ViewBuilder
    private var favoriteButton: some View {
        if let first = show.episodes.first {
            Button {
                library.toggleFavorite(first.channel)
            } label: {
                Label(isFavorite ? String(localized: "Remove favorite") : String(localized: "Favorite"),
                      systemImage: isFavorite ? "heart.fill" : "heart")
                    .frame(maxWidth: Platform.isPhone ? .infinity : nil)
            }
            .buttonStyle(.bordered)
        }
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

    // MARK: Seasons and episodes

    private func seasonPicker(selected: Int) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Platform.isTV ? 20 : 8) {
                ForEach(show.seasons, id: \.self) { number in
                    if number == selected {
                        Button {
                            pickedSeason = number
                        } label: {
                            Text("Season \(number)")
                        }
                        .buttonStyle(.borderedProminent)
                    } else {
                        Button {
                            pickedSeason = number
                        } label: {
                            Text("Season \(number)")
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .padding(.vertical, Platform.isTV ? 20 : 4)
        }
        .tvFocusSection()
    }

    private func seasonTitle(_ number: Int, episodes: [ShowEpisode]) -> some View {
        let allWatched = !episodes.isEmpty && episodes.allSatisfy { library.isWatched($0.channel) }
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Season \(number)")
                    .font(Platform.isTV ? .title2 : .title3)
                    .bold()
                Text("\(episodes.count) episodes")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button {
                for episode in episodes {
                    if allWatched {
                        library.setWatched(episode.channel, false)
                    } else {
                        library.finish(episode.channel)
                    }
                }
            } label: {
                Label(allWatched ? String(localized: "Mark season as unwatched") : String(localized: "Mark season as watched"),
                      systemImage: allWatched ? "checkmark.circle.fill" : "checkmark.circle")
            }
            .buttonStyle(.bordered)
        }
        .tvFocusSection()
    }

    private func episodeRow(_ episode: ShowEpisode) -> some View {
        let progress = library.progress(for: episode.channel)
        let watched = library.isWatched(episode.channel)
        return Button {
            play(episode)
        } label: {
            HStack(spacing: Platform.isTV ? 24 : 12) {
                Text("\(episode.number)")
                    .font(Platform.isTV ? .title3 : .headline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(minWidth: Platform.isTV ? 70 : 36)

                VStack(alignment: .leading, spacing: 6) {
                    Text(episode.channel.name)
                        .font(Platform.isTV ? .body : .subheadline)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let progress = progress {
                        ProgressView(value: progress.fraction)
                            .frame(maxWidth: 320)
                    }
                }

                Spacer(minLength: 0)

                VideoLength(channel: episode.channel)
                    .font(Platform.isTV ? .callout : .footnote)
                    .foregroundStyle(.secondary)

                if watched {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(Text("Watched"))
                } else if progress != nil {
                    Image(systemName: "play.circle")
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(Text("In progress"))
                }
            }
            .padding(.vertical, Platform.isTV ? 10 : 10)
            .padding(.horizontal, Platform.isTV ? 10 : 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(EpisodeRowBackground())
        }
        .modifier(EpisodeRowButtonStyle())
        .accessibilityIdentifier("channel-\(episode.channel.name)")
        .contextMenu {
            Button {
                if watched {
                    library.setWatched(episode.channel, false)
                } else {
                    library.finish(episode.channel)
                }
            } label: {
                Label(watched ? String(localized: "Mark unwatched") : String(localized: "Mark watched"),
                      systemImage: watched ? "circle" : "checkmark.circle")
            }
            if progress != nil {
                Button {
                    library.clearProgress(episode.channel)
                    play(episode)
                } label: {
                    Label("Start from the beginning", systemImage: "arrow.counterclockwise")
                }
            }
            Button {
                library.toggleFavorite(episode.channel)
            } label: {
                Label(library.isFavorite(episode.channel) ? String(localized: "Remove favorite") : String(localized: "Favorite"),
                      systemImage: "heart")
            }
        }
    }

    // MARK: Data

    private var metaLine: String {
        var parts: [String] = []
        if let year = info?.year, !year.isEmpty { parts.append(year) }
        if let genre = info?.genre, !genre.isEmpty { parts.append(genre) }
        if let rating = info?.rating, !rating.isEmpty, rating != "0" { parts.append("★ " + rating) }
        if show.seasons.count > 1 {
            parts.append(String(localized: "\(show.seasons.count) seasons"))
        }
        parts.append(String(localized: "\(show.episodes.count) episodes"))
        return parts.joined(separator: " · ")
    }

    private func play(_ episode: ShowEpisode) {
        player.play(episode.channel, siblings: show.episodes.map(\.channel))
    }

    @MainActor
    private func loadInfo() async {
        let found = await XtreamInfo.show(show, playlistURL: store.shownURL)
        if Task.isCancelled { return }
        info = found
    }
}

/// The system button look on Apple TV (it shows focus); a plain row on touch devices.
private struct EpisodeRowButtonStyle: ViewModifier {
    func body(content: Content) -> some View {
        #if os(tvOS)
        content.buttonStyle(.bordered)
        #else
        content.buttonStyle(.plain)
        #endif
    }
}

/// Touch devices get a soft card behind each row; Apple TV already draws one.
private struct EpisodeRowBackground: ViewModifier {
    func body(content: Content) -> some View {
        #if os(tvOS)
        content
        #else
        content
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        #endif
    }
}
