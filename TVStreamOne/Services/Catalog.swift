import Foundation

/// The playlist split into live channels, films and shows, without hidden groups.
@MainActor
final class Catalog: ObservableObject {
    struct Snapshot: Sendable {
        /// Every visible entry, playlist order.
        var all: [Channel] = []
        var live: [Channel] = []
        var movies: [Channel] = []
        var shows: [Show] = []
        /// Sorted, no duplicates.
        var liveGroups: [String] = []
        var movieGroups: [String] = []
        var showGroups: [String] = []
    }

    struct SearchResults: Sendable {
        var live: [Channel] = []
        var movies: [Channel] = []
        var shows: [Show] = []

        var isEmpty: Bool { live.isEmpty && movies.isEmpty && shows.isEmpty }
    }

    @Published private(set) var snapshot: Snapshot
    @Published private(set) var revision: Int
    @Published private(set) var isBuilding: Bool

    private var byID: [String: Channel] = [:]
    /// Channel id of an episode to the place of its show in `snapshot.shows`.
    private var showIndex: [String: Int] = [:]
    private var generation = 0
    private var work: Task<Built?, Never>?

    init() {
        snapshot = Snapshot()
        revision = 0
        isBuilding = false
    }

    /// Groups the playlist off the main thread. When called again before it
    /// finishes, the older run is dropped and the newest one wins.
    func rebuild(channels: [Channel], excluding groups: Set<String>) async {
        generation += 1
        let mine = generation
        work?.cancel()
        isBuilding = true

        let task = Task.detached(priority: .userInitiated) {
            Catalog.build(channels: channels, excluding: groups)
        }
        work = task
        let built = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }

        guard mine == generation else { return }
        work = nil
        isBuilding = false
        guard let built else { return }
        snapshot = built.snapshot
        byID = built.byID
        showIndex = built.showIndex
        revision += 1
    }

    /// Visible entries only.
    func channel(withID id: String) -> Channel? {
        byID[id]
    }

    /// Keeps the order of `ids`, skips unknown and hidden ones.
    func channels(withIDs ids: [String]) -> [Channel] {
        ids.compactMap { byID[$0] }
    }

    func show(containing channel: Channel) -> Show? {
        guard let index = showIndex[channel.id], snapshot.shows.indices.contains(index) else { return nil }
        return snapshot.shows[index]
    }

    // MARK: - Building

    private struct Built: Sendable {
        var snapshot: Snapshot
        var byID: [String: Channel]
        var showIndex: [String: Int]
    }

    private struct Draft {
        let id: String
        let title: String
        let group: String
        var logo: URL?
        var episodes: [ShowEpisode]
    }

    /// One pass over the playlist. Returns nil when cancelled.
    nonisolated private static func build(channels: [Channel], excluding groups: Set<String>) -> Built? {
        var snapshot = Snapshot()
        var byID = [String: Channel](minimumCapacity: channels.count)
        var showIndex: [String: Int] = [:]
        var drafts: [Draft] = []
        var draftIndex: [String: Int] = [:]
        var liveGroups = Set<String>()
        var movieGroups = Set<String>()
        var showGroups = Set<String>()
        snapshot.all.reserveCapacity(channels.count)

        for (offset, channel) in channels.enumerated() {
            if offset & 1023 == 0, Task.isCancelled { return nil }
            if groups.contains(channel.group) { continue }
            // The same entry listed twice is kept once.
            guard byID[channel.id] == nil else { continue }
            byID[channel.id] = channel
            snapshot.all.append(channel)

            switch ChannelKind(channel) {
            case .channel:
                snapshot.live.append(channel)
                if !channel.group.isEmpty { liveGroups.insert(channel.group) }
            case .video:
                snapshot.movies.append(channel)
                if !channel.group.isEmpty { movieGroups.insert(channel.group) }
            case .series:
                var key = ""
                var season = 1
                var number = 1
                var title = ""
                if let episode = Episode(title: channel.name), !episode.show.isEmpty {
                    key = episode.show
                    season = episode.season
                    number = episode.number
                    title = Show.displayTitle(from: channel.name, key: key)
                } else {
                    // No episode number in the title: a show with one episode.
                    key = Episode.showKey(channel.name)
                    if key.isEmpty { key = channel.id }
                    title = Show.displayTitle(from: channel.name, key: "")
                }
                let entry = ShowEpisode(channel: channel, season: season, number: number)
                if let index = draftIndex[key] {
                    drafts[index].episodes.append(entry)
                    if drafts[index].logo == nil { drafts[index].logo = channel.logo }
                    showIndex[channel.id] = index
                } else {
                    draftIndex[key] = drafts.count
                    showIndex[channel.id] = drafts.count
                    drafts.append(Draft(id: key, title: title, group: channel.group,
                                        logo: channel.logo, episodes: [entry]))
                    if !channel.group.isEmpty { showGroups.insert(channel.group) }
                }
            }
        }

        snapshot.shows.reserveCapacity(drafts.count)
        for (offset, draft) in drafts.enumerated() {
            if offset & 255 == 0, Task.isCancelled { return nil }
            // Keep playlist order for episodes with the same season and number.
            let ordered = draft.episodes.enumerated().sorted { left, right in
                let a = left.element
                let b = right.element
                if a.season != b.season { return a.season < b.season }
                if a.number != b.number { return a.number < b.number }
                return left.offset < right.offset
            }.map { $0.element }
            snapshot.shows.append(Show(id: draft.id, title: draft.title, group: draft.group,
                                       logo: draft.logo, episodes: ordered))
        }

        snapshot.liveGroups = sortedGroups(liveGroups)
        snapshot.movieGroups = sortedGroups(movieGroups)
        snapshot.showGroups = sortedGroups(showGroups)
        if Task.isCancelled { return nil }
        return Built(snapshot: snapshot, byID: byID, showIndex: showIndex)
    }

    nonisolated private static func sortedGroups(_ groups: Set<String>) -> [String] {
        groups.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    // MARK: - Search

    /// Every word of the query must be in the folded name or title.
    nonisolated static func search(_ query: String, in snapshot: Snapshot, limit: Int = 60) -> SearchResults {
        var results = SearchResults()
        let words = query.folded
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
        guard !words.isEmpty, limit > 0 else { return results }

        func matches(_ text: String) -> Bool {
            for word in words where !text.contains(word) { return false }
            return true
        }

        for channel in snapshot.live where matches(channel.name.folded) {
            results.live.append(channel)
            if results.live.count >= limit { break }
        }
        if Task.isCancelled { return results }
        for channel in snapshot.movies where matches(channel.name.folded) {
            results.movies.append(channel)
            if results.movies.count >= limit { break }
        }
        if Task.isCancelled { return results }
        for show in snapshot.shows where matches(show.id) || matches(show.title.folded) {
            results.shows.append(show)
            if results.shows.count >= limit { break }
        }
        return results
    }

    // MARK: - Sorting

    nonisolated static func sorted(_ channels: [Channel], by order: AppSettings.SortOrder,
                                   dates: [String: Date]) -> [Channel] {
        switch order {
        case .playlist:
            return channels
        case .name:
            return channels.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .newest:
            let dated = channels.enumerated().map { (offset: $0.offset, item: $0.element, date: dates[$0.element.id]) }
            return dated.sorted { left, right in
                newerFirst(left.date, left.offset, right.date, right.offset)
            }.map { $0.item }
        }
    }

    nonisolated static func sorted(_ shows: [Show], by order: AppSettings.SortOrder,
                                   dates: [String: Date]) -> [Show] {
        switch order {
        case .playlist:
            return shows
        case .name:
            return shows.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .newest:
            // A show is as new as its newest episode.
            let dated = shows.enumerated().map { pair -> (offset: Int, item: Show, date: Date?) in
                var newest: Date?
                for episode in pair.element.episodes {
                    guard let date = dates[episode.channel.id] else { continue }
                    if let current = newest {
                        if date > current { newest = date }
                    } else {
                        newest = date
                    }
                }
                return (offset: pair.offset, item: pair.element, date: newest)
            }
            return dated.sorted { left, right in
                newerFirst(left.date, left.offset, right.date, right.offset)
            }.map { $0.item }
        }
    }

    /// Newest first; entries without a date go last, in playlist order.
    nonisolated private static func newerFirst(_ left: Date?, _ leftOffset: Int,
                                               _ right: Date?, _ rightOffset: Int) -> Bool {
        switch (left, right) {
        case let (a?, b?):
            return a == b ? leftOffset < rightOffset : a > b
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        case (nil, nil):
            return leftOffset < rightOffset
        }
    }
}
