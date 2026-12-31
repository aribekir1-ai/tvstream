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
        .modifier(DebugAutoplay())
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            ForEach(AppSettings.Tab.allCases) { item in
                NavigationStack {
                    screen(for: item)
                        .appRoutes()
                }
                .tabItem {
                    tabLabel(for: item)
                        .accessibilityIdentifier("tab-\(item.rawValue)")
                }
                .tag(item)
            }
        }
    }

    /// Six tabs with icons don't fit the Apple TV tab bar, so it shows words and a search icon.
    @ViewBuilder
    private func tabLabel(for item: AppSettings.Tab) -> some View {
        #if os(tvOS)
        if item == .search {
            Image(systemName: item.icon)
                .accessibilityLabel(Text(item.title))
        } else {
            Text(item.title)
        }
        #else
        Label(item.title, systemImage: item.icon)
        #endif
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

/// Debug builds only: the launch argument `-debugPlay <name>` opens the player on the entry
/// with that name. The Screens workflow uses it, since nothing can press buttons there.
private struct DebugAutoplay: ViewModifier {
    @EnvironmentObject private var catalog: Catalog
    @EnvironmentObject private var player: PlayerCoordinator
    @State private var isDone = false

    func body(content: Content) -> some View {
        #if DEBUG
        content.task(id: catalog.revision) {
            guard !isDone,
                  let name = UserDefaults.standard.string(forKey: "debugPlay"),
                  let channel = catalog.snapshot.all.first(where: { $0.name == name })
            else { return }
            isDone = true
            player.play(channel, siblings: catalog.snapshot.live)
        }
        #else
        content
        #endif
    }
}
