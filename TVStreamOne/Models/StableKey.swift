import Foundation

extension String {
    /// FNV-1a. Unlike `hashValue`, it stays the same between launches.
    var stableHash: UInt64 {
        utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
    }
}

extension Channel {
    /// Identifies an entry even if the provider changes the address or token in its link.
    var stableKey: UInt64 { "\(name)|\(url.lastPathComponent)".stableHash }
}

/// Compact storage for keys: tvOS allows little UserDefaults space.
extension Array where Element == UInt64 {
    init(packed data: Data) {
        self = stride(from: 0, to: data.count - data.count % 8, by: 8).map { offset in
            data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt64.self) }
        }
    }

    var packed: Data { withUnsafeBytes { Data($0) } }
}
