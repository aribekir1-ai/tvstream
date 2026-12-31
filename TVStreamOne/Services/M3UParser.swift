import Foundation

enum M3UParser {
    private struct Pending {
        var name: String
        var group: String
        var logo: URL?
        var guideID: String?
        var duration: Int?
    }

    private static let streamSchemes: Set<String> = ["http", "https", "rtmp", "rtsp", "udp", "rtp"]

    private static let attributePattern = try? NSRegularExpression(pattern: "([A-Za-z0-9_-]+)=\"([^\"]*)\"")

    static func parse(_ text: String) -> [Channel] {
        var channels: [Channel] = []
        var pending: Pending?
        var seenIDs: [String: Int] = [:]
        var currentGroup = "Ungrouped"

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }

            if line.hasPrefix("#EXTINF:") {
                pending = parseExtInf(line, fallbackGroup: currentGroup)
            } else if line.hasPrefix("#EXTGRP:") {
                let group = String(line.dropFirst("#EXTGRP:".count))
                    .trimmingCharacters(in: .whitespaces)
                if !group.isEmpty {
                    currentGroup = group
                    if pending != nil { pending?.group = group }
                }
            } else if line.hasPrefix("#") {
                continue
            } else if let url = streamURL(from: line), let info = pending {
                // Playlists often repeat an entry; duplicate IDs break grid focus.
                let baseID = Channel.makeID(name: info.name, url: line)
                let repeats = seenIDs[baseID, default: 0]
                seenIDs[baseID] = repeats + 1
                channels.append(
                    Channel(
                        id: repeats == 0 ? baseID : "\(baseID)|\(repeats)",
                        name: info.name,
                        url: url,
                        group: info.group,
                        logo: info.logo,
                        guideID: info.guideID,
                        duration: info.duration
                    )
                )
                pending = nil
            }
        }

        return channels
    }

    /// The XMLTV guide link from the `#EXTM3U` header, if there is one.
    static func guideURL(in text: String) -> URL? {
        guard let header = text.split(whereSeparator: \.isNewline).first(where: { $0.contains("#EXTM3U") })
        else { return nil }
        let attributes = parseAttributes(String(header))
        let value = attributes["x-tvg-url"] ?? attributes["url-tvg"]
        // Some playlists list several guides; the first is the main one.
        return value?.split(separator: ",").first
            .flatMap { URL(string: $0.trimmingCharacters(in: .whitespaces)) }
    }

    private static func streamURL(from line: String) -> URL? {
        guard let url = URL(string: line),
              let scheme = url.scheme?.lowercased(),
              streamSchemes.contains(scheme),
              url.host != nil
        else { return nil }
        return url
    }

    private static func parseExtInf(_ line: String, fallbackGroup: String) -> Pending {
        let body = String(line.dropFirst("#EXTINF:".count))

        var inQuotes = false
        var splitIndex: String.Index?
        var index = body.startIndex
        while index < body.endIndex {
            let character = body[index]
            if character == "\"" {
                inQuotes.toggle()
            } else if character == "," && !inQuotes {
                splitIndex = index
                break
            }
            index = body.index(after: index)
        }

        let attributePart: String
        let namePart: String
        if let split = splitIndex {
            attributePart = String(body[body.startIndex..<split])
            namePart = String(body[body.index(after: split)...])
                .trimmingCharacters(in: .whitespaces)
        } else {
            attributePart = body
            namePart = ""
        }

        let attributes = parseAttributes(attributePart)

        let resolvedName: String
        if !namePart.isEmpty {
            resolvedName = namePart
        } else if let tvgName = attributes["tvg-name"], !tvgName.isEmpty {
            resolvedName = tvgName
        } else {
            resolvedName = "Unnamed"
        }

        let resolvedGroup: String
        if let group = attributes["group-title"], !group.isEmpty {
            resolvedGroup = group
        } else {
            resolvedGroup = fallbackGroup
        }

        let logo = attributes["tvg-logo"].flatMap { $0.isEmpty ? nil : URL(string: $0) }

        let guideID = attributes["tvg-id"].flatMap { $0.isEmpty ? nil : $0.lowercased() }

        // "#EXTINF:5400 …": seconds. Most playlists write -1 or 0 instead.
        let seconds = Int(attributePart.prefix { $0.isNumber }) ?? 0

        return Pending(
            name: resolvedName, group: resolvedGroup, logo: logo, guideID: guideID,
            duration: seconds >= 60 ? seconds : nil
        )
    }

    private static func parseAttributes(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        guard let regex = attributePattern else { return result }
        let source = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: source.length))
        for match in matches where match.numberOfRanges == 3 {
            let key = source.substring(with: match.range(at: 1)).lowercased()
            let value = source.substring(with: match.range(at: 2))
            result[key] = value
        }
        return result
    }
}
