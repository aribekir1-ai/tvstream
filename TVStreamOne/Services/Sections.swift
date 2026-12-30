import Foundation

/// What each tab of the main screen holds.
@MainActor
struct Sections {
    let store: PlaylistStore
    let library: LibraryStore
    let additions: AdditionsStore

    var available: [ChannelSection] {
        var result: [ChannelSection] = [.all, .recentlyAdded]
        if !library.favorites.isEmpty { result.append(.favorites) }
        if !library.continueWatching.isEmpty { result.append(.continueWatching) }
        if !library.recents.isEmpty { result.append(.recents) }
        if store.groups.count > 1 { result += store.groups.map(ChannelSection.group) }
        return result
    }

    /// The same tab, or All when it's empty or no longer in the playlist.
    func resolve(_ section: ChannelSection) -> ChannelSection {
        if available.contains(section) { return section }
        // The groups aren't known until the playlist has been read.
        if case .group = section, store.groups.isEmpty { return section }
        return .all
    }

    /// Like `resolve`, but also skips an empty Recently Added, which can still be opened by hand.
    func resolveStartup(_ section: ChannelSection) -> ChannelSection {
        let resolved = resolve(section)
        guard resolved == .recentlyAdded, additions.items.isEmpty else { return resolved }
        return isKnown(resolved) || hasPreview(.all) ? .all : resolved
    }

    /// False while the tab's full content is still being worked out.
    func isKnown(_ section: ChannelSection) -> Bool {
        !store.channels.isEmpty && (section != .recentlyAdded || additions.isComplete)
    }

    private func hasPreview(_ section: ChannelSection) -> Bool {
        store.preview.section == section.rawValue && !store.preview.channels.isEmpty
    }

    /// Whether there is anything to show for the tab yet.
    func isReady(_ section: ChannelSection) -> Bool {
        isKnown(section) || hasPreview(section)
            || (section == .recentlyAdded && !additions.items.isEmpty)
    }

    /// nil when nothing is ready. Groups still need `filter`, which belongs off the main thread.
    func channels(in section: ChannelSection) -> [Channel]? {
        guard isReady(section) else { return nil }
        if !isKnown(section), hasPreview(section) { return store.preview.channels }
        switch section {
        case .all, .group: return store.channels
        case .recentlyAdded: return additions.items.map(\.channel)
        case .favorites: return store.channels(withIDs: library.favorites)
        case .continueWatching: return store.channels(withIDs: library.continueWatching)
        case .recents: return store.channels(withIDs: library.recents)
        }
    }

    func dateAdded(_ channel: Channel) -> Date? {
        additions.dates[channel.id] ?? store.preview.dates[channel.id]
    }

    /// Every word must appear in the channel name, ignoring case and accents.
    nonisolated static func filter(
        _ channels: [Channel], section: ChannelSection, kind: ChannelKind? = nil, query: String = ""
    ) -> [Channel] {
        var group: String?
        if case .group(let name) = section { group = name }
        let words = query.folded.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty || group != nil || kind != nil else { return channels }
        return channels.filter { channel in
            guard group == nil || channel.group == group,
                  kind == nil || ChannelKind(channel) == kind
            else { return false }
            guard !words.isEmpty else { return true }
            let name = channel.name.folded
            return words.allSatisfy { name.contains($0) }
        }
    }
}
