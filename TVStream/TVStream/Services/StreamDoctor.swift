import Foundation

/// Why a stream didn't play, in plain words, plus everything that was found on the way.
struct StreamReport: Equatable, Sendable {
    struct Fact: Equatable, Sendable {
        let title: String
        let value: String
    }

    var reason: String
    var advice: String?
    var facts: [Fact] = []
    var log: [String] = []
}

/// Asks the server for the stream itself after the player gave up, and works out the reason.
/// User names and passwords never appear in the report.
enum StreamDoctor {
    static func examine(url: URL, userAgent: String, log: [String]) async -> StreamReport {
        let secrets = Secrets(url: url)
        var facts: [StreamReport.Fact] = []
        func note(_ title: String, _ value: String) {
            facts.append(StreamReport.Fact(title: title, value: secrets.hide(value)))
        }

        note(String(localized: "Server"), serverName(url))
        note(String(localized: "File"), url.lastPathComponent)

        var finding: Finding
        let scheme = (url.scheme ?? "").lowercased()
        if scheme == "http" || scheme == "https" {
            finding = await check(url, userAgent: userAgent, note: note)
        } else {
            finding = Finding(
                String(localized: "This link uses \(scheme.uppercased()), which can't be checked from here."),
                String(localized: "Ask the provider for an HTTP link.")
            )
        }
        if Task.isCancelled { return StreamReport(reason: finding.reason) }

        // The server's own account page often knows more than the error it sent.
        if !finding.hasMedia, let account = await Account.load(for: url, userAgent: userAgent) {
            if let status = account.status { note(String(localized: "Account status"), status) }
            if let expires = account.expires {
                note(String(localized: "Account ends"), expires.formatted(date: .abbreviated, time: .omitted))
            }
            if let limit = account.maxConnections {
                note(String(localized: "Connections in use"), "\(account.activeConnections ?? 0) / \(limit)")
            }
            if let better = account.finding(insteadOf: finding) { finding = better }
        }

        if finding.hasMedia, let better = decoderFinding(log) { finding = better }

        return StreamReport(
            reason: finding.reason,
            advice: finding.advice,
            facts: facts,
            log: log.map(secrets.hide)
        )
    }

    // MARK: - Finding

    private struct Finding {
        var reason: String
        var advice: String?
        /// The server really sent video, so the fault is not on its side.
        var hasMedia = false
        /// The server turned the request away or sent nothing.
        var isRefusal = false

        init(_ reason: String, _ advice: String? = nil, hasMedia: Bool = false, isRefusal: Bool = false) {
            self.reason = reason
            self.advice = advice
            self.hasMedia = hasMedia
            self.isRefusal = isRefusal
        }
    }

    private static func decoderFinding(_ log: [String]) -> Finding? {
        let clues = ["no suitable decoder", "could not decode", "codec not supported"]
        guard log.contains(where: { line in
            let text = line.lowercased()
            return clues.contains { text.contains($0) }
        }) else { return nil }
        return Finding(
            String(localized: "The video arrives, but this device can't decode its format."),
            String(localized: "Look for another version of this title, for example in H.264."),
            hasMedia: true
        )
    }

    // MARK: - Asking the server

    private struct Reply {
        var status = 0
        var type = ""
        var finalURL: URL
        var redirects = 0
        var data = Data()
        var firstByte: TimeInterval?
        var seconds: TimeInterval = 0
    }

    private static func check(
        _ url: URL,
        userAgent: String,
        note: (String, String) -> Void
    ) async -> Finding {
        var next = url
        // A stream list (m3u8) points to another list or to pieces of video, so follow it down.
        for step in 0..<3 {
            let reply: Reply
            do {
                reply = try await fetch(next, userAgent: userAgent)
            } catch {
                note(String(localized: "Connection"), describe(error))
                return finding(for: error, host: next.host ?? "")
            }

            if step > 0 { note(String(localized: "Next link"), next.lastPathComponent) }
            note(String(localized: "Answer"), "HTTP \(reply.status)")
            if reply.redirects > 0 {
                note(String(localized: "Sent on to"), serverName(reply.finalURL))
            }
            if !reply.type.isEmpty { note(String(localized: "Content type"), reply.type) }
            note(String(localized: "Received"), received(reply))

            guard (200..<300).contains(reply.status) else {
                if let text = readableText(reply.data) { note(String(localized: "Server message"), text) }
                return finding(forStatus: reply.status)
            }
            guard !reply.data.isEmpty else {
                return Finding(
                    String(localized: "The server accepted the request but sent no video."),
                    String(localized: "It is probably offline right now, or the account is in use on another device."),
                    isRefusal: true
                )
            }

            let text = String(decoding: reply.data.prefix(65_536), as: UTF8.self)
            guard text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("#EXTM3U")
                    || text.hasPrefix("\u{FEFF}#EXTM3U")
            else { return finding(forMedia: reply, note: note) }

            let lowered = text.lowercased()
            let locks = ["sample-aes", "skd://", "widevine", "playready", "streamingkeydelivery"]
            if locks.contains(where: { lowered.contains($0) }) {
                note(String(localized: "Format"), "HLS (DRM)")
                return Finding(
                    String(localized: "This stream is copy-protected (DRM), so it only plays in the provider's own app."),
                    nil
                )
            }
            let links = text.split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            // A list of qualities: any will do. A list of pieces: the newest one still exists.
            let link = lowered.contains("#ext-x-stream-inf") ? links.first : links.last
            guard let link, let target = URL(string: link, relativeTo: reply.finalURL)?.absoluteURL else {
                return Finding(
                    String(localized: "The stream's list is empty, so there is nothing to play."),
                    String(localized: "It is probably offline right now. Try again later."),
                    isRefusal: true
                )
            }
            next = target
        }
        return Finding(
            String(localized: "The stream's lists only point to more lists, never to a video."),
            String(localized: "The link is broken at the provider."),
            isRefusal: true
        )
    }

    private static let sampleSize = 384 * 1024
    private static let sampleSeconds: TimeInterval = 8

    private static func fetch(_ url: URL, userAgent: String) async throws -> Reply {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 12
        configuration.waitsForConnectivity = false
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let counter = RedirectCounter()
        let start = Date()
        let (bytes, response) = try await session.bytes(for: request, delegate: counter)

        var reply = Reply(finalURL: response.url ?? url)
        reply.status = (response as? HTTPURLResponse)?.statusCode ?? 0
        reply.type = response.mimeType ?? ""
        reply.redirects = counter.count
        do {
            for try await byte in bytes {
                if reply.data.isEmpty { reply.firstByte = Date().timeIntervalSince(start) }
                reply.data.append(byte)
                if reply.data.count >= sampleSize { break }
                if reply.data.count % 4096 == 0, Date().timeIntervalSince(start) > sampleSeconds { break }
            }
        } catch {
            // Some data is enough to judge by; none at all is an answer of its own.
            if reply.data.isEmpty, (200..<300).contains(reply.status) { throw error }
        }
        reply.seconds = Date().timeIntervalSince(start)
        return reply
    }

    private final class RedirectCounter: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0

        var count: Int {
            lock.lock()
            defer { lock.unlock() }
            return value
        }

        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            lock.lock()
            value += 1
            lock.unlock()
            completionHandler(request)
        }
    }

    // MARK: - Reading the answer

    private static func finding(for error: Error, host: String) -> Finding {
        let code = (error as? URLError)?.code
        switch code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff:
            return Finding(
                String(localized: "This device has no internet connection."),
                String(localized: "Check Wi-Fi or the network cable.")
            )
        case .cannotFindHost, .dnsLookupFailed:
            return Finding(
                String(localized: "The server \(host) doesn't exist or its address can't be found."),
                String(localized: "The provider may have moved. Refresh the playlist, or try another network.")
            )
        case .cannotConnectToHost:
            return Finding(
                String(localized: "The server \(host) refuses connections."),
                String(localized: "It may be down, or your internet provider blocks it."),
                isRefusal: true
            )
        case .timedOut:
            return Finding(
                String(localized: "The server \(host) didn't answer in time."),
                String(localized: "It is overloaded, offline, or blocked by your internet provider."),
                isRefusal: true
            )
        case .networkConnectionLost, .badServerResponse, .zeroByteResource:
            return Finding(
                String(localized: "The server closed the connection without sending video."),
                String(localized: "It is probably offline right now, or the account is in use on another device."),
                isRefusal: true
            )
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
            return Finding(
                String(localized: "The server's security certificate isn't valid."),
                String(localized: "Only the provider can fix this.")
            )
        case .httpTooManyRedirects:
            return Finding(
                String(localized: "The link keeps sending the player in circles."),
                String(localized: "The link is broken at the provider.")
            )
        default:
            return Finding(
                String(localized: "The connection to the server failed: \(error.localizedDescription)"),
                nil,
                isRefusal: true
            )
        }
    }

    private static func finding(forStatus status: Int) -> Finding {
        switch status {
        case 401, 403:
            return Finding(
                String(localized: "The server refuses access (HTTP \(status))."),
                String(localized: "The account may have ended, be in use on another device, or not include this title."),
                isRefusal: true
            )
        case 404, 410:
            return Finding(
                String(localized: "This title is no longer on the server (HTTP \(status))."),
                String(localized: "Refresh the playlist. If it is still listed, the provider removed the file."),
                isRefusal: true
            )
        case 429, 456, 458, 509:
            return Finding(
                String(localized: "The server says there are too many connections (HTTP \(status))."),
                String(localized: "Stop the app on other devices, wait a minute and try again."),
                isRefusal: true
            )
        case 500...599:
            return Finding(
                String(localized: "The provider's server has a fault (HTTP \(status))."),
                String(localized: "Nothing is wrong on this device. Try again later."),
                isRefusal: true
            )
        default:
            return Finding(
                String(localized: "The server answered with an error (HTTP \(status))."),
                String(localized: "The link is broken at the provider."),
                isRefusal: true
            )
        }
    }

    private static func finding(forMedia reply: Reply, note: (String, String) -> Void) -> Finding {
        guard let media = MediaSniffer.sniff(reply.data) else {
            if let text = readableText(reply.data) {
                note(String(localized: "Server message"), text)
                return Finding(
                    String(localized: "The server sent a web page or message instead of a video."),
                    String(localized: "Open Details to read it."),
                    isRefusal: true
                )
            }
            note(String(localized: "First bytes"),
                 reply.data.prefix(16).map { String(format: "%02X", $0) }.joined(separator: " "))
            return Finding(
                String(localized: "The server sent data that isn't a video format the app knows."),
                String(localized: "The file may be damaged or encrypted at the provider.")
            )
        }

        note(String(localized: "Format"), media.container)
        if !media.codecs.isEmpty {
            note(String(localized: "Codecs"), media.codecs.joined(separator: ", "))
        }
        if media.isScrambled {
            return Finding(
                String(localized: "This channel is encrypted, so no player can show it."),
                String(localized: "The provider has to fix this channel.")
            )
        }
        // Even plain SD video needs about 1 Mbit/s.
        if reply.seconds >= sampleSeconds * 0.9, megabits(reply) < 1 {
            return Finding(
                String(localized: "The server sends the video too slowly to play it."),
                String(localized: "The provider is overloaded or your connection is slow. Try again later."),
                hasMedia: true
            )
        }
        return Finding(
            String(localized: "The server sends the video now, but the player couldn't open it."),
            String(localized: "Try again. If it fails every time, open Details for the format and the player's messages."),
            hasMedia: true
        )
    }

    // MARK: - Words

    private static func megabits(_ reply: Reply) -> Double {
        Double(reply.data.count) * 8 / 1_000_000 / max(reply.seconds, 0.001)
    }

    private static func received(_ reply: Reply) -> String {
        let size = "\(reply.data.count / 1024) KB"
        guard let first = reply.firstByte else { return "0 KB" }
        return size + String(format: "  ·  %.1f s  ·  %.1f Mbit/s", first, megabits(reply))
    }

    private static func serverName(_ url: URL) -> String {
        let port = url.port.map { ":\($0)" } ?? ""
        return "\(url.scheme ?? "")://\(url.host ?? "?")\(port)"
    }

    private static func describe(_ error: Error) -> String {
        let code = (error as NSError).code
        return "\(error.localizedDescription) (\(code))"
    }

    /// The words of a short text or web page; nil when it's binary.
    private static func readableText(_ data: Data) -> String? {
        guard !data.isEmpty,
              !data.prefix(512).contains(0),
              let raw = String(data: data.prefix(4096), encoding: .utf8)
                ?? String(data: data.prefix(4096), encoding: .isoLatin1)
        else { return nil }
        let odd = raw.unicodeScalars.filter { $0.value < 32 && $0 != "\n" && $0 != "\r" && $0 != "\t" }.count
        guard odd == 0 else { return nil }
        let plain = raw
            .replacingOccurrences(of: "(?is)<(style|script)[^>]*>.*?</\\1>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "<[^>]*>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return plain.isEmpty ? nil : String(plain.prefix(200))
    }

    // MARK: - Account

    /// What an Xtream Codes server says about the account in the stream's link.
    private struct Account {
        var isAccepted = true
        var status: String?
        var expires: Date?
        var activeConnections: Int?
        var maxConnections: Int?

        static func load(for url: URL, userAgent: String) async -> Account? {
            guard let login = Secrets.login(in: url),
                  var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
            else { return nil }
            parts.path = "/player_api.php"
            parts.fragment = nil
            parts.queryItems = [
                URLQueryItem(name: "username", value: login.user),
                URLQueryItem(name: "password", value: login.password)
            ]
            guard let address = parts.url else { return nil }
            var request = URLRequest(url: address, timeoutInterval: 8)
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            guard let (data, _) = try? await URLSession.shared.data(for: request),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let info = root["user_info"] as? [String: Any]
            else { return nil }

            // Servers send numbers as either numbers or text.
            func number(_ key: String) -> Int? {
                if let value = info[key] as? NSNumber { return value.intValue }
                return (info[key] as? String).flatMap { Int($0) }
            }
            var account = Account()
            account.isAccepted = number("auth") != 0
            account.status = info["status"] as? String
            if let seconds = number("exp_date"), seconds > 0 {
                account.expires = Date(timeIntervalSince1970: TimeInterval(seconds))
            }
            account.activeConnections = number("active_cons")
            account.maxConnections = number("max_connections")
            return account
        }

        func finding(insteadOf finding: Finding) -> Finding? {
            guard isAccepted else {
                return Finding(
                    String(localized: "The provider doesn't accept this user name and password."),
                    String(localized: "Check the playlist address in Settings.")
                )
            }
            let state = (status ?? "").lowercased()
            if state == "expired" || (expires.map { $0 < Date() } ?? false) {
                return Finding(
                    String(localized: "Your subscription has ended."),
                    String(localized: "Renew it with the provider, then try again.")
                )
            }
            if state == "banned" || state == "disabled" {
                return Finding(
                    String(localized: "The provider has blocked this account."),
                    String(localized: "Contact the provider.")
                )
            }
            if finding.isRefusal, let limit = maxConnections, limit > 0,
               let active = activeConnections, active >= limit {
                return Finding(
                    String(localized: "All connections of this account are in use (\(active) of \(limit))."),
                    String(localized: "Stop the app on other devices, wait a minute and try again.")
                )
            }
            return nil
        }
    }

    // MARK: - Privacy

    /// Keeps the login out of everything that is shown.
    private struct Secrets: Sendable {
        private let words: [String]

        init(url: URL) {
            var found: [String] = []
            if let login = Self.login(in: url) { found += [login.user, login.password] }
            if let user = url.user { found.append(user) }
            if let password = url.password { found.append(password) }
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            found += items.compactMap(\.value)
            words = found.filter { $0.count >= 4 }.sorted { $0.count > $1.count }
        }

        /// Xtream links look like `/movie/user/password/123.mkv`, or `/user/password/123` for live.
        static func login(in url: URL) -> (user: String, password: String)? {
            var parts = url.pathComponents.filter { $0 != "/" }
            if let first = parts.first, ["live", "movie", "series"].contains(first.lowercased()) {
                parts.removeFirst()
            } else if parts.count == 3,
                      Int((parts[2] as NSString).deletingPathExtension) == nil {
                return nil
            }
            guard parts.count == 3 else { return nil }
            return (parts[0], parts[1])
        }

        func hide(_ text: String) -> String {
            // Links can carry other keys too, so only their server is kept.
            var result = text.replacingOccurrences(
                of: "(https?://)(?:[^/\\s@]*@)?([^/\\s'\"]+)/[^\\s'\"]*",
                with: "$1$2/…",
                options: .regularExpression
            )
            for word in words {
                result = result.replacingOccurrences(of: word, with: "•••")
            }
            return result
        }
    }
}

/// Recognises a video format from its first bytes.
enum MediaSniffer {
    struct Result {
        var container: String
        var codecs: [String] = []
        var isScrambled = false
    }

    static func sniff(_ data: Data) -> Result? {
        let bytes = [UInt8](data)
        guard bytes.count >= 12 else { return nil }
        if let stream = transportStream(bytes) { return stream }

        func has(_ text: String, at offset: Int) -> Bool {
            let wanted = Array(text.utf8)
            return bytes.count >= offset + wanted.count && Array(bytes[offset..<offset + wanted.count]) == wanted
        }
        if bytes.starts(with: [0x1A, 0x45, 0xDF, 0xA3]) {
            return Result(container: "Matroska / WebM", codecs: names(in: data, [
                ("V_MPEGH/ISO/HEVC", "HEVC (H.265)"), ("V_MPEG4/ISO/AVC", "H.264"), ("V_AV1", "AV1"),
                ("V_VP9", "VP9"), ("V_MPEG2", "MPEG-2"), ("V_MPEG4/ISO/ASP", "MPEG-4"), ("V_MS/VFW", "VFW"),
                ("A_EAC3", "E-AC-3"), ("A_AC3", "AC-3"), ("A_DTS", "DTS"), ("A_TRUEHD", "TrueHD"),
                ("A_AAC", "AAC"), ("A_OPUS", "Opus"), ("A_FLAC", "FLAC"), ("A_MPEG/L3", "MP3")
            ]))
        }
        if has("ftyp", at: 4) || has("moov", at: 4) || has("mdat", at: 4) || has("styp", at: 4) || has("moof", at: 4) {
            return Result(container: "MP4 / MOV", codecs: names(in: data, [
                ("hvc1", "HEVC (H.265)"), ("hev1", "HEVC (H.265)"), ("avc1", "H.264"), ("av01", "AV1"),
                ("mp4v", "MPEG-4"), ("ec-3", "E-AC-3"), ("ac-3", "AC-3"), ("mp4a", "AAC")
            ]))
        }
        if has("RIFF", at: 0), has("AVI", at: 8) {
            return Result(container: "AVI", codecs: names(in: data, [
                ("XVID", "Xvid"), ("DX50", "DivX"), ("DIVX", "DivX"), ("H264", "H.264")
            ]))
        }
        if has("FLV", at: 0) { return Result(container: "FLV") }
        if has("ID3", at: 0) || has("OggS", at: 0) { return Result(container: "Audio") }
        if bytes.starts(with: [0x30, 0x26, 0xB2, 0x75]) { return Result(container: "WMV / ASF") }
        if bytes.starts(with: [0, 0, 1, 0xBA]) { return Result(container: "MPEG-PS") }
        if bytes[0] == 0xFF, bytes[1] & 0xE0 == 0xE0 { return Result(container: "Audio") }
        return nil
    }

    private static func names(in data: Data, _ table: [(String, String)]) -> [String] {
        var found: [String] = []
        for (mark, name) in table where !found.contains(name) && data.range(of: Data(mark.utf8)) != nil {
            found.append(name)
        }
        return found
    }

    /// MPEG-TS: packets of 188 bytes that each start with 0x47.
    private static func transportStream(_ bytes: [UInt8]) -> Result? {
        let size = 188
        guard bytes.count >= size * 3,
              let start = (0..<size).first(where: { offset in
                  (0..<3).allSatisfy { index in
                      let place = offset + index * size
                      return place < bytes.count && bytes[place] == 0x47
                  }
              })
        else { return nil }

        var result = Result(container: "MPEG-TS")
        var programID: Int?
        var packets = 0
        var scrambled = 0
        var place = start
        while place + size <= bytes.count, bytes[place] == 0x47 {
            let packet = Array(bytes[place..<place + size])
            place += size
            let id = Int(packet[1] & 0x1F) << 8 | Int(packet[2])
            guard id != 0x1FFF else { continue }
            packets += 1
            if packet[3] & 0xC0 != 0 {
                scrambled += 1
                continue
            }
            let isStart = packet[1] & 0x40 != 0
            guard isStart, packet[3] & 0x10 != 0 else { continue }
            var body = 4
            if packet[3] & 0x20 != 0 { body += 1 + Int(packet[4]) }
            guard body < size else { continue }

            if id == 0, programID == nil {
                programID = firstProgram(packet, from: body)
            } else if id == programID, result.codecs.isEmpty {
                result.codecs = codecs(packet, from: body)
            }
        }
        result.isScrambled = packets > 20 && scrambled * 2 > packets
        return result
    }

    private static func firstProgram(_ packet: [UInt8], from body: Int) -> Int? {
        let table = body + 1 + Int(packet[body])
        guard table + 12 <= packet.count, packet[table] == 0 else { return nil }
        let length = Int(packet[table + 1] & 0x0F) << 8 | Int(packet[table + 2])
        var entry = table + 8
        let end = min(table + 3 + length - 4, packet.count)
        while entry + 4 <= end {
            let number = Int(packet[entry]) << 8 | Int(packet[entry + 1])
            // Number 0 points to network information, not to a programme.
            if number != 0 { return Int(packet[entry + 2] & 0x1F) << 8 | Int(packet[entry + 3]) }
            entry += 4
        }
        return nil
    }

    private static func codecs(_ packet: [UInt8], from body: Int) -> [String] {
        let table = body + 1 + Int(packet[body])
        guard table + 12 <= packet.count, packet[table] == 2 else { return [] }
        let length = Int(packet[table + 1] & 0x0F) << 8 | Int(packet[table + 2])
        let end = min(table + 3 + length - 4, packet.count)
        var entry = table + 12 + (Int(packet[table + 10] & 0x0F) << 8 | Int(packet[table + 11]))
        var found: [String] = []
        while entry + 5 <= end {
            let name: String?
            switch packet[entry] {
            case 0x01: name = "MPEG-1"
            case 0x02: name = "MPEG-2"
            case 0x03, 0x04: name = "MP2 / MP3"
            case 0x0F, 0x11: name = "AAC"
            case 0x10: name = "MPEG-4"
            case 0x1B: name = "H.264"
            case 0x24: name = "HEVC (H.265)"
            case 0x81: name = "AC-3"
            case 0x87: name = "E-AC-3"
            default: name = nil
            }
            if let name, !found.contains(name) { found.append(name) }
            entry += 5 + (Int(packet[entry + 3] & 0x0F) << 8 | Int(packet[entry + 4]))
        }
        return found
    }
}
