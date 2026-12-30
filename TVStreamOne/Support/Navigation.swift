import Foundation
import SwiftUI

/// Pages that can be pushed onto any tab's navigation stack.
enum Route: Hashable {
    case movie(Channel)
    case show(Show)
    case guide
}

/// Opens the full-screen player from anywhere in the app.
@MainActor
final class PlayerCoordinator: ObservableObject {
    struct Request: Identifiable {
        let id: UUID
        let channel: Channel
        let siblings: [Channel]
    }

    @Published var request: Request?

    func play(_ channel: Channel, siblings: [Channel] = []) {
        request = Request(id: UUID(), channel: channel, siblings: siblings)
    }
}
