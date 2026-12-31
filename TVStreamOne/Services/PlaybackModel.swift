import AVFoundation
import SwiftUI
import UIKit
import VLCKitSPM

/// Drives a VLC player. VLC is used instead of AVPlayer because IPTV playlists are
/// mostly raw MPEG-TS, MKV and AVI, none of which AVPlayer can open.
@MainActor
final class PlaybackModel: NSObject, ObservableObject {
    enum Phase: Equatable {
        case loading, playing, paused, ended
        case failed(String)
    }

    static let speeds: [Float] = [0.5, 1.0, 1.25, 1.5, 2.0, 3.0, 4.0]
    static let subtitlesOff = "off"

    private static let preferredRateKey = "preferredRate"
    private static let preferredAudioKey = "preferredAudioLanguage"
    private static let preferredSubtitleKey = "preferredSubtitleLanguage"
    private static let startTimeout: Duration = .seconds(30)
    private static let maxReconnects = 3

    @Published private(set) var phase: Phase = .loading
    @Published private(set) var isBuffering = false
    /// Why the stream failed; nil while that is still being looked for.
    @Published private(set) var report: StreamReport?
    /// Milliseconds.
    @Published private(set) var position = 0
    @Published private(set) var duration = 0
    /// Where playback will continue once a scrub is confirmed; nil when not scrubbing.
    @Published private(set) var scrubTarget: Int?
    /// Speed chosen for videos. Live streams always play at 1×.
    @Published private(set) var selectedRate: Float
    @Published private(set) var audioTracks: [MediaTrack] = []
    @Published private(set) var subtitleTracks: [MediaTrack] = []
    @Published private(set) var selectedAudioID: Int32 = -1
    @Published private(set) var selectedSubtitleID: Int32 = -1
    /// Seconds until playback pauses by itself; nil when no timer is set.
    @Published private(set) var sleepRemaining: Int?

    private let player = VLCMediaPlayer()
    private var url: URL?
    private var hint = StreamHint.unknown
    private var hasStarted = false
    private var reconnects = 0
    private var resumeAt = 0
    private var pendingSeek: Int?
    private var resumeAfterScrub = false
    private var audioPreferenceApplied = false
    private var subtitlePreferenceApplied = false
    private var seekTask: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var sleepTask: Task<Void, Never>?
    private var checkTask: Task<Void, Never>?
    private weak var drawableView: UIView?
    private var aspect = AppSettings.AspectMode.fit
    /// What was last sent to VLC, so the same shape isn't sent again and again.
    private var appliedAspect = ""

    override init() {
        let stored = UserDefaults.standard.float(forKey: Self.preferredRateKey)
        selectedRate = Self.clamp(stored > 0 ? stored : 1.0)
        super.init()
        player.delegate = self
        PlaybackLog.shared.install()
    }

    // MARK: - Loading

    func attach(to view: UIView) {
        player.drawable = view
        drawableView = view
    }

    func load(url: URL, resumeAt milliseconds: Int = 0) {
        self.url = url
        resumeAt = milliseconds
        hint = StreamHint(url: url)
        reconnects = 0
        PlaybackLog.shared.clear()
        open()
    }

    func retry() {
        reconnects = 0
        PlaybackLog.shared.clear()
        if isVideo { resumeAt = max(resumeAt, position) }
        open()
    }

    private func open() {
        guard let url else { return }
        reconnectTask?.cancel()
        checkTask?.cancel()
        report = nil
        seekTask?.cancel()
        pendingSeek = nil
        scrubTarget = nil
        appliedAspect = ""
        hasStarted = false
        audioPreferenceApplied = false
        subtitlePreferenceApplied = false
        audioTracks = []
        subtitleTracks = []
        position = 0
        duration = 0
        phase = .loading

        let media = VLCMedia(url: url)
        media.addOption(":network-caching=2000")
        media.addOption(":http-reconnect")
        // Used for subtitles that aren't UTF-8; covers Turkish and Western European text.
        media.addOption(":subsdec-encoding=Windows-1254")
        if resumeAt > 0 { media.addOption(":start-time=\(resumeAt / 1000)") }
        player.media = media
        #if os(iOS)
        // Sound even with the silent switch on, and when the screen locks.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        player.play()
        UIApplication.shared.isIdleTimerDisabled = true

        watchdog?.cancel()
        watchdog = Task { [weak self] in
            try? await Task.sleep(for: Self.startTimeout)
            guard !Task.isCancelled, let self, !self.hasStarted else { return }
            self.fail(String(localized: "The stream didn't respond."))
        }
    }

    func stop() {
        player.delegate = nil
        sleepTask?.cancel()
        sleepTask = nil
        sleepRemaining = nil
        cancelTasks()
        checkTask?.cancel()
        player.stop()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func fail(_ message: String) {
        cancelTasks()
        phase = .failed(message)
        isBuffering = false
        player.stop()
        UIApplication.shared.isIdleTimerDisabled = false
        findReason()
    }

    private func findReason() {
        guard let url else { return }
        let log = PlaybackLog.shared.all
        let userAgent = PlaybackLog.userAgent
        checkTask?.cancel()
        checkTask = Task { [weak self] in
            // Many accounts allow one connection, so let the server notice the player has left.
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            let found = await StreamDoctor.examine(url: url, userAgent: userAgent, log: log)
            guard !Task.isCancelled, let self, self.hasFailed else { return }
            self.report = found
        }
    }

    private func cancelTasks() {
        watchdog?.cancel()
        reconnectTask?.cancel()
        seekTask?.cancel()
    }

    // MARK: - Transport

    /// True for on-demand titles, false for live channels.
    var isVideo: Bool {
        switch hint {
        case .video: return true
        case .live: return false
        case .unknown: return duration > 0
        }
    }

    func togglePause() {
        switch phase {
        case .playing:
            player.pause()
            phase = .paused
        case .paused:
            player.play()
            phase = .playing
        case .ended:
            resumeAt = 0
            open()
        case .loading, .failed:
            break
        }
    }

    func pause() {
        if phase == .playing { togglePause() }
    }

    /// Moves the target position at once and seeks when the presses stop, so holding
    /// the button doesn't flood the server with requests.
    func skip(seconds: Int) {
        guard canSeek else { return }
        seek(to: clampedPosition((pendingSeek ?? position) + seconds * 1000), after: .milliseconds(450))
    }

    private var canSeek: Bool {
        isVideo && duration > 0 && (phase == .playing || phase == .paused)
    }

    private func clampedPosition(_ milliseconds: Int) -> Int {
        min(max(milliseconds, 0), max(duration - 2000, 0))
    }

    private func seek(to target: Int, after delay: Duration) {
        pendingSeek = target
        position = target

        seekTask?.cancel()
        seekTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.player.time = VLCTime(int: Int32(clamping: target))
            // Ignore the old position VLC still reports until the seek lands.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self.pendingSeek = nil
        }
    }

    /// Jumps straight to a position, for a touch scrubber.
    func seek(toMilliseconds milliseconds: Int) {
        guard canSeek else { return }
        scrubTarget = nil
        seek(to: clampedPosition(milliseconds), after: .zero)
    }

    // MARK: - Scrubbing

    /// Moves the target without seeking; the picture waits until the user confirms.
    func scrub(by milliseconds: Int) {
        guard canSeek else { return }
        if scrubTarget == nil {
            resumeAfterScrub = phase == .playing
            if resumeAfterScrub { togglePause() }
        }
        scrubTarget = clampedPosition((scrubTarget ?? pendingSeek ?? position) + milliseconds)
    }

    /// Plays from the chosen position.
    func commitScrub() {
        guard let target = scrubTarget else { return }
        scrubTarget = nil
        seek(to: target, after: .zero)
        if phase == .paused { togglePause() }
    }

    /// Goes back to where the video was.
    func cancelScrub() {
        guard scrubTarget != nil else { return }
        scrubTarget = nil
        if resumeAfterScrub, phase == .paused { togglePause() }
    }

    // MARK: - Speed

    static func clamp(_ rate: Float) -> Float {
        speeds.min { abs($0 - rate) < abs($1 - rate) } ?? 1.0
    }

    static func label(for rate: Float) -> String {
        "\(String(format: "%g", rate))×"
    }

    var effectiveRate: Float { isVideo ? selectedRate : 1.0 }

    func apply(rate: Float) {
        selectedRate = Self.clamp(rate)
        UserDefaults.standard.set(selectedRate, forKey: Self.preferredRateKey)
        syncRate()
    }

    private func syncRate() {
        // VLC forgets the rate whenever it opens a new input.
        guard hasStarted, abs(player.rate - effectiveRate) > 0.01 else { return }
        player.rate = effectiveRate
    }

    // MARK: - Picture shape

    func apply(aspect: AppSettings.AspectMode) {
        self.aspect = aspect
        syncAspect()
    }

    /// Call when the video view changes size, e.g. after the phone is turned.
    func viewSizeChanged() {
        syncAspect()
    }

    private func syncAspect() {
        // VLC forgets the shape whenever it opens a new input.
        guard hasStarted else { return }
        let size = drawableView?.bounds.size ?? .zero
        let width = Int(size.width.rounded())
        let height = Int(size.height.rounded())
        let ratio = "\(width):\(height)"
        let wanted: String
        switch aspect {
        case .fit: wanted = "fit"
        case .fill: wanted = "fill " + ratio
        case .stretch: wanted = "stretch " + ratio
        }
        guard wanted != appliedAspect else { return }

        switch aspect {
        case .fit:
            player.videoAspectRatio = nil
            player.videoCropGeometry = nil
        case .fill:
            guard width > 0, height > 0 else { return }
            player.videoAspectRatio = nil
            ratio.withCString { player.videoCropGeometry = UnsafeMutablePointer(mutating: $0) }
        case .stretch:
            guard width > 0, height > 0 else { return }
            player.videoCropGeometry = nil
            ratio.withCString { player.videoAspectRatio = UnsafeMutablePointer(mutating: $0) }
        }
        appliedAspect = wanted
    }

    // MARK: - Sleep timer

    /// Pauses playback after the given time. nil or 0 turns the timer off.
    func setSleepTimer(minutes: Int?) {
        sleepTask?.cancel()
        sleepTask = nil
        guard let minutes, minutes > 0 else {
            sleepRemaining = nil
            return
        }
        sleepRemaining = minutes * 60
        sleepTask = Task { [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                let left = (self.sleepRemaining ?? 0) - 1
                if left <= 0 {
                    self.sleepRemaining = nil
                    self.sleepTask = nil
                    self.pause()
                    return
                }
                self.sleepRemaining = left
            }
        }
    }

    // MARK: - Tracks

    func selectAudio(_ track: MediaTrack) {
        player.currentAudioTrackIndex = track.id
        selectedAudioID = track.id
        audioPreferenceApplied = true
        if let language = track.languageCode {
            UserDefaults.standard.set(language, forKey: Self.preferredAudioKey)
        }
    }

    func selectSubtitle(_ track: MediaTrack?) {
        player.currentVideoSubTitleIndex = track?.id ?? -1
        selectedSubtitleID = track?.id ?? -1
        subtitlePreferenceApplied = true
        if track == nil {
            UserDefaults.standard.set(Self.subtitlesOff, forKey: Self.preferredSubtitleKey)
        } else if let language = track?.languageCode {
            UserDefaults.standard.set(language, forKey: Self.preferredSubtitleKey)
        }
    }

    private static func tracks(names: [Any]?, indexes: [Any]?) -> [MediaTrack] {
        let names = names as? [String] ?? []
        let indexes = indexes as? [NSNumber] ?? []
        // VLC lists its own "Disable" entry as index -1.
        return zip(names, indexes)
            .filter { $1.int32Value >= 0 }
            .map { MediaTrack(id: $1.int32Value, name: $0) }
    }

    func refreshTracks() {
        audioTracks = Self.tracks(names: player.audioTrackNames, indexes: player.audioTrackIndexes)
        subtitleTracks = Self.tracks(names: player.videoSubTitlesNames, indexes: player.videoSubTitlesIndexes)

        let defaults = UserDefaults.standard
        if !audioTracks.isEmpty, !audioPreferenceApplied {
            audioPreferenceApplied = true
            let preferred = defaults.string(forKey: Self.preferredAudioKey)
            if let match = LanguageMatcher.bestMatch(in: audioTracks, preferred: preferred) {
                player.currentAudioTrackIndex = match.id
            }
        }
        if !subtitleTracks.isEmpty, !subtitlePreferenceApplied {
            subtitlePreferenceApplied = true
            let preferred = defaults.string(forKey: Self.preferredSubtitleKey)
            if preferred == Self.subtitlesOff {
                player.currentVideoSubTitleIndex = -1
            } else if let match = LanguageMatcher.bestMatch(in: subtitleTracks, preferred: preferred) {
                player.currentVideoSubTitleIndex = match.id
            }
        }
        selectedAudioID = player.currentAudioTrackIndex
        selectedSubtitleID = player.currentVideoSubTitleIndex
    }

    // MARK: - VLC events

    private var hasFailed: Bool {
        if case .failed = phase { return true }
        return false
    }

    private func handle(state: VLCMediaPlayerState) {
        guard !hasFailed else { return }
        PlaybackLog.shared.add("Player: " + Self.name(of: state))
        switch state {
        case .error:
            streamDropped(String(localized: "This stream can't be played."))
        case .ended:
            if hasStarted, isVideo {
                phase = .ended
                isBuffering = false
                UIApplication.shared.isIdleTimerDisabled = false
            } else {
                streamDropped(String(localized: "The stream ended or isn't available."))
            }
        case .opening, .buffering:
            if phase == .playing { isBuffering = true }
        case .playing:
            syncRate()
            refreshTracks()
        case .esAdded:
            refreshTracks()
        default:
            break
        }
    }

    /// For the details page, which stays in English like VLC's own messages.
    private static func name(of state: VLCMediaPlayerState) -> String {
        switch state {
        case .opening: return "opening"
        case .buffering: return "buffering"
        case .playing: return "playing"
        case .paused: return "paused"
        case .stopped: return "stopped"
        case .ended: return "ended"
        case .error: return "error"
        case .esAdded: return "track found"
        default: return "state \(state.rawValue)"
        }
    }

    /// Live streams drop often, so try again before showing an error.
    private func streamDropped(_ message: String) {
        guard hasStarted || reconnects > 0, !isVideo, reconnects < Self.maxReconnects else {
            fail(message)
            return
        }
        reconnects += 1
        phase = .loading
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.open()
        }
    }

    private func handleTimeChange() {
        guard !hasFailed, phase != .ended else { return }
        let time = Int(player.time.intValue)

        // A time event means frames are really being shown.
        if !hasStarted, time > 0 {
            hasStarted = true
            watchdog?.cancel()
            phase = .playing
            refreshTracks()
            syncAspect()
        }
        guard hasStarted else { return }

        isBuffering = false
        if time > 60_000 { reconnects = 0 }
        let length = Int(player.media?.length.intValue ?? 0)
        if length != duration { duration = max(length, 0) }
        if pendingSeek == nil { position = max(time, 0) }
        syncRate()
    }
}

extension PlaybackModel: VLCMediaPlayerDelegate {
    nonisolated func mediaPlayerStateChanged(_ aNotification: Notification) {
        guard let state = (aNotification.object as? VLCMediaPlayer)?.state else { return }
        Task { @MainActor in self.handle(state: state) }
    }

    nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification) {
        Task { @MainActor in self.handleTimeChange() }
    }
}
