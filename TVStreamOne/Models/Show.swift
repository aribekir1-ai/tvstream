import Foundation

/// One episode of a show: the playlist entry plus where it sits in the show.
struct ShowEpisode: Identifiable, Hashable, Sendable {
    let channel: Channel
    let season: Int
    let number: Int

    var id: String { channel.id }
}

/// All episodes of one series, grouped from the playlist.
struct Show: Identifiable, Hashable, Sendable {
    /// Show key, see `Episode.showKey`.
    let id: String
    /// Display title without the episode part.
    let title: String
    let group: String
    let logo: URL?
    /// By season, then number.
    let episodes: [ShowEpisode]

    var seasons: [Int] {
        var seen = Set<Int>()
        var result: [Int] = []
        for episode in episodes where seen.insert(episode.season).inserted {
            result.append(episode.season)
        }
        return result.sorted()
    }

    func episodes(inSeason season: Int) -> [ShowEpisode] {
        episodes.filter { $0.season == season }
    }

    // Comparing every episode would be slow, and the id already names the show.
    static func == (lhs: Show, rhs: Show) -> Bool { lhs.id == rhs.id }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    private static let titleEdges = CharacterSet.whitespacesAndNewlines
        .union(CharacterSet(charactersIn: "._-–—|:,;([{"))

    /// The entry name with the episode marker cut off: "Çırak S01E02" gives "Çırak".
    /// `key` is the show key that `Episode(title:)` read from the same name.
    static func displayTitle(from name: String, key: String) -> String {
        let whole = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return whole }
        let original = name as NSString
        let folded = name.folded as NSString
        var title = ""
        // Folding normally keeps the length, so the key's place in the folded
        // text is also the show name's place in the original text.
        if original.length == folded.length {
            let range = folded.range(of: key)
            if range.location != NSNotFound {
                title = original.substring(with: range)
            }
        }
        if title.isEmpty { title = key.capitalized }
        title = title.trimmingCharacters(in: titleEdges)
        return title.isEmpty ? whole : title
    }
}
