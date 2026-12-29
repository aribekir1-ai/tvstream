import Foundation

/// Favorites, recently watched and resume positions, kept on this Apple TV.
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
    private static let key = "library"

    @Published private var saved: Saved {
        didSet {
            if let data = try? JSONEncoder().encode(saved) {
                UserDefaults.standard.set(data, forKey: Self.key)
            }
        }
    }
    /// Changes when list membership or order changes, not on every progress save.
    @Published private(set) var revision = 0

    init() {
        saved = UserDefaults.standard.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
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

    func markWatched(_ channel: Channel) {
        guard saved.recents.first != channel.id else { return }
        var recents = saved.recents.filter { $0 != channel.id }
        recents.insert(channel.id, at: 0)
        saved.recents = Array(recents.prefix(Self.maxRecents))
        revision += 1
    }

    /// Forgets the position once a video is nearly over, so it restarts next time.
    func saveProgress(_ channel: Channel, position: Int, duration: Int) {
        guard duration > 0, position >= 10_000 else { return }
        guard position < duration * 95 / 100 else {
            clearProgress(channel)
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
}
