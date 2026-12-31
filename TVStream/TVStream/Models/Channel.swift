import Foundation

struct Channel: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let url: URL
    let group: String
    let logo: URL?
    /// Lowercased `tvg-id`, which links the channel to the TV guide.
    let guideID: String?
    /// Seconds, when the playlist gives a length.
    var duration: Int?

    static func makeID(name: String, url: String) -> String {
        "\(name)|\(url)"
    }
}

/// What the URL alone says about a stream. IPTV providers put live channels under
/// `/live/` and on-demand titles under `/movie/` or `/series/`.
enum StreamHint {
    case live, video, unknown

    private static let videoExtensions: Set<String> = [
        "mp4", "mkv", "avi", "mov", "m4v", "webm", "wmv", "flv", "mpg", "mpeg"
    ]

    init(url: URL) {
        let path = url.path.lowercased()
        if path.contains("/live/") {
            self = .live
        } else if path.contains("/movie/") || path.contains("/series/")
                    || Self.videoExtensions.contains(url.pathExtension.lowercased()) {
            self = .video
        } else {
            self = .unknown
        }
    }
}
