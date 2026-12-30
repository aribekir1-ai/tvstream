import SwiftUI

struct ChannelGridView: View {
    @EnvironmentObject private var store: PlaylistStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var guide: GuideStore
    @EnvironmentObject private var additions: AdditionsStore
    @State private var selection = Selection.all
    /// Narrows Recently Added; nil shows everything.
    @State private var addedKind: ChannelKind?
    @State private var query = ""
    /// nil until the first filter pass finishes.
    @State private var visibleChannels: [Channel]?

    enum Selection: Hashable {
        case all, recentlyAdded, favorites, recents, continueWatching
        case group(String)

        var title: String {
            switch self {
            case .all: return String(localized: "All")
            case .recentlyAdded: return String(localized: "Recently Added")
            case .favorites: return String(localized: "Favorites")
            case .recents: return String(localized: "Recent")
            case .continueWatching: return String(localized: "Continue Watching")
            case .group(let name): return name
            }
        }

        var icon: String? {
            switch self {
            case .recentlyAdded: return "sparkles"
            case .favorites: return "star.fill"
            case .recents: return "clock"
            case .continueWatching: return "play.circle"
            case .all, .group: return nil
            }
        }
    }

    private var selections: [Selection] {
        var result: [Selection] = [.all, .recentlyAdded]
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
        let additionsRevision: Int
        let addedKind: ChannelKind?
    }

    private let columns = [GridItem(.adaptive(minimum: 280), spacing: 40)]

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            searchBar

            groupPicker
            if selection == .recentlyAdded { kindPicker }

            if let visibleChannels, visibleChannels.isEmpty {
                Text(!query.isEmpty ? "No channels match your search."
                     : selection == .recentlyAdded
                     ? "New videos, series and channels will appear here when your playlist is updated."
                     : "Nothing here yet.")
                    .multilineTextAlignment(.center)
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
            revision: store.revision, libraryRevision: library.revision,
            additionsRevision: additions.revision, addedKind: addedKind
        )) {
            var group: String?
            let channels: [Channel]
            switch selection {
            case .all: channels = store.channels
            case .recentlyAdded:
                channels = additions.items
                    .filter { addedKind == nil || $0.kind == addedKind }
                    .map(\.channel)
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
                            isWatched: library.isWatched(channel),
                            added: selection == .recentlyAdded ? additions.dates[channel.id] : nil,
                            nowPlaying: guide.nowAndNext(for: channel).now?.title
                        )
                    }
                    .buttonStyle(.card)
                    .accessibilityValue(library.isWatched(channel) ? Text("Watched") : Text(verbatim: ""))
                    .contextMenu {
                        Button {
                            library.toggleFavorite(channel)
                        } label: {
                            library.isFavorite(channel)
                                ? Label("Remove from Favorites", systemImage: "star.slash")
                                : Label("Add to Favorites", systemImage: "star")
                        }
                        if ChannelKind(channel) != .channel {
                            Button {
                                library.setWatched(channel, !library.isWatched(channel))
                            } label: {
                                library.isWatched(channel)
                                    ? Label("Mark as unwatched", systemImage: "eye.slash")
                                    : Label("Mark as watched", systemImage: "eye")
                            }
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

    private var kindPicker: some View {
        HStack(spacing: 20) {
            kindChip(nil, title: String(localized: "Everything"))
            ForEach(ChannelKind.allCases, id: \.self) { kindChip($0, title: $0.title) }
            Spacer()
        }
        .padding(.horizontal, 60)
        .focusSection()
    }

    private func kindChip(_ kind: ChannelKind?, title: String) -> some View {
        Button(title) { addedKind = kind }
            .font(.caption)
            .buttonStyle(.bordered)
            .tint(addedKind == kind ? .accentColor : .secondary)
            .accessibilityIdentifier("kind-\(title)")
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
    let isWatched: Bool
    let added: Date?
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
            .opacity(isWatched ? 0.4 : 1)

            Text(channel.name)
                .font(.headline)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            if let progress {
                ProgressView(value: progress).tint(.accentColor)
            }

            caption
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
        .overlay(alignment: .topLeading) {
            if isWatched {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).padding(20)
            }
        }
    }

    private var caption: Text {
        if let added {
            return Text("Added \(added.formatted(.relative(presentation: .named)))")
        }
        return Text(verbatim: nowPlaying ?? channel.group)
    }
}
