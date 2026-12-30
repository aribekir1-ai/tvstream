import Foundation

extension String {
    /// Lowercase without accents, so "cirak" matches "Çırak" and "ÇIRAK".
    var folded: String {
        // Dotted and dotless i aren't accents, so folding alone leaves them different.
        replacingOccurrences(of: "ı", with: "i")
            .replacingOccurrences(of: "İ", with: "i")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    /// Decodes a playlist. Older Turkish lists use Windows-1254 rather than UTF-8, and
    /// some mix both, so invalid UTF-8 is handled line by line.
    init(playlistData data: Data) {
        if let text = String(data: data, encoding: .utf8) {
            self = text
            return
        }
        self = data.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
            .map { line in
                String(data: Data(line), encoding: .utf8)
                    ?? String(data: Data(line), encoding: .windowsCP1254)
                    ?? String(decoding: line, as: UTF8.self)
            }
            .joined(separator: "\n")
    }
}
