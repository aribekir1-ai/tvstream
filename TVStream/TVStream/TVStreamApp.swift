import SwiftUI

@main
struct TVStreamApp: App {
    @StateObject private var store = PlaylistStore()
    @StateObject private var library = LibraryStore()
    @StateObject private var additions = AdditionsStore()
    @StateObject private var guide = GuideStore()
    @StateObject private var durations = DurationStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(library)
                .environmentObject(additions)
                .environmentObject(guide)
                .environmentObject(durations)
        }
    }
}
