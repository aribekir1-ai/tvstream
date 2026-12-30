import SwiftUI

/// Live channels: group chips, a favorites filter and a grid of channel tiles.
struct LiveView: View {
    @EnvironmentObject private var catalog: Catalog
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var guide: GuideStore
    @EnvironmentObject private var store: PlaylistStore

    @State private var group: String?
    @State private var favoritesOnly = false
    @State private var shown: [Channel] = []
    @State private var hasFiltered = false

    init() {}

    /// Everything the shown list depends on.
    private struct FilterKey: Equatable {
        let group: String?
        let favoritesOnly: Bool
        let catalogRevision: Int
        let libraryRevision: Int
    }

    private var filterKey: FilterKey {
        FilterKey(group: group,
                  favoritesOnly: favoritesOnly,
                  catalogRevision: catalog.revision,
                  // Favorites only matter while the filter is on.
                  libraryRevision: favoritesOnly ? library.revision : 0)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.gridSpacing) {
                UpdateBar(progress: store.progress, isUpdating: store.isLoading)
                controls
                if !catalog.snapshot.liveGroups.isEmpty {
                    ChipBar(items: catalog.snapshot.liveGroups, selection: $group)
                        .tvFocusSection()
                }
                content
            }
            .padding(.vertical, Theme.gridSpacing)
        }
        .navigationTitle(Text("Live TV"))
        .inlineTitle()
        .task(id: filterKey) { await filter() }
    }

    private var controls: some View {
        HStack(spacing: 16) {
            Button {
                favoritesOnly.toggle()
            } label: {
                if favoritesOnly {
                    Label("Favorites only", systemImage: "star.fill")
                } else {
                    Label("All channels", systemImage: "star")
                }
            }
            .accessibilityIdentifier("live-favorites")

            if guide.hasGuide {
                NavigationLink(value: Route.guide) {
                    Label("TV Guide", systemImage: "list.bullet.rectangle")
                }
                .accessibilityIdentifier("live-guide")
            }

            Spacer(minLength: 0)

            if hasFiltered && !shown.isEmpty {
                Text("\(shown.count) channels")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .screenPadding()
        .tvFocusSection()
    }

    @ViewBuilder
    private var content: some View {
        if !shown.isEmpty {
            LazyVGrid(columns: Theme.landscapeColumns, alignment: .leading, spacing: Theme.gridSpacing) {
                ForEach(shown) { channel in
                    ChannelTile(channel: channel,
                                siblings: shown,
                                style: .landscape,
                                caption: guide.nowAndNext(for: channel).now?.title)
                }
            }
            .screenPadding()
            .tvFocusSection()
        } else if !hasFiltered || catalog.isBuilding || (store.isLoading && catalog.snapshot.live.isEmpty) {
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .padding(.top, 80)
        } else if favoritesOnly {
            EmptyState(icon: "star",
                       title: String(localized: "No favorite channels"),
                       message: String(localized: "Press and hold a channel to add it to your favorites."),
                       actionTitle: String(localized: "Show all channels"),
                       action: { favoritesOnly = false })
        } else if catalog.snapshot.live.isEmpty {
            EmptyState(icon: "tv",
                       title: String(localized: "No live channels"),
                       message: String(localized: "This playlist has no live channels."))
        } else {
            EmptyState(icon: "tv",
                       title: String(localized: "No channels in this group"),
                       message: nil,
                       actionTitle: String(localized: "Show all groups"),
                       action: { group = nil })
        }
    }

    /// Narrows the live list off the main thread.
    private func filter() async {
        let live = catalog.snapshot.live
        let groups = catalog.snapshot.liveGroups
        let wantedGroup = group
        let onlyFavorites = favoritesOnly
        let favorites = onlyFavorites ? Set(library.favorites) : Set<String>()

        let result = await Task.detached(priority: .userInitiated) { () -> [Channel] in
            var list = live
            // A group that is gone (new playlist, hidden group) means "all".
            if let wantedGroup, groups.contains(wantedGroup) {
                list = list.filter { $0.group == wantedGroup }
            }
            if onlyFavorites {
                list = list.filter { favorites.contains($0.id) }
            }
            return list
        }.value

        guard !Task.isCancelled else { return }
        shown = result
        hasFiltered = true
        if let wantedGroup, !groups.contains(wantedGroup) { group = nil }
    }
}
