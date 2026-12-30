import CryptoKit
import Foundation
import SwiftUI

/// A PIN that keeps chosen groups out of sight, and groups that are never shown.
@MainActor
final class ParentalControl: ObservableObject {
    @Published private(set) var hasPIN: Bool
    /// False at every launch.
    @Published private(set) var isUnlocked = false
    @Published private(set) var lockedGroups: Set<String>
    @Published private(set) var hiddenGroups: Set<String>
    /// Changes whenever `excludedGroups` may have changed.
    @Published private(set) var revision = 0

    private var pinHash: String

    private static let pinKey = "parentalPIN"
    private static let lockedKey = "parentalLockedGroups"
    private static let hiddenKey = "parentalHiddenGroups"

    init() {
        let defaults = UserDefaults.standard
        let hash = defaults.string(forKey: Self.pinKey) ?? ""
        pinHash = hash
        hasPIN = !hash.isEmpty
        lockedGroups = Set(defaults.stringArray(forKey: Self.lockedKey) ?? [])
        hiddenGroups = Set(defaults.stringArray(forKey: Self.hiddenKey) ?? [])
    }

    var excludedGroups: Set<String> {
        if hasPIN && !isUnlocked { return hiddenGroups.union(lockedGroups) }
        return hiddenGroups
    }

    /// Takes four digits; anything else is ignored. Whoever sets the PIN stays unlocked.
    func setPIN(_ pin: String) {
        guard Self.isValid(pin) else { return }
        pinHash = Self.hash(pin)
        UserDefaults.standard.set(pinHash, forKey: Self.pinKey)
        hasPIN = true
        isUnlocked = true
        revision += 1
    }

    func removePIN() {
        pinHash = ""
        UserDefaults.standard.removeObject(forKey: Self.pinKey)
        hasPIN = false
        isUnlocked = false
        revision += 1
    }

    @discardableResult
    func unlock(with pin: String) -> Bool {
        guard check(pin) else { return false }
        if !isUnlocked {
            isUnlocked = true
            revision += 1
        }
        return true
    }

    func check(_ pin: String) -> Bool {
        hasPIN && Self.hash(pin) == pinHash
    }

    func lock() {
        guard isUnlocked else { return }
        isUnlocked = false
        revision += 1
    }

    func setLocked(_ locked: Bool, group: String) {
        guard lockedGroups.contains(group) != locked else { return }
        if locked {
            lockedGroups.insert(group)
        } else {
            lockedGroups.remove(group)
        }
        UserDefaults.standard.set(lockedGroups.sorted(), forKey: Self.lockedKey)
        revision += 1
    }

    func setHidden(_ hidden: Bool, group: String) {
        guard hiddenGroups.contains(group) != hidden else { return }
        if hidden {
            hiddenGroups.insert(group)
        } else {
            hiddenGroups.remove(group)
        }
        UserDefaults.standard.set(hiddenGroups.sorted(), forKey: Self.hiddenKey)
        revision += 1
    }

    private static func isValid(_ pin: String) -> Bool {
        pin.count == 4 && pin.allSatisfy { "0123456789".contains($0) }
    }

    private static func hash(_ pin: String) -> String {
        let digest = SHA256.hash(data: Data(pin.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
