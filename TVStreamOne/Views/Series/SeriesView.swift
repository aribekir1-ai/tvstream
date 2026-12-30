import SwiftUI

/// All series of the playlist: group chips, sorting, hide-watched and a lazy poster grid.
struct SeriesView: View {
    @EnvironmentObject private var catalog: Catalog
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var additions: AdditionsStore
    @EnvironmentObject private var settings: AppSettings

    @State private var group: String?
    @State private var items: [Show] = []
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
                sort: settings.seriesSort,
                hideWatched: settings.hideWatched,
                library: library.revision,
                additions: additions.revision)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Platform.isTV ? 30 : 14) {
                if !catalog.snapshot.showGroups.isEmpty {
                    ChipBar(items: catalog.snapshot.showGroups, selection: $group)
                }
                controls
                    .screenPadding()
                content
            }
            .padding(.vertical, Platform.isTV ? 20 : 10)
        }
        .navigationTitle("Series")
        .task(id: listKey) { await reload() }
        .onChange(of: catalog.revision) {
            if let current = group, !catalog.snapshot.showGroups.contains(current) {
                group = nil
            }
        }
    }

    private var controls: some View {
        HStack(spacing: Platform.isTV ? 24 : 10) {
            Menu {
                ForEach(AppSettings.SortOrder.allCases) { order in
                    Button {
                        settings.seriesSort = order
                    } label: {
                        if order == settings.seriesSort {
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
                Text("\(items.count) series")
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
                ForEach(items) { show in
                    ShowTile(show: show)
                }
            }
            .screenPadding()
            .tvFocusSection()
        } else if !isReady || (catalog.isBuilding && catalog.snapshot.shows.isEmpty) {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.top, 80)
        } else if catalog.snapshot.shows.isEmpty {
            EmptyState(icon: "tv",
                       title: String(localized: "No series"),
                       message: String(localized: "This playlist has no series."))
                .padding(.top, 40)
        } else if settings.hideWatched {
            EmptyState(icon: "checkmark.circle",
                       title: String(localized: "All watched"),
                       message: String(localized: "You have watched every series in this list."),
                       actionTitle: String(localized: "Show watched"),
                       action: { settings.hideWatched = false })
                .padding(.top, 40)
        } else {
            EmptyState(icon: "tv",
                       title: String(localized: "Nothing here"),
                       message: String(localized: "There are no series in this group."),
                       actionTitle: String(localized: "Show all"),
                       action: { group = nil })
                .padding(.top, 40)
        }
    }

    /// Filters and sorts off the main thread, then drops fully watched shows in small steps.
    @MainActor
    private func reload() async {
        let shows = catalog.snapshot.shows
        let selected = group
        let order = settings.seriesSort
        let dates = additions.dates
        let hideWatched = settings.hideWatched

        let sorted: [Show] = await Task.detached(priority: .userInitiated) { () -> [Show] in
            var filtered = shows
            if let selected = selected {
                filtered = shows.filter { $0.group == selected }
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

    /// A show is hidden once every episode is watched. Runs on the main actor in chunks.
    @MainActor
    private func unwatched(_ list: [Show]) async -> [Show] {
        var result: [Show] = []
        var index = 0
        while index < list.count {
            if Task.isCancelled { return result }
            let end = min(index + 300, list.count)
            for show in list[index..<end] {
                var allWatched = !show.episodes.isEmpty
                for episode in show.episodes where !library.isWatched(episode.channel) {
                    allWatched = false
                    break
                }
                if !allWatched { result.append(show) }
            }
            index = end
            await Task.yield()
        }
        return result
    }
}
