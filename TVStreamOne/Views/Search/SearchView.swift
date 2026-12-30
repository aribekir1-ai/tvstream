import SwiftUI

/// Searches channels, movies and series of the current playlist.
struct SearchView: View {
    @EnvironmentObject private var catalog: Catalog

    @State private var query = ""
    @State private var results = Catalog.SearchResults()
    @State private var searchedQuery = ""
    @State private var isSearching = false

    init() {}

    /// A new search starts when the text or the catalog changes.
    private struct SearchKey: Equatable {
        let query: String
        let revision: Int
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ScrollView {
            content
                .padding(.vertical, 20)
        }
        .navigationTitle(Text("Search"))
        .searchable(text: $query, prompt: Text("Channels, movies, series"))
        .autocorrectionDisabled()
        .task(id: SearchKey(query: trimmedQuery, revision: catalog.revision)) {
            await search()
        }
    }

    @ViewBuilder
    private var content: some View {
        if trimmedQuery.isEmpty {
            EmptyState(
                icon: "magnifyingglass",
                title: String(localized: "Search"),
                message: String(localized: "Type the name of a channel, movie or series.")
            )
        } else if results.isEmpty {
            if isSearching || searchedQuery != trimmedQuery {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(60)
            } else {
                EmptyState(
                    icon: "questionmark.circle",
                    title: String(localized: "No results"),
                    message: String(localized: "Nothing matches \"\(trimmedQuery)\". Check the spelling or try fewer words.")
                )
            }
        } else {
            LazyVStack(alignment: .leading, spacing: 30) {
                if !results.live.isEmpty {
                    ShelfRow(String(localized: "Channels"), icon: "tv", items: results.live) { channel in
                        ChannelTile(channel: channel, siblings: results.live, style: .landscape)
                    }
                }
                if !results.movies.isEmpty {
                    ShelfRow(String(localized: "Movies"), icon: "film", items: results.movies) { channel in
                        ChannelTile(channel: channel, style: .poster)
                    }
                }
                if !results.shows.isEmpty {
                    ShelfRow(String(localized: "Series"), icon: "rectangle.stack", items: results.shows) { show in
                        ShowTile(show: show)
                    }
                }
            }
        }
    }

    private func search() async {
        let text = trimmedQuery
        guard !text.isEmpty else {
            results = Catalog.SearchResults()
            searchedQuery = ""
            isSearching = false
            return
        }
        // Wait a moment, so we don't search on every keystroke.
        try? await Task.sleep(nanoseconds: 300_000_000)
        if Task.isCancelled { return }

        isSearching = true
        let snapshot = catalog.snapshot
        let found = await Task.detached(priority: .userInitiated) {
            Catalog.search(text, in: snapshot)
        }.value
        if Task.isCancelled { return }
        results = found
        searchedQuery = text
        isSearching = false
    }
}
