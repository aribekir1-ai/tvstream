import Foundation

struct Channel: Identifiable, Hashable {
    let id: String
    let name: String
    let url: URL
    let group: String
    let logo: URL?

    static func makeID(name: String, url: String) -> String {
        "\(name)|\(url)"
    }
}
