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

    private static let urlKey = "playlistURL"

    init() {
        playlistURL = UserDefaults.standard.string(forKey: Self.urlKey) ?? ""
    }

    func load() async {
        let trimmed = playlistURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme != nil, url.host != nil else {
            errorMessage = "Enter a full playlist URL, for example https://example.com/list.m3u"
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
                errorMessage = "The server returned HTTP \(http.statusCode)."
                return
            }

            let text = String(data: data, encoding: .utf8)
                ?? String(decoding: data, as: UTF8.self)
            let parsed = M3UParser.parse(text)

            guard !parsed.isEmpty else {
                errorMessage = "No channels were found in that playlist."
                return
            }

            channels = parsed
            groups = Array(Set(parsed.map(\.group))).sorted()
            revision += 1
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
