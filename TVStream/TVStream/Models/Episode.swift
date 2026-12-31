import Foundation

/// Season and episode read from titles such as "Show S01E03", "Show 1x03",
/// "Çırak Bölüm 3", "Çırak 1. Sezon 3. Bölüm" or "Show 3".
struct Episode {
    let show: String
    let season: Int
    let number: Int
    /// False when the only clue is a number at the end, as in "Film 2".
    let isExplicit: Bool

    // Matched against folded text, so "Bölüm" is "bolum". First match wins.
    // Groups: show, season, episode; an empty season group means season 1.
    private static let patterns: [NSRegularExpression] = [
        #"^(.*?)[\s._-]*\bs(\d{1,2})[\s._-]*e(\d{1,4})\b"#,
        #"^(.*?)[\s._-]*\b(\d{1,2})x(\d{1,4})\b"#,
        #"^(.*?)[\s._-]*\b(\d{1,2})\s*\.?\s*(?:sezon|season)\b[\s.,_-]*(\d{1,4})\s*\.?\s*(?:bolum|episode)\b"#,
        #"^(.*?)[\s._-]*\b(?:sezon|season)\s*(\d{1,2})\b[\s.,_-]*(?:bolum|episode|ep)\s*\.?\s*(\d{1,4})\b"#,
        #"^(.*?)[\s._-]*()\b(\d{1,4})\s*\.?\s*(?:bolum|episode)\b"#,
        #"^(.*?)[\s._-]*()\b(?:bolum|episode|ep)\s*\.?\s*(\d{1,4})\b"#,
        #"^(.*?\D)[\s._-]+()(\d{1,3})\s*$"#
    ].compactMap { try? NSRegularExpression(pattern: $0) }

    init?(title: String) {
        let text = title.folded
        let source = text as NSString
        let range = NSRange(location: 0, length: source.length)
        for (index, pattern) in Self.patterns.enumerated() {
            guard let match = pattern.firstMatch(in: text, range: range),
                  let number = Int(source.substring(with: match.range(at: 3)))
            else { continue }
            show = Self.showKey(source.substring(with: match.range(at: 1)))
            isExplicit = index < Self.patterns.count - 1
            season = Int(source.substring(with: match.range(at: 2))) ?? 1
            self.number = number
            return
        }
        return nil
    }

    /// Show name in the form used for comparing.
    static func showKey(_ name: String) -> String {
        name.folded.trimmingCharacters(in: CharacterSet(charactersIn: " ._-"))
    }

    /// The closest later episode of the same show.
    static func next(after channel: Channel, in channels: [Channel]) -> Channel? {
        others(of: channel, in: channels) { $0 > $1 }
            .min { ($0.1.season, $0.1.number) < ($1.1.season, $1.1.number) }?.0
    }

    /// The closest earlier episode of the same show.
    static func previous(before channel: Channel, in channels: [Channel]) -> Channel? {
        others(of: channel, in: channels) { $0 < $1 }
            .max { ($0.1.season, $0.1.number) < ($1.1.season, $1.1.number) }?.0
    }

    /// Episodes of the same show whose (season, number) compares as wanted with this one's.
    private static func others(
        of channel: Channel, in channels: [Channel],
        where isWanted: ((Int, Int), (Int, Int)) -> Bool
    ) -> [(Channel, Episode)] {
        guard let current = Episode(title: channel.name), !current.show.isEmpty else { return [] }
        return channels.compactMap { candidate -> (Channel, Episode)? in
            guard StreamHint(url: candidate.url) != .live,
                  candidate.name.folded.hasPrefix(current.show),
                  let episode = Episode(title: candidate.name),
                  episode.show == current.show,
                  isWanted((episode.season, episode.number), (current.season, current.number))
            else { return nil }
            return (candidate, episode)
        }
    }
}
