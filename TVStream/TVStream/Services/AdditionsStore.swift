import Foundation

/// Newest additions to the playlist. M3U files carry no dates, so they come from the
/// provider's API when it has one, and otherwise from noticing entries that weren't in
/// the playlist before.
@MainActor
final class AdditionsStore: ObservableObject {
    struct Item {
        let channel: Channel
        let kind: ChannelKind
        let date: Date
    }

    private static let datesKey = "firstSeen"
    private static let maxDates = 1000
    private static let maxItems = 300
    /// Playlist hash followed by the key of every entry it had.
    private nonisolated static let knownFile = FileManager.default
        .urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("known-entries")

    /// Newest first.
    @Published private(set) var items: [Item] = []
    @Published private(set) var revision = 0
    private(set) var dates: [String: Date] = [:]

    private var firstSeen: [UInt64: Date]
    /// Kept so the list doesn't empty while a refresh fetches new dates.
    private var provider = (url: "", dates: XtreamAccount.Dates())
    private var detection: Task<Void, Never>?

    init() {
        let saved = UserDefaults.standard.dictionary(forKey: Self.datesKey) as? [String: Double] ?? [:]
        firstSeen = Dictionary(
            saved.compactMap { key, value in UInt64(key).map { ($0, Date(timeIntervalSince1970: value)) } },
            uniquingKeysWith: { first, _ in first }
        )
    }

    func update(channels: [Channel], playlistURL: String) async {
        guard !channels.isEmpty else { return }

        // One at a time and never cancelled, so no new entry is missed when the saved
        // playlist is replaced by a fresh one moments later.
        let previous = detection
        let current = Task {
            await previous?.value
            let new = await Self.newEntries(in: channels, playlistURL: playlistURL)
            remember(new)
        }
        detection = current
        await current.value

        if provider.url != playlistURL { provider = (playlistURL, .init()) }
        await show(channels)
        guard let account = XtreamAccount(playlistURL: playlistURL) else { return }
        let dates = await account.dates()
        guard !Task.isCancelled, !dates.isEmpty else { return }
        provider = (playlistURL, dates)
        await show(channels)
    }

    private func remember(_ new: [UInt64]) {
        guard !new.isEmpty else { return }
        let now = Date()
        for key in new { firstSeen[key] = now }
        if firstSeen.count > Self.maxDates {
            let newest = firstSeen.sorted { $0.value > $1.value }.prefix(Self.maxDates)
            firstSeen = Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
        }
        UserDefaults.standard.set(
            Dictionary(uniqueKeysWithValues: firstSeen.map { (String($0.key), $0.value.timeIntervalSince1970) }),
            forKey: Self.datesKey
        )
    }

    private func show(_ channels: [Channel]) async {
        let result = await Self.rank(channels, firstSeen: firstSeen, provider: provider.dates, limit: Self.maxItems)
        guard !Task.isCancelled else { return }
        items = result
        dates = Dictionary(result.map { ($0.channel.id, $0.date) }, uniquingKeysWith: { first, _ in first })
        revision += 1
    }

    // MARK: - Background work

    private nonisolated static func newEntries(in channels: [Channel], playlistURL: String) async -> [UInt64] {
        let playlist = playlistURL.stableHash
        let keys = Set(channels.map(\.stableKey))
        let saved = (try? Data(contentsOf: knownFile)).map { [UInt64](packed: $0) } ?? []
        try? ([playlist] + keys).packed.write(to: knownFile, options: .atomic)

        // The first look at a playlist only sets the starting point.
        guard saved.first == playlist else { return [] }
        let new = keys.subtracting(saved.dropFirst())
        // When most entries differ, the provider renamed everything; that isn't news.
        return new.count * 2 > keys.count ? [] : Array(new)
    }

    private nonisolated static func rank(
        _ channels: [Channel], firstSeen: [UInt64: Date], provider: XtreamAccount.Dates, limit: Int
    ) async -> [Item] {
        guard !firstSeen.isEmpty || !provider.isEmpty else { return [] }
        var items: [Item] = []
        // Only the latest episode of each show, or one new season would fill the list.
        var shows: [String: (item: Item, episode: Episode)] = [:]

        for (index, channel) in channels.enumerated() {
            if index % 1000 == 0, Task.isCancelled { return [] }
            let seen = firstSeen[channel.stableKey]
            if provider.isEmpty, seen == nil { continue }

            let kind = ChannelKind(channel)
            let id = channel.url.deletingPathExtension().lastPathComponent
            switch kind {
            case .channel:
                guard let date = provider.live[id] ?? seen else { continue }
                items.append(Item(channel: channel, kind: kind, date: date))
            case .video:
                guard let date = provider.videos[id] ?? seen else { continue }
                items.append(Item(channel: channel, kind: kind, date: date))
            case .series:
                let episode = Episode(title: channel.name)
                let show = episode?.show ?? Episode.showKey(channel.name)
                guard let date = provider.series[show] ?? seen else { continue }
                let item = Item(channel: channel, kind: kind, date: date)
                guard let episode else {
                    items.append(item)
                    continue
                }
                if let best = shows[show],
                   (best.item.date, best.episode.season, best.episode.number)
                    >= (date, episode.season, episode.number) { continue }
                shows[show] = (item, episode)
            }
        }

        items += shows.values.map(\.item)
        items.sort { ($0.date, $1.channel.name) > ($1.date, $0.channel.name) }
        // Capped per kind, so thousands of new films can't push out the channels.
        var counts: [ChannelKind: Int] = [:]
        return items.filter {
            counts[$0.kind, default: 0] += 1
            return counts[$0.kind, default: 0] <= limit
        }
    }
}
