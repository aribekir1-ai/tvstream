import SwiftUI

/// How long a film or episode is, such as "40min" or "2h30m". Empty until it is known.
struct VideoLength: View {
    let channel: Channel
    /// On a dark capsule, for use over artwork.
    var isBadge = false

    @EnvironmentObject private var store: PlaylistStore
    @EnvironmentObject private var additions: AdditionsStore
    @EnvironmentObject private var durations: DurationStore
    @State private var seconds: Int?

    /// The provider can only be asked once the playlist, and for episodes its shows, are known.
    private struct Key: Equatable {
        let channel: String
        let playlistURL: String
        let additions: Int
    }

    private var label: String? {
        (seconds ?? durations.saved(channel)).map { DurationStore.label(seconds: $0) }
    }

    var body: some View {
        let hasBadge = isBadge && label != nil
        // Always a view, even when empty, so that the task below runs.
        Text(verbatim: label ?? "")
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, hasBadge ? (Platform.isTV ? 10 : 6) : 0)
            .padding(.vertical, hasBadge ? (Platform.isTV ? 4 : 2) : 0)
            .background(Color.black.opacity(hasBadge ? 0.7 : 0), in: Capsule())
            .task(id: Key(
                channel: channel.id, playlistURL: store.shownURL, additions: additions.revision
            )) {
                let found = await durations.find(
                    channel, playlistURL: store.shownURL, seriesID: additions.seriesID(for: channel)
                )
                if let found { seconds = found }
            }
    }
}
