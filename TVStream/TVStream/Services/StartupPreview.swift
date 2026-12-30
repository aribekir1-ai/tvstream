import SwiftUI

/// The top of the startup tab, shown the moment the app opens while the playlist is still
/// being read. Kept in UserDefaults because tvOS may delete the saved playlist whenever
/// the app isn't running.
struct StartupPreview: Codable {
    var playlistURL = ""
    /// `ChannelSection.rawValue`.
    var section = ""
    var groups: [String] = []
    var channels: [Channel] = []
    /// When the channels were added, for Recently Added.
    var dates: [String: Date] = [:]

    private static let key = "startupPreview"
    /// UserDefaults is limited to about 500 KB for the whole app.
    private static let maxBytes = 100_000

    static func load(for playlistURL: String) -> StartupPreview {
        guard let data = UserDefaults.standard.data(forKey: key),
              let preview = try? JSONDecoder().decode(StartupPreview.self, from: data),
              preview.playlistURL == playlistURL
        else { return StartupPreview() }
        return preview
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self), data.count <= Self.maxBytes else {
            UserDefaults.standard.removeObject(forKey: Self.key)
            return
        }
        UserDefaults.standard.set(data, forKey: Self.key)
    }
}

/// Keeps the preview current while the app runs, whatever is on screen.
struct StartupPreviewSaver: ViewModifier {
    @EnvironmentObject private var store: PlaylistStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var additions: AdditionsStore
    @AppStorage(ChannelSection.startupKey) private var startup = ChannelSection.all

    private static let maxChannels = 60

    private struct Key: Equatable {
        let startup: ChannelSection
        let playlist: Int
        let library: Int
        let additions: Int
    }

    func body(content: Content) -> some View {
        content.task(id: Key(
            startup: startup, playlist: store.revision,
            library: library.revision, additions: additions.revision
        )) {
            // Several of these change together at launch.
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await save()
        }
    }

    private func save() async {
        let sections = Sections(store: store, library: library, additions: additions)
        let section = sections.resolveStartup(startup)
        guard sections.isKnown(section), let channels = sections.channels(in: section) else { return }
        let top = await Task.detached {
            Array(Sections.filter(channels, section: section).prefix(Self.maxChannels))
        }.value
        guard !Task.isCancelled else { return }
        StartupPreview(
            playlistURL: store.shownURL,
            section: section.rawValue,
            groups: store.groups,
            channels: top,
            dates: section == .recentlyAdded
                ? additions.dates.filter { entry in top.contains { $0.id == entry.key } } : [:]
        ).save()
    }
}
