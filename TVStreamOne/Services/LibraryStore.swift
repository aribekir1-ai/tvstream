import Foundation

/// Favorites, recently watched, watched marks and resume positions, kept on this Apple TV.
@MainActor
final class LibraryStore: ObservableObject {
    struct Progress: Codable, Equatable {
        /// Milliseconds.
        var position: Int
        var duration: Int
        var updated: Date

        var fraction: Double { duration > 0 ? min(Double(position) / Double(duration), 1) : 0 }
    }

    private struct Saved: Codable {
        var favorites: [String] = []
        var recents: [String] = []
        var progress: [String: Progress] = [:]
    }

    // tvOS limits an app's UserDefaults to about 500 KB, so the lists are capped.
    private static let maxRecents = 30
    private static let maxProgress = 200
    private static let maxWatched = 10_000
    private static let key = "library"
    private static let watchedKey = "watched"

    @Published private var saved: Saved {
        didSet {
            if let data = try? JSONEncoder().encode(saved) {
                UserDefaults.standard.set(data, forKey: Self.key)
            }
        }
    }
    /// `Channel.stableKey` of every finished video, oldest first.
    private var watchedOrder: [UInt64] {
        didSet { UserDefaults.standard.set(watchedOrder.packed, forKey: Self.watchedKey) }
    }
    @Published private var watched: Set<UInt64>
    /// Changes when list membership or order changes, not on every progress save.
    @Published private(set) var revision = 0

    init() {
        saved = UserDefaults.standard.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
        let order = UserDefaults.standard.data(forKey: Self.watchedKey).map { [UInt64](packed: $0) } ?? []
        watchedOrder = order
        watched = Set(order)
    }

    var favorites: [String] { saved.favorites }
    var recents: [String] { saved.recents }
    var continueWatching: [String] {
        saved.progress.sorted { $0.value.updated > $1.value.updated }.map(\.key)
    }

    func isFavorite(_ channel: Channel) -> Bool { saved.favorites.contains(channel.id) }
    func progress(for channel: Channel) -> Progress? { saved.progress[channel.id] }

    func toggleFavorite(_ channel: Channel) {
        if let index = saved.favorites.firstIndex(of: channel.id) {
            saved.favorites.remove(at: index)
        } else {
            saved.favorites.append(channel.id)
        }
        revision += 1
    }

    func isWatched(_ channel: Channel) -> Bool { watched.contains(channel.stableKey) }

    func setWatched(_ channel: Channel, _ isWatched: Bool) {
        let key = channel.stableKey
        guard watched.contains(key) != isWatched else { return }
        if isWatched {
            watched.insert(key)
            watchedOrder.append(key)
            if watchedOrder.count > Self.maxWatched { watched.remove(watchedOrder.removeFirst()) }
        } else {
            watched.remove(key)
            watchedOrder.removeAll { $0 == key }
        }
        revision += 1
    }

    func finish(_ channel: Channel) {
        clearProgress(channel)
        setWatched(channel, true)
    }

    func addRecent(_ channel: Channel) {
        guard saved.recents.first != channel.id else { return }
        var recents = saved.recents.filter { $0 != channel.id }
        recents.insert(channel.id, at: 0)
        saved.recents = Array(recents.prefix(Self.maxRecents))
        revision += 1
    }

    /// Counts a video as watched once it is nearly over, so it restarts next time.
    func saveProgress(_ channel: Channel, position: Int, duration: Int) {
        guard duration > 0, position >= 10_000 else { return }
        guard position < duration * 95 / 100 else {
            finish(channel)
            return
        }
        let isNew = saved.progress[channel.id] == nil
        saved.progress[channel.id] = Progress(position: position, duration: duration, updated: Date())
        if saved.progress.count > Self.maxProgress,
           let oldest = saved.progress.min(by: { $0.value.updated < $1.value.updated }) {
            saved.progress[oldest.key] = nil
        }
        if isNew { revision += 1 }
    }

    func clearProgress(_ channel: Channel) {
        guard saved.progress[channel.id] != nil else { return }
        saved.progress[channel.id] = nil
        revision += 1
    }

    /// Recently watched and resume positions.
    func clearHistory() {
        var copy = saved
        copy.recents = []
        copy.progress = [:]
        saved = copy
        revision += 1
    }

    func clearWatched() {
        watched = []
        watchedOrder = []
        revision += 1
    }

    func clearFavorites() {
        saved.favorites = []
        revision += 1
    }
}
