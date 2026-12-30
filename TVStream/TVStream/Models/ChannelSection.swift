import Foundation

/// A tab on the main screen. The raw value is how the startup choice is saved.
enum ChannelSection: Hashable, RawRepresentable {
    case all, recentlyAdded, favorites, continueWatching, recents
    case group(String)

    static let startupKey = "startupSection"
    /// The tab to open first.
    static var startup: ChannelSection {
        UserDefaults.standard.string(forKey: startupKey).flatMap(ChannelSection.init) ?? .all
    }
    /// Every tab that isn't a playlist group.
    static let builtIn: [ChannelSection] = [.all, .recentlyAdded, .favorites, .continueWatching, .recents]

    private static let groupPrefix = "group:"

    init?(rawValue: String) {
        if rawValue.hasPrefix(Self.groupPrefix) {
            self = .group(String(rawValue.dropFirst(Self.groupPrefix.count)))
        } else if let section = Self.builtIn.first(where: { $0.rawValue == rawValue }) {
            self = section
        } else {
            return nil
        }
    }

    var rawValue: String {
        switch self {
        case .all: return "all"
        case .recentlyAdded: return "recentlyAdded"
        case .favorites: return "favorites"
        case .continueWatching: return "continueWatching"
        case .recents: return "recents"
        case .group(let name): return Self.groupPrefix + name
        }
    }

    var title: String {
        switch self {
        case .all: return String(localized: "All")
        case .recentlyAdded: return String(localized: "Recently Added")
        case .favorites: return String(localized: "Favorites")
        case .continueWatching: return String(localized: "Continue Watching")
        case .recents: return String(localized: "Recent")
        case .group(let name): return name
        }
    }

    var icon: String? {
        switch self {
        case .recentlyAdded: return "sparkles"
        case .favorites: return "star.fill"
        case .continueWatching: return "play.circle"
        case .recents: return "clock"
        case .all, .group: return nil
        }
    }
}
