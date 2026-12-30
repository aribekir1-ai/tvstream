import Foundation

/// One saved playlist: a plain link or an Xtream Codes login.
struct PlaylistProfile: Identifiable, Codable, Hashable {
    enum Source: Codable, Hashable {
        case url(String)
        case xtream(server: String, username: String, password: String)
    }

    var id: UUID
    var name: String
    var source: Source

    init(id: UUID = UUID(), name: String, source: Source) {
        self.id = id
        self.name = name
        self.source = source
    }

    /// The address the playlist is downloaded from.
    var playlistURL: String {
        switch source {
        case .url(let address):
            return address.trimmingCharacters(in: .whitespacesAndNewlines)
        case .xtream(let server, let username, let password):
            var base = server.trimmingCharacters(in: .whitespacesAndNewlines)
            if !base.contains("://") { base = "http://" + base }
            while base.hasSuffix("/") { base.removeLast() }
            let user = Self.encoded(username.trimmingCharacters(in: .whitespacesAndNewlines))
            let pass = Self.encoded(password.trimmingCharacters(in: .whitespacesAndNewlines))
            return base + "/get.php?username=" + user + "&password=" + pass + "&type=m3u_plus&output=ts"
        }
    }

    private static func encoded(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?#/")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
