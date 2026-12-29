import AVFoundation
import SwiftUI

@MainActor
final class PlaybackModel: ObservableObject {
    static let speeds: [Float] = [0.5, 1.0, 1.5, 2.0, 3.0, 4.0]
    static let maxRateWithoutFastForward: Float = 2.0
    static let subtitlesOff = "off"

    private static let preferredRateKey = "preferredRate"
    private static let preferredAudioKey = "preferredAudioLanguage"
    private static let preferredSubtitleKey = "preferredSubtitleLanguage"

    @Published private(set) var selectedRate: Float
    @Published private(set) var canExceedDoubleSpeed = true
    @Published private(set) var audioTracks: [MediaTrack] = []
    @Published private(set) var subtitleTracks: [MediaTrack] = []
    @Published private(set) var selectedAudioID: String?
    @Published private(set) var selectedSubtitleID: String?
    @Published private(set) var isLoadingTracks = false

    let player = AVPlayer()

    private var rateObservation: NSKeyValueObservation?
    private var itemObservation: NSKeyValueObservation?
    private var legibleGroup: AVMediaSelectionGroup?
    private var audibleGroup: AVMediaSelectionGroup?
    private var trackTask: Task<Void, Never>?

    init() {
        let stored = UserDefaults.standard.float(forKey: Self.preferredRateKey)
        selectedRate = Self.clamp(stored > 0 ? stored : 1.0, canFastForward: true)

        rateObservation = player.observe(\.rate, options: [.new]) { [weak self] player, _ in
            let observed = player.rate
            Task { @MainActor in
                guard let self, observed > 0 else { return }
                guard abs(observed - self.selectedRate) > 0.01 else { return }
                self.selectedRate = Self.clamp(observed, canFastForward: self.canExceedDoubleSpeed)
                UserDefaults.standard.set(self.selectedRate, forKey: Self.preferredRateKey)
            }
        }
    }

    // MARK: - Speed

    var availableSpeeds: [Float] {
        Self.availableSpeeds(canFastForward: canExceedDoubleSpeed)
    }

    static func availableSpeeds(canFastForward: Bool) -> [Float] {
        canFastForward ? speeds : speeds.filter { $0 <= maxRateWithoutFastForward }
    }

    static func clamp(_ rate: Float, canFastForward: Bool) -> Float {
        let offered = availableSpeeds(canFastForward: canFastForward)
        guard let lowest = offered.first, let highest = offered.last else { return 1.0 }
        let bounded = min(max(rate, lowest), highest)
        return offered.min { abs($0 - bounded) < abs($1 - bounded) } ?? bounded
    }

    static func label(for rate: Float) -> String {
        let formatted = rate == rate.rounded()
            ? String(Int(rate))
            : String(format: "%.1f", rate)
        return "\(formatted)×"
    }

    func apply(rate: Float) {
        let resolved = Self.clamp(rate, canFastForward: canExceedDoubleSpeed)
        selectedRate = resolved
        UserDefaults.standard.set(resolved, forKey: Self.preferredRateKey)
        player.defaultRate = resolved
        if player.rate > 0 {
            player.rate = resolved
        }
    }

    // MARK: - Loading

    func load(url: URL) {
        let item = AVPlayerItem(url: url)
        player.appliesMediaSelectionCriteriaAutomatically = false
        player.replaceCurrentItem(with: item)

        itemObservation = item.observe(\.canPlayFastForward, options: [.initial, .new]) { [weak self] item, _ in
            let allowed = item.canPlayFastForward
            Task { @MainActor in
                guard let self else { return }
                self.canExceedDoubleSpeed = allowed
                self.selectedRate = Self.clamp(self.selectedRate, canFastForward: allowed)
                self.apply(rate: self.selectedRate)
            }
        }

        apply(rate: selectedRate)
        player.play()

        trackTask?.cancel()
        trackTask = Task { [weak self] in
            await self?.loadTracks(for: item)
        }
    }

    private func loadTracks(for item: AVPlayerItem) async {
        isLoadingTracks = true
        defer { isLoadingTracks = false }

        let asset = item.asset
        let legible = try? await asset.loadMediaSelectionGroup(for: .legible)
        let audible = try? await asset.loadMediaSelectionGroup(for: .audible)

        guard !Task.isCancelled else { return }

        legibleGroup = legible
        audibleGroup = audible
        audioTracks = (audible?.options ?? []).compactMap { MediaTrack(option: $0) }
        subtitleTracks = (legible?.options ?? []).compactMap { MediaTrack(option: $0) }

        applyPreferences()
    }

    // MARK: - Selection

    func selectAudio(_ track: MediaTrack?) {
        guard let item = player.currentItem, let group = audibleGroup else { return }
        guard let track else {
            item.select(nil, in: group)
            UserDefaults.standard.removeObject(forKey: Self.preferredAudioKey)
            refreshSelection()
            return
        }
        guard let option = option(for: track, in: group) else { return }
        item.select(option, in: group)
        UserDefaults.standard.set(track.languageCode, forKey: Self.preferredAudioKey)
        refreshSelection()
    }

    func selectSubtitle(_ track: MediaTrack?) {
        guard let item = player.currentItem, let group = legibleGroup else { return }
        guard let track else {
            item.select(nil, in: group)
            UserDefaults.standard.set(Self.subtitlesOff, forKey: Self.preferredSubtitleKey)
            refreshSelection()
            return
        }
        guard let option = option(for: track, in: group) else { return }
        item.select(option, in: group)
        UserDefaults.standard.set(track.languageCode, forKey: Self.preferredSubtitleKey)
        refreshSelection()
    }

    private func option(for track: MediaTrack, in group: AVMediaSelectionGroup) -> AVMediaSelectionOption? {
        group.options.first { MediaTrack(option: $0)?.id == track.id }
    }

    private func applyPreferences() {
        guard let item = player.currentItem else { return }

        if let group = audibleGroup {
            let preferred = UserDefaults.standard.string(forKey: Self.preferredAudioKey)
            if let match = LanguageMatcher.bestMatch(in: audioTracks, preferred: preferred),
               let option = option(for: match, in: group) {
                item.select(option, in: group)
            }
        }

        if let group = legibleGroup {
            let preferred = UserDefaults.standard.string(forKey: Self.preferredSubtitleKey)
            if preferred == Self.subtitlesOff {
                item.select(nil, in: group)
            } else if let match = LanguageMatcher.bestMatch(in: subtitleTracks, preferred: preferred),
                      let option = option(for: match, in: group) {
                item.select(option, in: group)
            }
        }

        refreshSelection()
    }

    private func refreshSelection() {
        guard let item = player.currentItem else { return }

        if let group = audibleGroup {
            selectedAudioID = item.currentMediaSelection
                .selectedMediaOption(in: group)
                .flatMap { MediaTrack(option: $0)?.id }
        }

        if let group = legibleGroup {
            selectedSubtitleID = item.currentMediaSelection
                .selectedMediaOption(in: group)
                .flatMap { MediaTrack(option: $0)?.id }
        }
    }

    func stop() {
        player.pause()
        trackTask?.cancel()
        trackTask = nil
        rateObservation?.invalidate()
        rateObservation = nil
        itemObservation?.invalidate()
        itemObservation = nil
    }
}
