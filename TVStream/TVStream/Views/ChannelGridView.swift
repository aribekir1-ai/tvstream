import SwiftUI

struct ChannelGridView: View {
    @EnvironmentObject private var store: PlaylistStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var guide: GuideStore
    @EnvironmentObject private var additions: AdditionsStore
    @Binding var showSettings: Bool
    @State private var selection = ChannelSection.startup
    /// Until a tab is picked by hand.
    @State private var isStartup = true
    /// Narrows Recently Added; nil shows everything.
    @State private var addedKind: ChannelKind?
    @State private var query = ""
    /// nil until the first filter pass finishes.
    @State private var visibleChannels: [Channel]?

    private var sections: Sections { Sections(store: store, library: library, additions: additions) }

    private struct FilterKey: Equatable {
        let query: String
        let selection: ChannelSection
        let revision: Int
        let libraryRevision: Int
        let additionsRevision: Int
        let addedKind: ChannelKind?
    }

    private let columns = [GridItem(.adaptive(minimum: 280), spacing: 40)]

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            UpdateBar(progress: store.progress, isUpdating: store.isLoading)
                .padding(.horizontal, 60)

            searchBar

            groupPicker
            if selection == .recentlyAdded { kindPicker }

            if !sections.isReady(selection) || (visibleChannels?.isEmpty == true && store.channels.isEmpty) {
                notReady
            } else if let visibleChannels, visibleChannels.isEmpty {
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
            PlayerView(
                channel: channel,
                siblings: visibleChannels ?? [],
                previewOf: store.channels.isEmpty && query.isEmpty ? selection : nil
            )
        }
        .task(id: FilterKey(
            query: query, selection: selection,
            revision: store.revision, libraryRevision: library.revision,
            additionsRevision: additions.revision, addedKind: addedKind
        )) {
            let section = isStartup ? sections.resolveStartup(selection) : sections.resolve(selection)
            guard section == selection else {
                selection = section
                return
            }
            guard let channels = sections.channels(in: section) else {
                visibleChannels = nil
                return
            }
            let query = query
            let kind = section == .recentlyAdded ? addedKind : nil
            // Off the main thread: playlists can hold tens of thousands of entries.
            let result = await Task.detached {
                Sections.filter(channels, section: section, kind: kind, query: query)
            }.value
            if !Task.isCancelled { visibleChannels = result }
        }
    }

    /// The playlist is still being read, or couldn't be.
    private var notReady: some View {
        VStack(spacing: 30) {
            if store.isLoading || !store.channels.isEmpty {
                ProgressView()
                Text("Loading…").foregroundStyle(.secondary)
            } else {
                Text(store.errorMessage ?? "").foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Try again") { Task { await store.load() } }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .focusSection()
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
            if store.isLoading {
                Text("Updating playlist…").font(.caption).foregroundStyle(.secondary)
            } else if store.errorMessage != nil {
                Text("Couldn't update the playlist").font(.caption).foregroundStyle(.secondary)
            }
            // Here rather than in the toolbar, where pressing up from the search field may miss it.
            Button {
                showSettings = true
            } label: {
                Label("Settings", systemImage: "gearshape")
            }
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
                            added: selection == .recentlyAdded ? sections.dateAdded(channel) : nil,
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
        ScrollViewReader { scroller in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 20) {
                    ForEach(sections.available, id: \.self) { groupChip($0) }
                }
                .padding(.horizontal, 60)
                .padding(.vertical, 16)
            }
            .focusSection()
            // The startup group can be far down the row.
            .onChange(of: store.groups.isEmpty, initial: true) {
                scroller.scrollTo(selection, anchor: .center)
            }
        }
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

    private func groupChip(_ item: ChannelSection) -> some View {
        Button {
            isStartup = false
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
    @EnvironmentObject private var store: PlaylistStore
    @EnvironmentObject private var additions: AdditionsStore
    @EnvironmentObject private var durations: DurationStore
    @State private var seconds: Int?

    /// The provider can only be asked once the playlist, and for episodes its shows, are known.
    private struct LengthKey: Equatable {
        let channel: String
        let playlistURL: String
        let additions: Int
    }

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

            HStack(spacing: 12) {
                caption
                Spacer(minLength: 0)
                if let seconds = seconds ?? durations.saved(channel) {
                    Text(verbatim: DurationStore.label(seconds: seconds)).fixedSize()
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .task(id: LengthKey(
            channel: channel.id, playlistURL: store.shownURL, additions: additions.revision
        )) {
            guard ChannelKind(channel) != .channel else { return }
            let found = await durations.find(
                channel, playlistURL: store.shownURL, seriesID: additions.seriesID(for: channel)
            )
            if let found { seconds = found }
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
