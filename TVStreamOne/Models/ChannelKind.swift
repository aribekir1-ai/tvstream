import Foundation

enum ChannelKind: CaseIterable {
    case video, series, channel

    init(_ item: Channel) {
        let hint = StreamHint(url: item.url)
        if hint == .live {
            self = .channel
        } else if item.url.path.lowercased().contains("/series/")
                    || Episode(title: item.name)?.isExplicit == true {
            self = .series
        } else {
            self = hint == .video ? .video : .channel
        }
    }

    var title: String {
        switch self {
        case .video: return String(localized: "Videos")
        case .series: return String(localized: "Series")
        case .channel: return String(localized: "Channels")
        }
    }
}
