import SwiftUI

struct RootView: View {
    @EnvironmentObject private var store: PlaylistStore
    @EnvironmentObject private var additions: AdditionsStore
    @EnvironmentObject private var guide: GuideStore
    @EnvironmentObject private var profiles: ProfileStore
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var parental: ParentalControl
    @EnvironmentObject private var catalog: Catalog
    @EnvironmentObject private var player: PlayerCoordinator
    @Environment(\.scenePhase) private var scenePhase

    /// Read straight from the saved setting, so the first frame already shows the right tab.
    @State private var tab = AppSettings.Tab(
        rawValue: UserDefaults.standard.string(forKey: "startupTab") ?? ""
    ) ?? .home

    private struct CatalogKey: Equatable {
        let playlist: Int
        let parental: Int
    }

    init() {}

    var body: some View {
        Group {
            if profiles.profiles.isEmpty && !store.hasContent {
                WelcomeView()
            } else {
                tabs
            }
        }
        .tint(settings.accent.color)
        .preferredColorScheme(.dark)
        .task {
            await profiles.syncAtLaunch(with: store)
        }
        .task(id: store.revision) {
            await additions.update(channels: store.channels, playlistURL: store.shownURL)
            await guide.load(url: store.guideURL, channels: store.channels)
        }
        .task(id: CatalogKey(playlist: store.revision, parental: parental.revision)) {
            await catalog.rebuild(
                channels: store.channels.isEmpty ? store.preview.channels : store.channels,
                excluding: parental.excludedGroups
            )
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await store.refreshIfStale() }
            } else if phase == .background {
                parental.lock()
            }
        }
        .fullScreenCover(item: $player.request) { request in
            PlayerView(channel: request.channel, siblings: request.siblings)
        }
        .modifier(StartupPreviewSaver())
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            ForEach(AppSettings.Tab.allCases) { item in
                NavigationStack {
                    screen(for: item)
                        .appRoutes()
                }
                .tabItem {
                    Label(item.title, systemImage: item.icon)
                        .accessibilityIdentifier("tab-\(item.rawValue)")
                }
                .tag(item)
            }
        }
    }

    @ViewBuilder
    private func screen(for item: AppSettings.Tab) -> some View {
        switch item {
        case .home: HomeView()
        case .live: LiveView()
        case .movies: MoviesView()
        case .series: SeriesView()
        case .search: SearchView()
        case .settings: SettingsView()
        }
    }
}
