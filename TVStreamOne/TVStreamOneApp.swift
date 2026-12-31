import SwiftUI

@main
struct TVStreamOneApp: App {
    @StateObject private var store = PlaylistStore()
    @StateObject private var library = LibraryStore()
    @StateObject private var additions = AdditionsStore()
    @StateObject private var guide = GuideStore()
    @StateObject private var durations = DurationStore()
    @StateObject private var profiles = ProfileStore()
    @StateObject private var settings = AppSettings()
    @StateObject private var parental = ParentalControl()
    @StateObject private var catalog = Catalog()
    @StateObject private var player = PlayerCoordinator()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(library)
                .environmentObject(additions)
                .environmentObject(guide)
                .environmentObject(durations)
                .environmentObject(profiles)
                .environmentObject(settings)
                .environmentObject(parental)
                .environmentObject(catalog)
                .environmentObject(player)
        }
    }
}
