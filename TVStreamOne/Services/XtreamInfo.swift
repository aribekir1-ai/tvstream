import Foundation

/// Extra details about a film or a show. Every field is optional.
struct MediaInfo: Equatable, Sendable {
    var plot: String?
    var genre: String?
    var cast: String?
    var director: String?
    var rating: String?
    var year: String?
    var duration: String?
    var cover: URL?
    var backdrop: URL?

    var isEmpty: Bool {
        plot == nil && genre == nil && cast == nil && director == nil && rating == nil
            && year == nil && duration == nil && cover == nil && backdrop == nil
    }
}

/// Details from providers with an Xtream Codes API (get.php links).
/// Never throws: any failure gives nil.
enum XtreamInfo {
    /// `player_api.php?action=get_vod_info&vod_id=<stream id>`.
    static func movie(_ channel: Channel, playlistURL: String) async -> MediaInfo? {
        guard let account = XtreamAccount(playlistURL: playlistURL) else { return nil }
        // The stream id is the file name of the link.
        let streamID = channel.url.deletingPathExtension().lastPathComponent
        guard !streamID.isEmpty else { return nil }
        let key = playlistURL + "|" + streamID
        if let cached = await XtreamInfoCache.shared.movie(for: key) { return cached }

        guard let url = account.url(action: "get_vod_info", parameters: ["vod_id": streamID]),
              let json = await fetch(url, session: quickSession),
              let root = json as? [String: Any]
        else { return nil }
        // An unknown id gives `"info": []`, so both parts are optional.
        let details = root["info"] as? [String: Any] ?? [:]
        let data = root["movie_data"] as? [String: Any] ?? [:]
        let info = mediaInfo(from: details, fallback: data)
        guard !info.isEmpty else { return nil }
        await XtreamInfoCache.shared.store(info, for: key)
        return info
    }

    /// `action=get_series`, the entry whose show key equals `show.id`.
    static func show(_ show: Show, playlistURL: String) async -> MediaInfo? {
        guard let account = XtreamAccount(playlistURL: playlistURL),
              let url = account.url(action: "get_series")
        else { return nil }
        let list = await XtreamInfoCache.shared.series(for: playlistURL) {
            await seriesList(url)
        }
        return list[show.id]
    }

    // MARK: - Network

    /// Short timeouts: the details are a bonus and the page must not wait for them.
    private static let quickSession = makeSession(resourceTimeout: 10)
    /// The series list holds every show of the provider, so it gets a little longer.
    private static let listSession = makeSession(resourceTimeout: 20)

    private static func makeSession(resourceTimeout: TimeInterval) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = resourceTimeout
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }

    private static func fetch(_ url: URL, session: URLSession) async -> Any? {
        guard !Task.isCancelled,
              let (data, _) = try? await session.data(from: url),
              !data.isEmpty
        else { return nil }
        return try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    /// Details of every show, by show key.
    private static func seriesList(_ url: URL) async -> [String: MediaInfo] {
        guard let json = await fetch(url, session: listSession) else { return [:] }
        // Normally an array; a few servers send an object keyed by number.
        var entries: [[String: Any]] = []
        if let array = json as? [Any] {
            entries = array.compactMap { $0 as? [String: Any] }
        } else if let object = json as? [String: Any] {
            entries = object.values.compactMap { $0 as? [String: Any] }
        }
        var result: [String: MediaInfo] = [:]
        for entry in entries {
            guard let name = text(entry["name"]) ?? text(entry["title"]) else { continue }
            let key = Episode.showKey(name)
            guard !key.isEmpty, result[key] == nil else { continue }
            let info = mediaInfo(from: entry, fallback: [:])
            if !info.isEmpty { result[key] = info }
        }
        return result
    }

    // MARK: - Sloppy JSON

    private static func mediaInfo(from details: [String: Any], fallback: [String: Any]) -> MediaInfo {
        func value(_ keys: [String]) -> String? {
            for key in keys {
                if let found = text(details[key]) { return found }
            }
            for key in keys {
                if let found = text(fallback[key]) { return found }
            }
            return nil
        }

        var info = MediaInfo()
        info.plot = value(["plot", "description", "overview"])
        info.genre = value(["genre", "genres"])
        info.cast = value(["cast", "actors"])
        info.director = value(["director"])
        info.rating = rating(value(["rating", "rating_5based"]))
        info.year = year(value(["year"]))
            ?? year(value(["releasedate", "releaseDate", "release_date"]))
        info.duration = duration(text: value(["duration"]),
                                 seconds: value(["duration_secs"]),
                                 minutes: value(["episode_run_time"]))
        info.cover = link(value(["cover_big", "movie_image", "cover", "stream_icon"]))
        info.backdrop = link(firstText(details["backdrop_path"]) ?? firstText(fallback["backdrop_path"]))
        return info
    }

    /// Text from a string or a number; nil for empty, null and other things.
    private static func text(_ value: Any?) -> String? {
        if let string = value as? String {
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed.lowercased() == "null" || trimmed.lowercased() == "n/a" { return nil }
            return trimmed
        }
        if let number = value as? NSNumber {
            return number.stringValue
        }
        return nil
    }

    /// `backdrop_path` is a list of links, one link, or empty.
    private static func firstText(_ value: Any?) -> String? {
        if let list = value as? [Any] {
            for item in list {
                if let found = text(item) { return found }
            }
            return nil
        }
        return text(value)
    }

    private static func link(_ value: String?) -> URL? {
        guard let value, value.lowercased().hasPrefix("http") else { return nil }
        if let url = URL(string: value) { return url }
        let encoded = value.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed)
        return encoded.flatMap { URL(string: $0) }
    }

    private static func rating(_ value: String?) -> String? {
        guard let value else { return nil }
        guard let number = Double(value.replacingOccurrences(of: ",", with: ".")) else { return value }
        if number <= 0 { return nil }
        return String(format: "%.1f", number)
    }

    private static func year(_ value: String?) -> String? {
        guard let value else { return nil }
        let digits = value.prefix(4)
        guard digits.count == 4, let number = Int(digits), number > 1800, number < 2200 else { return nil }
        return String(number)
    }

    private static func duration(text: String?, seconds: String?, minutes: String?) -> String? {
        var total = 0
        if let seconds, let number = Double(seconds), number > 0 {
            total = Int(number) / 60
        } else if let text {
            // "01:45:00" or "105".
            let parts = text.split(separator: ":").map { Int($0) ?? 0 }
            if parts.count == 3 {
                total = parts[0] * 60 + parts[1]
            } else if parts.count == 2 {
                total = parts[0]
            } else if parts.count == 1 {
                total = parts[0]
            }
            if total <= 0 { return parts.count > 1 ? nil : text }
        } else if let minutes, let number = Double(minutes), number > 0 {
            total = Int(number)
        }
        guard total > 0 else { return nil }
        let hours = total / 60
        let rest = total % 60
        if hours > 0 {
            return String(localized: "\(hours) h \(rest) min")
        }
        return String(localized: "\(rest) min")
    }
}

/// Keeps answers in memory so a page opened twice asks the provider once.
private actor XtreamInfoCache {
    static let shared = XtreamInfoCache()

    private var movies: [String: MediaInfo] = [:]
    private var seriesSource = ""
    private var seriesTask: Task<[String: MediaInfo], Never>?

    func movie(for key: String) -> MediaInfo? {
        movies[key]
    }

    func store(_ info: MediaInfo, for key: String) {
        // A small cache: start over rather than grow without end.
        if movies.count >= 300 { movies.removeAll() }
        movies[key] = info
    }

    /// The series list of one playlist, downloaded once and shared by all callers.
    func series(for playlistURL: String,
                load: @escaping @Sendable () async -> [String: MediaInfo]) async -> [String: MediaInfo] {
        if seriesSource != playlistURL {
            seriesTask?.cancel()
            seriesTask = nil
            seriesSource = playlistURL
        }
        let task: Task<[String: MediaInfo], Never>
        if let running = seriesTask {
            task = running
        } else {
            task = Task.detached { await load() }
            seriesTask = task
        }
        let list = await task.value
        // A failed download is tried again next time.
        if list.isEmpty, seriesSource == playlistURL, seriesTask == task {
            seriesTask = nil
        }
        return list
    }
}
