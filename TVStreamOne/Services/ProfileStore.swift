import Foundation
import SwiftUI

/// The saved playlists and which one is in use.
@MainActor
final class ProfileStore: ObservableObject {
    @Published private(set) var profiles: [PlaylistProfile]
    @Published private(set) var activeID: UUID?

    private static let profilesKey = "profiles"
    private static let activeKey = "activeProfile"
    private static let urlKey = "playlistURL"

    var active: PlaylistProfile? {
        guard let activeID else { return nil }
        return profiles.first { $0.id == activeID }
    }

    init() {
        let defaults = UserDefaults.standard
        var loaded: [PlaylistProfile] = []
        if let data = defaults.data(forKey: Self.profilesKey),
           let decoded = try? JSONDecoder().decode([PlaylistProfile].self, from: data) {
            loaded = decoded
        }
        var activeID: UUID?
        if let text = defaults.string(forKey: Self.activeKey), let id = UUID(uuidString: text),
           loaded.contains(where: { $0.id == id }) {
            activeID = id
        }

        var needsSave = false
        if loaded.isEmpty {
            // The address of the old app, or one given as a launch argument.
            let address = (defaults.string(forKey: Self.urlKey) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !address.isEmpty {
                let profile = PlaylistProfile(name: String(localized: "My Playlist"), source: .url(address))
                loaded = [profile]
                activeID = profile.id
                needsSave = true
            }
        } else if activeID == nil {
            activeID = loaded.first?.id
            needsSave = true
        }

        profiles = loaded
        self.activeID = activeID
        if needsSave { save() }
    }

    /// Points the store at the active profile if it has no address yet, then loads.
    func syncAtLaunch(with store: PlaylistStore) async {
        let current = store.playlistURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if current.isEmpty, let active {
            store.playlistURL = active.playlistURL
        }
        await store.loadAtLaunch()
    }

    func add(_ profile: PlaylistProfile, in store: PlaylistStore) async {
        if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[index] = profile
        } else {
            profiles.append(profile)
        }
        activeID = profile.id
        save()
        await open(profile, in: store)
    }

    func update(_ profile: PlaylistProfile, in store: PlaylistStore) async {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else {
            await add(profile, in: store)
            return
        }
        profiles[index] = profile
        save()
        if profile.id == activeID {
            await open(profile, in: store)
        }
    }

    func remove(_ profile: PlaylistProfile, in store: PlaylistStore) async {
        let wasActive = profile.id == activeID
        profiles.removeAll { $0.id == profile.id }
        guard wasActive else {
            save()
            return
        }
        if let next = profiles.first {
            activeID = next.id
            save()
            await open(next, in: store)
        } else {
            activeID = nil
            save()
            store.clear()
        }
    }

    func activate(_ profile: PlaylistProfile, in store: PlaylistStore) async {
        guard profiles.contains(where: { $0.id == profile.id }) else { return }
        activeID = profile.id
        save()
        await open(profile, in: store)
    }

    /// Shows the profile's playlist. Nothing is thrown away when the address is the same.
    private func open(_ profile: PlaylistProfile, in store: PlaylistStore) async {
        let address = profile.playlistURL
        if store.playlistURL.trimmingCharacters(in: .whitespacesAndNewlines) != address {
            store.clear()
            store.playlistURL = address
        }
        await store.load()
    }

    private func save() {
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(profiles) {
            defaults.set(data, forKey: Self.profilesKey)
        }
        if let activeID {
            defaults.set(activeID.uuidString, forKey: Self.activeKey)
        } else {
            defaults.removeObject(forKey: Self.activeKey)
        }
    }
}
