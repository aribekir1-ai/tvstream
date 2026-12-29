import AVFoundation

struct MediaTrack: Identifiable, Hashable {
    let id: String
    let displayName: String
    let languageCode: String?
    let isForced: Bool
    let isClosedCaption: Bool

    init?(option: AVMediaSelectionOption) {
        let tag = option.extendedLanguageTag ?? option.locale?.identifier
        let name = option.displayName
        guard !name.isEmpty || tag != nil else { return nil }

        displayName = name.isEmpty ? (tag ?? "Unknown") : name
        languageCode = tag
        isForced = option.hasMediaCharacteristic(.containsOnlyForcedSubtitles)
        isClosedCaption = option.hasMediaCharacteristic(.containsClosedCaptions)
        id = [
            displayName,
            tag ?? "",
            isForced ? "forced" : "",
            isClosedCaption ? "cc" : ""
        ].joined(separator: "|")
    }
}

enum LanguageMatcher {
    static func normalize(_ tag: String?) -> String? {
        guard let tag else { return nil }
        let trimmed = tag.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        return trimmed
            .replacingOccurrences(of: "_", with: "-")
            .lowercased()
    }

    private static func base(_ tag: String) -> String {
        String(tag.split(separator: "-").first ?? Substring(tag))
    }

    static func matches(_ candidate: String?, _ preferred: String?) -> Bool {
        guard let candidate = normalize(candidate),
              let preferred = normalize(preferred)
        else { return false }
        if candidate == preferred { return true }
        return base(candidate) == base(preferred)
    }

    static func bestMatch(in tracks: [MediaTrack], preferred: String?) -> MediaTrack? {
        guard let preferred = normalize(preferred) else { return nil }
        if let exact = tracks.first(where: { normalize($0.languageCode) == preferred }) {
            return exact
        }
        return tracks.first { matches($0.languageCode, preferred) }
    }
}
