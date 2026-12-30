import SwiftUI

extension View {
    /// The pages every tab can push.
    @MainActor func appRoutes() -> some View {
        navigationDestination(for: Route.self) { route in
            switch route {
            case .movie(let channel):
                MovieDetailView(channel: channel)
            case .show(let show):
                ShowDetailView(show: show)
            case .guide:
                GuideView()
            }
        }
    }
}
