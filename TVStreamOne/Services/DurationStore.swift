import Foundation

/// How long videos are, for the cards. Playlists rarely say, so the provider is asked
/// for the cards on screen only, and every answer is remembered.
@MainActor
final class DurationStore: ObservableObject {
    /// Seconds, by `Channel.stableKey`.
    private var known: [String: Int]
    /// Asked in this session without an answer.
    private var unknown: Set<String> = []
    /// Episode lengths by episode ID, one request per show.
    private var shows: [String: Task<[String: Int]?, Never>] = [:]
    private var active = 0
    private var failures = 0
    private var saving: Task<Void, Never>?

    /// Few at a time, so the provider doesn't take it for an attack.
    private static let maxRequests = 2
    /// Stops asking a server that doesn't answer.
    private static let maxFailures = 6
    private static let maxKnown = 20_000
    private nonisolated static let file = FileManager.default
        .urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("durations.json")

    init() {
        known = (try? Data(contentsOf: Self.file))
            .flatMap { try? JSONDecoder().decode([String: Int].self, from: $0) } ?? [:]
    }

    /// What is known without asking anyone.
    func saved(_ channel: Channel) -> Int? {
        guard ChannelKind(channel) != .channel else { return nil }
        return known[Self.key(channel)] ?? channel.duration
    }

    /// The player knows the real length once a video opens.
    func remember(_ channel: Channel, seconds: Int) {
        guard seconds >= 60, ChannelKind(channel) != .channel else { return }
        let key = Self.key(channel)
        guard known[key] != seconds else { return }
        if known.count >= Self.maxKnown { known.removeAll() }
        known[key] = seconds
        saving?.cancel()
        saving = Task {
            // Many arrive together.
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            let snapshot = known
            await Self.write(snapshot)
        }
    }

    /// Seconds, or nil if nobody knows.
    func find(_ channel: Channel, playlistURL: String, seriesID: String?) async -> Int? {
        if let seconds = saved(channel) { return seconds }
        let kind = ChannelKind(channel)
        let key = Self.key(channel)
        guard kind != .channel, !unknown.contains(key),
              let account = XtreamAccount(playlistURL: playlistURL)
        else { return nil }

        // Cards that only fly past while scrolling aren't worth a request.
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return nil }

        let id = channel.url.deletingPathExtension().lastPathComponent
        let answer: Int?
        if kind == .series {
            guard let seriesID else { return nil }
            let request = shows[seriesID] ?? Task {
                await self.limited { await account.episodeLengths(seriesID: seriesID) }
            }
            shows[seriesID] = request
            guard let lengths = await request.value else {
                shows[seriesID] = nil
                return nil
            }
            answer = lengths[id]
        } else {
            guard let length = await limited({ await account.movieLength(id: id) }) else { return nil }
            answer = length
        }
        guard let seconds = answer, seconds >= 60 else {
            unknown.insert(key)
            return nil
        }
        remember(channel, seconds: seconds)
        return seconds
    }

    /// nil when the request wasn't made or failed.
    private func limited<Value: Sendable>(_ request: @Sendable () async -> Value?) async -> Value? {
        while active >= Self.maxRequests {
            try? await Task.sleep(for: .milliseconds(100))
            if Task.isCancelled { return nil }
        }
        guard failures < Self.maxFailures, !Task.isCancelled else { return nil }
        active += 1
        defer { active -= 1 }
        let value = await request()
        if value != nil {
            failures = 0
        } else if !Task.isCancelled {
            failures += 1
        }
        return value
    }

    private static func key(_ channel: Channel) -> String { String(channel.stableKey) }

    private nonisolated static func write(_ values: [String: Int]) async {
        try? JSONEncoder().encode(values).write(to: file, options: .atomic)
    }

    /// "40min", "2h30m" or "2h".
    nonisolated static func label(seconds: Int) -> String {
        let total = max((seconds + 30) / 60, 1)
        let (hours, minutes) = (total / 60, total % 60)
        if hours == 0 { return String(localized: "\(minutes)min") }
        if minutes == 0 { return String(localized: "\(hours)h") }
        return String(localized: "\(hours)h\(minutes)m")
    }
}

extension XtreamAccount {
    /// Seconds; 0 when the provider doesn't say, nil when it didn't answer.
    func movieLength(id: String) async -> Int? {
        guard let root = await object("get_vod_info", "vod_id", id) else { return nil }
        return Self.length(root["info"]) ?? 0
    }

    /// Seconds by episode ID; nil when the provider didn't answer.
    func episodeLengths(seriesID: String) async -> [String: Int]? {
        guard let root = await object("get_series_info", "series_id", seriesID) else { return nil }
        // Seasons come as an object or as a list of lists.
        var episodes: [Any] = []
        if let seasons = root["episodes"] as? [String: Any] {
            for season in seasons.values { episodes += season as? [Any] ?? [] }
        } else if let seasons = root["episodes"] as? [Any] {
            for season in seasons { episodes += season as? [Any] ?? [season] }
        }
        var result: [String: Int] = [:]
        for case let episode as [String: Any] in episodes {
            guard let id = Self.text(episode["id"]), let seconds = Self.length(episode["info"]) else { continue }
            result[id] = seconds
        }
        return result
    }

    private func object(_ action: String, _ name: String, _ value: String) async -> [String: Any]? {
        guard let url = url(action: action, parameters: [name: value]) else { return nil }
        let request = URLRequest(url: url, timeoutInterval: 10)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private static func text(_ value: Any?) -> String? {
        (value as? String) ?? (value as? NSNumber)?.stringValue
    }

    /// Providers write lengths as seconds, as "01:52:10", or as minutes.
    private static func length(_ info: Any?) -> Int? {
        guard let info = info as? [String: Any] else { return nil }
        if let seconds = text(info["duration_secs"]).flatMap(Double.init), seconds >= 60 { return Int(seconds) }
        if let clock = text(info["duration"]) {
            let parts = clock.split(separator: ":").map { Int($0) }
            if parts.count == 3, let hours = parts[0], let minutes = parts[1] {
                let seconds = hours * 3600 + minutes * 60 + (parts[2] ?? 0)
                if seconds >= 60 { return seconds }
            }
        }
        if let minutes = text(info["episode_run_time"]).flatMap(Double.init), minutes >= 1 { return Int(minutes * 60) }
        return nil
    }
}
