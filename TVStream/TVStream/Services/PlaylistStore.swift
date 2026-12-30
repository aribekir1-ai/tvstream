import Combine
import Foundation

@MainActor
final class PlaylistStore: ObservableObject {
    @Published private(set) var channels: [Channel] = []
    @Published private(set) var groups: [String] = []
    /// Changes with every loaded playlist, so views can refilter cheaply.
    @Published private(set) var revision = 0
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published var playlistURL: String {
        didSet { UserDefaults.standard.set(playlistURL, forKey: Self.urlKey) }
    }

    private(set) var guideURL: URL?
    private var channelsByID: [String: Channel] = [:]
    private var shownText = ""
    /// The address the shown channels came from.
    private(set) var shownURL = ""
    private var refreshedAt = Date()
    private static let maxAge: TimeInterval = 30 * 60

    private static let urlKey = "playlistURL"
    private static let cachedURLKey = "cachedPlaylistURL"
    private static let cacheFile = FileManager.default
        .urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("playlist.m3u")

    init() {
        playlistURL = UserDefaults.standard.string(forKey: Self.urlKey) ?? ""
    }

    func load() async {
        let trimmed = playlistURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme != nil, url.host != nil else {
            errorMessage = String(localized: "Enter a full playlist URL, for example https://example.com/list.m3u")
            return
        }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 30
            request.cachePolicy = .reloadIgnoringLocalCacheData

            let (data, response) = try await URLSession.shared.data(for: request)

            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                errorMessage = String(localized: "The server returned HTTP \(http.statusCode).")
                return
            }

            let text = String(playlistData: data)
            guard await show(text, from: trimmed) else {
                errorMessage = String(localized: "No channels were found in that playlist.")
                return
            }
            refreshedAt = Date()
            if (try? data.write(to: Self.cacheFile, options: .atomic)) != nil {
                UserDefaults.standard.set(trimmed, forKey: Self.cachedURLKey)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Shows the last good copy at once, then refreshes it.
    func loadAtLaunch() async {
        let trimmed = playlistURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if UserDefaults.standard.string(forKey: Self.cachedURLKey) == trimmed,
           let data = try? Data(contentsOf: Self.cacheFile) {
            _ = await show(String(playlistData: data), from: trimmed)
        }
        await load()
    }

    /// Apple TV keeps apps in memory for days, so launching isn't enough to stay current.
    func refreshIfStale() async {
        guard !channels.isEmpty, !isLoading, Date().timeIntervalSince(refreshedAt) > Self.maxAge,
              playlistURL.trimmingCharacters(in: .whitespacesAndNewlines) == shownURL
        else { return }
        await load()
    }

    func channels(withIDs ids: [String]) -> [Channel] {
        ids.compactMap { channelsByID[$0] }
    }

    private func show(_ text: String, from url: String) async -> Bool {
        if !channels.isEmpty, text == shownText, url == shownURL { return true }
        // Off the main thread: large playlists take seconds to parse.
        let result = await Task.detached(priority: .userInitiated) {
            let channels = M3UParser.parse(text)
            return (
                channels: channels,
                groups: Array(Set(channels.map(\.group))).sorted { $0.localizedStandardCompare($1) == .orderedAscending },
                byID: Dictionary(channels.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }),
                guide: M3UParser.guideURL(in: text)
            )
        }.value
        guard !result.channels.isEmpty else { return false }
        shownText = text
        shownURL = url
        channels = result.channels
        groups = result.groups
        channelsByID = result.byID
        guideURL = result.guide
        revision += 1
        return true
    }
}
