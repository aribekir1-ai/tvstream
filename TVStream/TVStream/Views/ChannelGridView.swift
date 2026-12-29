import SwiftUI

struct ChannelGridView: View {
    @EnvironmentObject private var store: PlaylistStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var guide: GuideStore
    @State private var selection = Selection.all
    @State private var query = ""
    /// nil until the first filter pass finishes.
    @State private var visibleChannels: [Channel]?

    enum Selection: Hashable {
        case all, favorites, recents, continueWatching
        case group(String)

        var title: String {
            switch self {
            case .all: return String(localized: "All")
            case .favorites: return String(localized: "Favorites")
            case .recents: return String(localized: "Recent")
            case .continueWatching: return String(localized: "Continue Watching")
            case .group(let name): return name
            }
        }

        var icon: String? {
            switch self {
            case .favorites: return "star.fill"
            case .recents: return "clock"
            case .continueWatching: return "play.circle"
            case .all, .group: return nil
            }
        }
    }

    private var selections: [Selection] {
        var result: [Selection] = [.all]
        if !library.favorites.isEmpty { result.append(.favorites) }
        if !library.continueWatching.isEmpty { result.append(.continueWatching) }
        if !library.recents.isEmpty { result.append(.recents) }
        if store.groups.count > 1 { result += store.groups.map(Selection.group) }
        return result
    }

    private struct FilterKey: Equatable {
        let query: String
        let selection: Selection
        let revision: Int
        let libraryRevision: Int
    }

    private let columns = [GridItem(.adaptive(minimum: 280), spacing: 40)]

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            searchBar

            if selections.count > 1 {
                groupPicker
            }

            if let visibleChannels, visibleChannels.isEmpty {
                Text(query.isEmpty ? "Nothing here yet." : "No channels match your search.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                grid
            }
        }
        .navigationDestination(for: Channel.self) { channel in
            PlayerView(channel: channel, siblings: visibleChannels ?? [])
        }
        .onChange(of: selections) { _, available in
            if !available.contains(selection) { selection = .all }
        }
        .task(id: FilterKey(
            query: query, selection: selection,
            revision: store.revision, libraryRevision: library.revision
        )) {
            var group: String?
            let channels: [Channel]
            switch selection {
            case .all: channels = store.channels
            case .favorites: channels = store.channels(withIDs: library.favorites)
            case .recents: channels = store.channels(withIDs: library.recents)
            case .continueWatching: channels = store.channels(withIDs: library.continueWatching)
            case .group(let name):
                channels = store.channels
                group = name
            }
            let query = query
            // Off the main thread: playlists can hold tens of thousands of entries.
            let result = await Task.detached { [group] in
                Self.filter(channels, query: query, group: group)
            }.value
            if !Task.isCancelled { visibleChannels = result }
        }
    }

    /// Every word must appear in the channel name, ignoring case and accents.
    nonisolated static func filter(_ channels: [Channel], query: String, group: String?) -> [Channel] {
        let words = query.folded.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty || group != nil else { return channels }
        return channels.filter { channel in
            guard group == nil || channel.group == group else { return false }
            guard !words.isEmpty else { return true }
            let name = channel.name.folded
            return words.allSatisfy { name.contains($0) }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 30) {
            TextField("Search channels and videos", text: $query)
                .autocorrectionDisabled()
                .frame(maxWidth: 900)
                .accessibilityIdentifier("search")
            if !query.isEmpty {
                Button("Clear") { query = "" }
            }
            Spacer()
        }
        .padding(.horizontal, 60)
        .focusSection()
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 40) {
                ForEach(visibleChannels ?? []) { channel in
                    NavigationLink(value: channel) {
                        ChannelCard(
                            channel: channel,
                            isFavorite: library.isFavorite(channel),
                            progress: library.progress(for: channel)?.fraction,
                            nowPlaying: guide.nowAndNext(for: channel).now?.title
                        )
                    }
                    .buttonStyle(.card)
                    .contextMenu {
                        Button {
                            library.toggleFavorite(channel)
                        } label: {
                            library.isFavorite(channel)
                                ? Label("Remove from Favorites", systemImage: "star.slash")
                                : Label("Add to Favorites", systemImage: "star")
                        }
                        if library.progress(for: channel) != nil {
                            Button {
                                library.clearProgress(channel)
                            } label: {
                                Label("Start from the beginning", systemImage: "arrow.counterclockwise")
                            }
                        }
                    }
                    .accessibilityIdentifier("channel-\(channel.name)")
                }
            }
            .padding(.horizontal, 60)
            .padding(.vertical, 20)
        }
        .focusSection()
    }

    private var groupPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 20) {
                ForEach(selections, id: \.self) { groupChip($0) }
            }
            .padding(.horizontal, 60)
            .padding(.vertical, 16)
        }
        .focusSection()
    }

    private func groupChip(_ item: Selection) -> some View {
        Button {
            selection = item
        } label: {
            HStack(spacing: 10) {
                if let icon = item.icon { Image(systemName: icon) }
                Text(item.title)
            }
            .font(.callout)
            .padding(.horizontal, 28)
            .padding(.vertical, 14)
        }
        .buttonStyle(.bordered)
        .tint(selection == item ? .accentColor : .secondary)
        .accessibilityIdentifier("group-\(item.title)")
    }
}

private struct ChannelCard: View {
    let channel: Channel
    let isFavorite: Bool
    let progress: Double?
    let nowPlaying: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AsyncImage(url: channel.logo) { image in
                image
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } placeholder: {
                Image(systemName: "tv")
                    .font(.system(size: 44, weight: .thin))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 140, maxHeight: 140)

            Text(channel.name)
                .font(.headline)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            if let progress {
                ProgressView(value: progress).tint(.accentColor)
            }

            Text(nowPlaying ?? channel.group)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .topTrailing) {
            if isFavorite {
                Image(systemName: "star.fill").foregroundStyle(.yellow).padding(20)
            }
        }
    }
}
