import Combine
import Compression
import Foundation

struct Programme: Equatable, Sendable {
    let title: String
    let start: Date
    let end: Date
}

/// Loads the XMLTV guide a playlist links to and answers what's on now and next.
@MainActor
final class GuideStore: ObservableObject {
    @Published private var schedule: [String: [Programme]] = [:] {
        didSet { revision += 1 }
    }
    private var loadedURL: URL?
    private var loadedAt = Date.distantPast
    private static let maxAge: TimeInterval = 4 * 3600

    func load(url: URL?, channels: [Channel]) async {
        guard let url else {
            schedule = [:]
            loadedURL = nil
            return
        }
        guard url != loadedURL || Date().timeIntervalSince(loadedAt) > Self.maxAge else { return }

        let wanted = Set(channels.compactMap(\.guideID)).union(channels.map { $0.name.folded })
        // The guide is optional, so a failure just means no programme titles.
        guard let (file, response) = try? await URLSession.shared.download(from: url),
              (response as? HTTPURLResponse)?.statusCode ?? 200 == 200
        else { return }
        let result = await Task.detached(priority: .utility) {
            defer { try? FileManager.default.removeItem(at: file) }
            return XMLTVParser.parse(file: file, wanted: wanted, now: Date())
        }.value
        guard !Task.isCancelled, !result.isEmpty else { return }
        schedule = result
        loadedURL = url
        loadedAt = Date()
    }

    func nowAndNext(for channel: Channel, at date: Date = Date()) -> (now: Programme?, next: Programme?) {
        guard !schedule.isEmpty else { return (nil, nil) }
        let programmes = channel.guideID.flatMap { schedule[$0] }
            ?? schedule[channel.name.folded] ?? []
        let now = programmes.first { $0.start <= date && date < $0.end }
        let next = programmes.first { $0.start > date }
        return (now, next)
    }

    /// True once a guide with at least one programme is loaded.
    var hasGuide: Bool { !schedule.isEmpty }

    /// Goes up each time the guide changes, so views can redo their work.
    private(set) var revision = 0

    /// The names and guide IDs that have programmes. Safe to hand to a background task.
    var guideKeys: Set<String> { Set(schedule.keys) }

    /// The programme on air at `date` followed by the later ones, in order.
    func programmes(for channel: Channel, from date: Date = Date()) -> [Programme] {
        guard !schedule.isEmpty else { return [] }
        let programmes = channel.guideID.flatMap { schedule[$0] }
            ?? schedule[channel.name.folded] ?? []
        return programmes.filter { $0.end > date }
    }
}

/// Streaming XMLTV reader. Guides can be hundreds of MB, so only the wanted channels
/// and the next 24 hours are kept.
final class XMLTVParser: NSObject, XMLParserDelegate {
    private let wanted: Set<String>
    private let from: Date
    private let to: Date
    private var schedule: [String: [Programme]] = [:]
    /// Guide channel ID to the keys it is stored under.
    private var keys: [String: Set<String>] = [:]
    private var channelID: String?
    private var current: (id: String, start: Date, end: Date)?
    private var title: String?
    private var text = ""
    private var isCapturing = false

    private init(wanted: Set<String>, now: Date) {
        self.wanted = wanted
        from = now
        to = now.addingTimeInterval(24 * 3600)
    }

    static func parse(file: URL, wanted: Set<String>, now: Date) -> [String: [Programme]] {
        var source = file
        var unpacked: URL?
        defer { if let unpacked { try? FileManager.default.removeItem(at: unpacked) } }
        if let data = try? Data(contentsOf: file, options: .mappedIfSafe), data.starts(with: [0x1f, 0x8b]) {
            guard let result = try? gunzip(data) else { return [:] }
            unpacked = result
            source = result
        }
        guard let stream = InputStream(url: source) else { return [:] }
        let delegate = XMLTVParser(wanted: wanted, now: now)
        let parser = XMLParser(stream: stream)
        parser.delegate = delegate
        parser.parse()
        return delegate.schedule.mapValues { $0.sorted { $0.start < $1.start } }
    }

    private static func gunzip(_ data: Data) throws -> URL {
        // Skip the gzip header; Compression only reads the raw deflate data inside.
        var offset = 10
        let flags = data.count > 18 ? data[3] : 0
        if flags & 4 != 0 { offset += 2 + Int(data[offset]) + Int(data[offset + 1]) << 8 }
        for flag: UInt8 in [8, 16] where flags & flag != 0 {
            while offset < data.count, data[offset] != 0 { offset += 1 }
            offset += 1
        }
        if flags & 2 != 0 { offset += 2 }
        guard offset < data.count - 8 else { throw CocoaError(.fileReadCorruptFile) }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        let filter = try OutputFilter(.decompress, using: .zlib) { chunk in
            if let chunk { try handle.write(contentsOf: chunk) }
        }
        let end = data.count - 8
        while offset < end {
            let next = min(offset + 1 << 18, end)
            try filter.write(data[offset..<next])
            offset = next
        }
        try filter.finalize()
        return url
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        switch name {
        case "channel":
            channelID = attributes["id"]?.lowercased()
            if let id = channelID, wanted.contains(id) { keys[id, default: []].insert(id) }
        case "display-name":
            isCapturing = channelID != nil
            text = ""
        case "programme":
            guard let id = attributes["channel"]?.lowercased(),
                  keys[id] != nil || wanted.contains(id),
                  let start = Self.date(attributes["start"]),
                  let end = Self.date(attributes["stop"]),
                  end > from, start < to
            else { return }
            current = (id, start, end)
            title = nil
        case "title":
            isCapturing = current != nil && title == nil
            text = ""
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if isCapturing { text += string }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?,
                qualifiedName: String?) {
        switch name {
        case "display-name":
            let key = text.trimmingCharacters(in: .whitespacesAndNewlines).folded
            if let id = channelID, wanted.contains(key) { keys[id, default: []].insert(key) }
            isCapturing = false
        case "channel":
            channelID = nil
        case "title":
            if isCapturing { title = text.trimmingCharacters(in: .whitespacesAndNewlines) }
            isCapturing = false
        case "programme":
            if let current, let title, !title.isEmpty {
                let programme = Programme(title: title, start: current.start, end: current.end)
                for key in keys[current.id] ?? [current.id] {
                    schedule[key, default: []].append(programme)
                }
            }
            current = nil
        default:
            break
        }
    }

    /// Reads "20261228213000 +0300". DateFormatter is too slow for this many entries.
    static func date(_ value: String?) -> Date? {
        guard let value else { return nil }
        let parts = value.split(separator: " ")
        guard let digits = parts.first, digits.count >= 12, let number = Int(digits.prefix(12)) else { return nil }
        let seconds = Int(digits.dropFirst(12).prefix(2)) ?? 0
        let (year, month, day) = (number / 100_000_000, number / 1_000_000 % 100, number / 10_000 % 100)
        let (hour, minute) = (number / 100 % 100, number % 100)

        // Days since 1970 in the Gregorian calendar, counting years from March.
        let y = month <= 2 ? year - 1 : year
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let days = 365 * y + y / 4 - y / 100 + y / 400 + dayOfYear - 719_468

        var offset = 0
        if parts.count > 1, let zone = Int(parts[1]) {
            offset = (zone / 100 * 60 + zone % 100) * 60
        }
        return Date(timeIntervalSince1970: Double(days * 86_400 + hour * 3600 + minute * 60 + seconds - offset))
    }
}
