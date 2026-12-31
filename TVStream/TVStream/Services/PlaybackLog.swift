import Foundation
import VLCKitSPM

/// Collects what the player says while it opens a stream, for the details page.
final class PlaybackLog: NSObject, VLCLogging, @unchecked Sendable {
    static let shared = PlaybackLog()

    private static let limit = 80

    /// VLC reads this; 1 = errors and warnings.
    var level: VLCLogLevel = VLCLogLevel(rawValue: 1)!

    private let lock = NSLock()
    private var lines: [String] = []
    private var lastMessage = ""
    private var start = Date()

    func install() {
        VLCLibrary.shared().loggers = [self]
    }

    /// VLC introduces itself to servers with this name; the checker uses the same one.
    static var userAgent: String {
        let version = VLCLibrary.shared().version.split(separator: " ").first.map(String.init) ?? "3.0.20"
        return "VLC/\(version) LibVLC/\(version)"
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        lines = []
        lastMessage = ""
        start = Date()
    }

    func add(_ message: String) {
        lock.lock()
        defer { lock.unlock() }
        guard message != lastMessage else { return }
        lastMessage = message
        lines.append(String(format: "%.1f s  ", Date().timeIntervalSince(start)) + message)
        if lines.count > Self.limit { lines.removeFirst(lines.count - Self.limit) }
    }

    var all: [String] {
        lock.lock()
        defer { lock.unlock() }
        return lines
    }

    // Called from VLC's own threads.
    func handleMessage(_ message: String, logLevel level: VLCLogLevel, context: VLCLogContext?) {
        guard level.rawValue <= 1 else { return }
        let module = context.map { "[\($0.module)] " } ?? ""
        add(module + message)
    }
}
