import Foundation

/// How far a playlist update has got. Separate from `PlaylistStore`, so that only the
/// progress bar redraws while it moves.
@MainActor
final class UpdateProgress: ObservableObject {
    /// nil while the size of the download isn't known.
    @Published private(set) var fraction: Double?

    func reset() { fraction = nil }
    func advance(to value: Double) { fraction = max(fraction ?? 0, value) }
}

/// Reports how much of a download has arrived.
final class DownloadWatcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let typicalSize: Int64
    private let report: @Sendable (Double) -> Void
    private let lock = NSLock()
    private var observation: NSKeyValueObservation?
    private var lastPercent = -1

    /// - Parameter typicalSize: Used when the server doesn't say how big the file is,
    ///   which is usual for IPTV playlists. 0 if unknown.
    init(typicalSize: Int64, report: @escaping @Sendable (Double) -> Void) {
        self.typicalSize = typicalSize
        self.report = report
    }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        observation = task.observe(\.countOfBytesReceived) { [weak self] task, _ in
            self?.update(received: task.countOfBytesReceived, expected: task.countOfBytesExpectedToReceive)
        }
    }

    private func update(received: Int64, expected: Int64) {
        // A compressed download can report fewer expected bytes than it delivers.
        let total = expected >= received ? expected : typicalSize
        guard received > 0, total > 0 else { return }
        let percent = Int(min(received * 100 / total, 100))
        lock.lock()
        let isNew = percent > lastPercent
        if isNew { lastPercent = percent }
        lock.unlock()
        if isNew { report(Double(percent) / 100) }
    }
}
