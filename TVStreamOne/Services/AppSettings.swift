import Foundation
import SwiftUI

/// Everything the user can choose in Settings. Each value is saved as soon as it changes.
@MainActor
final class AppSettings: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case home, live, movies, series, search, settings

        var id: String { rawValue }

        var title: String {
            switch self {
            case .home: return String(localized: "Home")
            case .live: return String(localized: "Live TV")
            case .movies: return String(localized: "Movies")
            case .series: return String(localized: "Series")
            case .search: return String(localized: "Search")
            case .settings: return String(localized: "Settings")
            }
        }

        var icon: String {
            switch self {
            case .home: return "house.fill"
            case .live: return "tv.fill"
            case .movies: return "film.fill"
            case .series: return "rectangle.stack.fill"
            case .search: return "magnifyingglass"
            case .settings: return "gearshape.fill"
            }
        }
    }

    enum SortOrder: String, CaseIterable, Identifiable {
        case playlist, name, newest

        var id: String { rawValue }

        var title: String {
            switch self {
            case .playlist: return String(localized: "Playlist order")
            case .name: return String(localized: "Name")
            case .newest: return String(localized: "Newest first")
            }
        }
    }

    enum AspectMode: String, CaseIterable, Identifiable {
        case fit, fill, stretch

        var id: String { rawValue }

        var title: String {
            switch self {
            case .fit: return String(localized: "Fit")
            case .fill: return String(localized: "Fill")
            case .stretch: return String(localized: "Stretch")
            }
        }
    }

    enum Accent: String, CaseIterable, Identifiable {
        case blue, purple, pink, red, orange, green, teal

        var id: String { rawValue }

        var title: String {
            switch self {
            case .blue: return String(localized: "Blue")
            case .purple: return String(localized: "Purple")
            case .pink: return String(localized: "Pink")
            case .red: return String(localized: "Red")
            case .orange: return String(localized: "Orange")
            case .green: return String(localized: "Green")
            case .teal: return String(localized: "Teal")
            }
        }

        var color: Color {
            switch self {
            case .blue: return Color.blue
            case .purple: return Color.purple
            case .pink: return Color.pink
            case .red: return Color.red
            case .orange: return Color.orange
            case .green: return Color.green
            case .teal: return Color.teal
            }
        }
    }

    /// Seconds.
    static let skipChoices = [5, 10, 15, 30]
    /// Minutes.
    static let refreshChoices = [15, 30, 60, 180, 720]

    @Published var startupTab: Tab {
        didSet { UserDefaults.standard.set(startupTab.rawValue, forKey: "startupTab") }
    }
    @Published var autoplayNextEpisode: Bool {
        didSet { UserDefaults.standard.set(autoplayNextEpisode, forKey: "autoplayNextEpisode") }
    }
    @Published var skipInterval: Int {
        didSet { UserDefaults.standard.set(skipInterval, forKey: "skipInterval") }
    }
    @Published var hideWatched: Bool {
        didSet { UserDefaults.standard.set(hideWatched, forKey: "hideWatched") }
    }
    @Published var movieSort: SortOrder {
        didSet { UserDefaults.standard.set(movieSort.rawValue, forKey: "movieSort") }
    }
    @Published var seriesSort: SortOrder {
        didSet { UserDefaults.standard.set(seriesSort.rawValue, forKey: "seriesSort") }
    }
    @Published var refreshMinutes: Int {
        didSet { UserDefaults.standard.set(refreshMinutes, forKey: "refreshMinutes") }
    }
    /// "" = automatic.
    @Published var preferredAudioLanguage: String {
        didSet { UserDefaults.standard.set(preferredAudioLanguage, forKey: "preferredAudioLanguage") }
    }
    /// "" = automatic, "off" = no subtitles.
    @Published var preferredSubtitleLanguage: String {
        didSet { UserDefaults.standard.set(preferredSubtitleLanguage, forKey: "preferredSubtitleLanguage") }
    }
    @Published var aspectMode: AspectMode {
        didSet { UserDefaults.standard.set(aspectMode.rawValue, forKey: "aspectMode") }
    }
    @Published var accent: Accent {
        didSet { UserDefaults.standard.set(accent.rawValue, forKey: "accent") }
    }

    init() {
        let defaults = UserDefaults.standard
        startupTab = Tab(rawValue: defaults.string(forKey: "startupTab") ?? "") ?? .home
        if defaults.object(forKey: "autoplayNextEpisode") == nil {
            autoplayNextEpisode = true
        } else {
            autoplayNextEpisode = defaults.bool(forKey: "autoplayNextEpisode")
        }
        let skip = defaults.integer(forKey: "skipInterval")
        skipInterval = skip > 0 ? skip : 10
        hideWatched = defaults.bool(forKey: "hideWatched")
        movieSort = SortOrder(rawValue: defaults.string(forKey: "movieSort") ?? "") ?? .playlist
        seriesSort = SortOrder(rawValue: defaults.string(forKey: "seriesSort") ?? "") ?? .playlist
        let refresh = defaults.integer(forKey: "refreshMinutes")
        refreshMinutes = refresh > 0 ? refresh : 30
        preferredAudioLanguage = defaults.string(forKey: "preferredAudioLanguage") ?? ""
        preferredSubtitleLanguage = defaults.string(forKey: "preferredSubtitleLanguage") ?? ""
        aspectMode = AspectMode(rawValue: defaults.string(forKey: "aspectMode") ?? "") ?? .fit
        accent = Accent(rawValue: defaults.string(forKey: "accent") ?? "") ?? .blue
    }
}
