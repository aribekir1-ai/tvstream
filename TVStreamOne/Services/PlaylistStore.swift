import Combine
import CryptoKit
import Foundation

@MainActor
final class PlaylistStore: ObservableObject {
    /// Empty until the playlist has been read; `preview` covers the time before that.
    @Published private(set) var channels: [Channel] = []
    @Published private(set) var groups: [String] = []
    /// Changes with every loaded playlist, so views can refilter cheaply.
    @Published private(set) var revision = 0
    /// True from the start when there is a playlist to open.
    @Published private(set) var isLoading: Bool
    @Published private(set) var errorMessage: String?
    @Published var playlistURL: String {
        didSet { UserDefaults.standard.set(playlistURL, forKey: Self.urlKey) }
    }

    let progress = UpdateProgress()
    private(set) var preview: StartupPreview
    private(set) var guideURL: URL?
    private var channelsByID: [String: Channel] = [:]
    /// The address and content the shown channels came from.
    private(set) var shownURL = ""
    private var shownDigest: SHA256Digest?
    private var refreshedAt = Date.distantPast
    private var requestedURL = ""
    private var currentLoad: Task<Void, Never>?

    /// How old the playlist may get, from the "refreshMinutes" setting.
    private static var maxAge: TimeInterval {
        let minutes = UserDefaults.standard.integer(forKey: "refreshMinutes")
        return TimeInterval(minutes > 0 ? minutes : 30) * 60
    }
    private static let urlKey = "playlistURL"
    private static let cachedURLKey = "cachedPlaylistURL"
    private nonisolated static let cacheFile = FileManager.default
        .urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("playlist.m3u")

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.urlKey) ?? ""
        let address = saved.trimmingCharacters(in: .whitespacesAndNewlines)
        let preview = StartupPreview.load(for: address)
        playlistURL = saved
        self.preview = preview
        isLoading = !address.isEmpty
        groups = preview.groups
    }

    private var address: String { playlistURL.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Whether the main screen has, or is about to have, something to show.
    var hasContent: Bool { !channels.isEmpty || !preview.channels.isEmpty || isLoading }

    /// The address was edited but hasn't been loaded yet.
    var hasNewAddress: Bool { !address.isEmpty && address != requestedURL }

    func load() async { await start(readingCache: channels.isEmpty) }

    /// Reads the last good copy, then refreshes it.
    func loadAtLaunch() async {
        if !address.isEmpty { await start(readingCache: true) }
    }

    /// Apple TV keeps apps in memory for days, so launching isn't enough to stay current.
    func refreshIfStale() async {
        guard !isLoading, !address.isEmpty,
              channels.isEmpty || address == shownURL,
              Date().timeIntervalSince(refreshedAt) > Self.maxAge
        else { return }
        await load()
    }

    /// Forgets the playlist, for when the last profile is removed or another one is chosen.
    func clear() {
        currentLoad?.cancel()
        currentLoad = nil
        channels = []
        groups = []
        channelsByID = [:]
        preview = StartupPreview()
        guideURL = nil
        shownURL = ""
        shownDigest = nil
        requestedURL = ""
        refreshedAt = Date.distantPast
        errorMessage = nil
        isLoading = false
        progress.reset()
        playlistURL = ""
        revision += 1
    }

    func channels(withIDs ids: [String]) -> [Channel] {
        ids.compactMap { channelsByID[$0] }
    }

    /// A new load replaces the one in progress, so a new address never waits for an old one.
    private func start(readingCache: Bool) async {
        currentLoad?.cancel()
        requestedURL = address
        isLoading = true
        errorMessage = nil
        progress.reset()
        let task = Task {
            let error = await update(readingCache: readingCache)
            guard !Task.isCancelled else { return }
            errorMessage = error
            isLoading = false
        }
        currentLoad = task
        await task.value
    }

    /// Returns what went wrong, if anything.
    private func update(readingCache: Bool) async -> String? {
        let address = address
        guard let url = URL(string: address), url.scheme != nil, url.host != nil else {
            return String(localized: "Enter a full playlist URL, for example https://example.com/list.m3u")
        }

        let isCached = UserDefaults.standard.string(forKey: Self.cachedURLKey) == address
            // Lets the tests check what happens after tvOS has deleted the file.
            && !UserDefaults.standard.bool(forKey: "simulatePurgedCache")
        if readingCache, isCached, let data = await Self.readCache() {
            _ = await show(data, from: address)
        }

        do {
            let (data, response) = try await download(url, typicalSize: isCached ? Self.cacheSize() : 0)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return String(localized: "The server returned HTTP \(http.statusCode).")
            }
            guard await show(data, from: address) else {
                return String(localized: "No channels were found in that playlist.")
            }
            refreshedAt = Date()
            if await Self.writeCache(data) {
                UserDefaults.standard.set(address, forKey: Self.cachedURLKey)
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private func download(_ url: URL, typicalSize: Int64) async throws -> (Data, URLResponse) {
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let watcher = DownloadWatcher(typicalSize: typicalSize) { [weak self] fraction in
            Task { @MainActor in
                guard let self, self.isLoading else { return }
                // The rest of the bar is for reading the file.
                self.progress.advance(to: fraction * 0.9)
            }
        }
        return try await URLSession.shared.data(for: request, delegate: watcher)
    }

    private nonisolated static func readCache() async -> Data? { try? Data(contentsOf: cacheFile) }

    private nonisolated static func writeCache(_ data: Data) async -> Bool {
        (try? data.write(to: cacheFile, options: .atomic)) != nil
    }

    private nonisolated static func cacheSize() -> Int64 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: cacheFile.path)
        return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    }

    // MARK: - Reading

    private struct Contents {
        let digest: SHA256Digest
        let channels: [Channel]
        let groups: [String]
        let byID: [String: Channel]
        let guideURL: URL?

        init(_ data: Data, digest: SHA256Digest) {
            let text = String(playlistData: data)
            let channels = M3UParser.parse(text)
            self.digest = digest
            self.channels = channels
            groups = Array(Set(channels.map(\.group)))
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            byID = Dictionary(channels.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            guideURL = M3UParser.guideURL(in: text)
        }
    }

    /// Returns false if there are no channels in it.
    private func show(_ data: Data, from url: String) async -> Bool {
        let shown = url == shownURL && !channels.isEmpty ? shownDigest : nil
        // Off the main thread: large playlists take seconds to read.
        let contents = await Task.detached(priority: .userInitiated) { () -> Contents? in
            let digest = SHA256.hash(data: data)
            return digest == shown ? nil : Contents(data, digest: digest)
        }.value
        guard !Task.isCancelled else { return false }
        guard let contents else { return true }
        guard !contents.channels.isEmpty else { return false }
        if preview.playlistURL != url { preview = StartupPreview() }
        shownURL = url
        shownDigest = contents.digest
        channels = contents.channels
        groups = contents.groups
        channelsByID = contents.byID
        guideURL = contents.guideURL
        revision += 1
        return true
    }
}
