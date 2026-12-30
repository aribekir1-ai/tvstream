import Foundation

enum SubtitleConverter {
    static func webVTT(from data: Data) -> String? {
        let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
        guard let text else { return nil }
        return webVTT(from: text)
    }

    static func webVTT(from text: String) -> String? {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !normalized.isEmpty else { return nil }

        if normalized.hasPrefix("WEBVTT") {
            return normalized + "\n"
        }

        var cues: [String] = []
        let lines = normalized.components(separatedBy: "\n")
        var index = 0

        while index < lines.count {
            let line = lines[index]
            guard line.contains("-->") else {
                index += 1
                continue
            }

            var cue = [line.replacingOccurrences(of: ",", with: ".")]
            index += 1

            while index < lines.count,
                  !lines[index].trimmingCharacters(in: .whitespaces).isEmpty {
                cue.append(lines[index])
                index += 1
            }

            cues.append(cue.joined(separator: "\n"))
        }

        guard !cues.isEmpty else { return nil }
        return "WEBVTT\n\n" + cues.joined(separator: "\n\n") + "\n"
    }
}
