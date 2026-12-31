import Foundation

/// Reads when items were added from providers that use the Xtream Codes API, which
/// most `get.php?username=…&password=…` playlists come from.
struct XtreamAccount {
    struct Dates: Codable {
        /// By stream ID, which is the file name in the stream's link.
        var live: [String: Date] = [:]
        var videos: [String: Date] = [:]
        /// By `Episode.showKey`.
        var series: [String: Date] = [:]
        /// The provider's ID of each show, by `Episode.showKey`. Optional, because lists
        /// saved by older versions don't have it.
        var seriesIDs: [String: String]?

        var isEmpty: Bool { live.isEmpty && videos.isEmpty && series.isEmpty }
    }

    private let endpoint: URLComponents

    init?(playlistURL: String) {
        guard var components = URLComponents(string: playlistURL),
              components.path.hasSuffix("/get.php"),
              let user = components.queryItems?.first(where: { $0.name == "username" }),
              let password = components.queryItems?.first(where: { $0.name == "password" })
        else { return nil }
        components.path = String(components.path.dropLast("get.php".count)) + "player_api.php"
        components.queryItems = [user, password]
        endpoint = components
    }

    /// One list at a time, because each can be tens of megabytes.
    func dates() async -> Dates {
        var result = Dates()
        for entry in await entries("get_live_streams") {
            if let id = entry.streamID, let date = entry.added { result.live[id] = date }
        }
        for entry in await entries("get_vod_streams") {
            if let id = entry.streamID, let date = entry.added { result.videos[id] = date }
        }
        var seriesIDs: [String: String] = [:]
        for entry in await entries("get_series") {
            guard let name = entry.name else { continue }
            let key = Episode.showKey(name)
            if let date = entry.lastModified { result.series[key] = date }
            if let id = entry.seriesID, seriesIDs[key] == nil { seriesIDs[key] = id }
        }
        result.seriesIDs = seriesIDs
        return result
    }

    /// Address of one call with one parameter.
    func url(action: String, name: String, value: String) -> URL? {
        var components = endpoint
        components.queryItems?.append(URLQueryItem(name: "action", value: action))
        components.queryItems?.append(URLQueryItem(name: name, value: value))
        return components.url
    }

    /// The dates are a bonus, so any failure just gives an empty list.
    private func entries(_ action: String) async -> [Entry] {
        var components = endpoint
        components.queryItems?.append(URLQueryItem(name: "action", value: action))
        guard !Task.isCancelled, let url = components.url,
              let (data, _) = try? await URLSession.shared.data(from: url)
        else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    private struct Entry: Decodable {
        let streamID: String?
        let seriesID: String?
        let name: String?
        let added: Date?
        let lastModified: Date?

        private enum CodingKeys: String, CodingKey {
            case streamID = "stream_id", seriesID = "series_id", name, added, lastModified = "last_modified"
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            // Providers send IDs and dates as either numbers or strings.
            func text(_ key: CodingKeys) -> String? {
                if let text = try? values.decode(String.self, forKey: key) { return text }
                return (try? values.decode(Int.self, forKey: key)).map(String.init)
            }
            func date(_ key: CodingKeys) -> Date? {
                guard let seconds = text(key).flatMap(Double.init), seconds > 0 else { return nil }
                return Date(timeIntervalSince1970: seconds)
            }
            streamID = text(.streamID)
            seriesID = text(.seriesID)
            name = text(.name)
            added = date(.added)
            lastModified = date(.lastModified)
        }
    }
}
