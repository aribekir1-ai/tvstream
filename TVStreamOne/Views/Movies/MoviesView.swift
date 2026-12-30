import SwiftUI

/// All films of the playlist: group chips, sorting, hide-watched and a lazy poster grid.
struct MoviesView: View {
    @EnvironmentObject private var catalog: Catalog
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var additions: AdditionsStore
    @EnvironmentObject private var settings: AppSettings

    @State private var group: String?
    @State private var items: [Channel] = []
    @State private var isReady = false

    init() {}

    /// Everything the shown list depends on.
    private struct ListKey: Hashable {
        let catalog: Int
        let group: String?
        let sort: AppSettings.SortOrder
        let hideWatched: Bool
        let library: Int
        let additions: Int
    }

    private var listKey: ListKey {
        ListKey(catalog: catalog.revision,
                group: group,
                sort: settings.movieSort,
                hideWatched: settings.hideWatched,
                library: library.revision,
                additions: additions.revision)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Platform.isTV ? 30 : 14) {
                if !catalog.snapshot.movieGroups.isEmpty {
                    ChipBar(items: catalog.snapshot.movieGroups, selection: $group)
                }
                controls
                    .screenPadding()
                content
            }
            .padding(.vertical, Platform.isTV ? 20 : 10)
        }
        .navigationTitle("Movies")
        .task(id: listKey) { await reload() }
        .onChange(of: catalog.revision) {
            if let current = group, !catalog.snapshot.movieGroups.contains(current) {
                group = nil
            }
        }
    }

    private var controls: some View {
        HStack(spacing: Platform.isTV ? 24 : 10) {
            Menu {
                ForEach(AppSettings.SortOrder.allCases) { order in
                    Button {
                        settings.movieSort = order
                    } label: {
                        if order == settings.movieSort {
                            Label(order.title, systemImage: "checkmark")
                        } else {
                            Text(order.title)
                        }
                    }
                }
            } label: {
                Label("Sort", systemImage: "arrow.up.arrow.down")
            }

            Button {
                settings.hideWatched.toggle()
            } label: {
                Label(settings.hideWatched ? String(localized: "Watched hidden") : String(localized: "Hide watched"),
                      systemImage: settings.hideWatched ? "eye.slash.fill" : "eye")
            }

            Spacer(minLength: 0)

            if isReady && !items.isEmpty {
                Text("\(items.count) movies")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.bordered)
        .tvFocusSection()
    }

    @ViewBuilder
    private var content: some View {
        if !items.isEmpty {
            LazyVGrid(columns: Theme.posterColumns, spacing: Theme.gridSpacing) {
                ForEach(items) { channel in
                    ChannelTile(channel: channel, style: .poster)
                }
            }
            .screenPadding()
            .tvFocusSection()
        } else if !isReady || (catalog.isBuilding && catalog.snapshot.movies.isEmpty) {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.top, 80)
        } else if catalog.snapshot.movies.isEmpty {
            EmptyState(icon: "film",
                       title: String(localized: "No movies"),
                       message: String(localized: "This playlist has no movies."))
                .padding(.top, 40)
        } else if settings.hideWatched {
            EmptyState(icon: "checkmark.circle",
                       title: String(localized: "All watched"),
                       message: String(localized: "You have watched every movie in this list."),
                       actionTitle: String(localized: "Show watched"),
                       action: { settings.hideWatched = false })
                .padding(.top, 40)
        } else {
            EmptyState(icon: "film",
                       title: String(localized: "Nothing here"),
                       message: String(localized: "There are no movies in this group."),
                       actionTitle: String(localized: "Show all"),
                       action: { group = nil })
                .padding(.top, 40)
        }
    }

    /// Filters and sorts off the main thread, then drops watched films in small steps.
    @MainActor
    private func reload() async {
        let movies = catalog.snapshot.movies
        let selected = group
        let order = settings.movieSort
        let dates = additions.dates
        let hideWatched = settings.hideWatched

        let sorted: [Channel] = await Task.detached(priority: .userInitiated) { () -> [Channel] in
            var filtered = movies
            if let selected = selected {
                filtered = movies.filter { $0.group == selected }
            }
            return Catalog.sorted(filtered, by: order, dates: dates)
        }.value
        if Task.isCancelled { return }

        var result = sorted
        if hideWatched {
            result = await unwatched(sorted)
            if Task.isCancelled { return }
        }
        items = result
        isReady = true
    }

    /// Watched marks live on the main actor, so the check runs there in chunks.
    @MainActor
    private func unwatched(_ list: [Channel]) async -> [Channel] {
        var result: [Channel] = []
        var index = 0
        while index < list.count {
            if Task.isCancelled { return result }
            let end = min(index + 2000, list.count)
            for channel in list[index..<end] where !library.isWatched(channel) {
                result.append(channel)
            }
            index = end
            await Task.yield()
        }
        return result
    }
}
