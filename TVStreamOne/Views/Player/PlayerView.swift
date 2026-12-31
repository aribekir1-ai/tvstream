import SwiftUI
import UIKit

struct PlayerView: View {
    /// Channels to switch between with left and right during live TV.
    @State private var siblings: [Channel]
    /// The channels left and right switch between. Worked out once: the list can be long.
    @State private var liveSiblings: [Channel]
    @State private var channel: Channel
    /// Shown with a countdown when a video ends.
    @State private var nextEpisode: Channel?
    /// The next episode of the same show, found when a video starts.
    @State private var episodeAfter: Channel?
    /// What the Next button opens: the next episode, or else the next video in the list.
    @State private var following: Channel?
    /// What the Previous button opens, by the same rules.
    @State private var preceding: Channel?
    @State private var lookupTask: Task<Void, Never>?
    @State private var switchTask: Task<Void, Never>?
    @EnvironmentObject private var catalog: Catalog
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var guide: GuideStore
    @EnvironmentObject private var durations: DurationStore
    @EnvironmentObject private var settings: AppSettings
    @StateObject private var model = PlaybackModel()
    @State private var showOptions = false
    @State private var showControls = true
    @State private var hideTask: Task<Void, Never>?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    init(channel: Channel, siblings: [Channel]) {
        _channel = State(initialValue: channel)
        _siblings = State(initialValue: siblings)
        _liveSiblings = State(initialValue: siblings.filter { StreamHint(url: $0.url) != .video })
    }

    private var failure: String? {
        if case .failed(let message) = model.phase { return message }
        return nil
    }

    var body: some View {
        ZStack {
            Color.black
            VideoSurface(model: model) { play(channel) }

            #if os(tvOS)
            RemoteInputView(
                isActive: !showOptions && failure == nil && nextEpisode == nil,
                isScrubbing: model.scrubTarget != nil,
                isPaused: model.phase == .paused,
                status: status,
                onCommand: handle
            )
            #endif

            if let failure {
                FailureView(
                    name: channel.name,
                    message: failure,
                    report: model.report,
                    onRetry: { model.retry() },
                    onBack: { dismiss() }
                )
            } else if let nextEpisode {
                NextEpisodeView(
                    title: nextEpisode.name,
                    onPlay: { play(nextEpisode) },
                    onCancel: { self.nextEpisode = nil }
                )
            } else {
                if model.phase == .loading || model.isBuffering {
                    ProgressView().scaleEffect(1.5).allowsHitTesting(false)
                }
                #if os(tvOS)
                if showOptions {
                    TrackPickerView(
                        model: model,
                        previousTitle: model.isVideo ? preceding?.name : nil,
                        nextTitle: model.isVideo ? following?.name : nil,
                        onPrevious: { playNeighbour(preceding) },
                        onNext: { playNeighbour(following) },
                        onClose: closeOptions
                    )
                        .onExit { closeOptions() }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else if showControls || model.phase != .playing {
                    controls.allowsHitTesting(false).transition(.opacity)
                }
                #else
                TouchControlsView(
                    model: model,
                    channel: channel,
                    isVisible: showControls || model.phase != .playing,
                    skipInterval: skipStep,
                    canSwitchChannel: liveSiblings.count > 1,
                    onTap: toggleControls,
                    onInteract: revealControls,
                    onClose: { dismiss() },
                    onOptions: openOptions,
                    onPrevious: { switchChannel(by: -1); revealControls() },
                    onNext: { switchChannel(by: 1); revealControls() }
                )
                #endif
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.2), value: showControls)
        .animation(.easeInOut(duration: 0.2), value: showOptions)
        .toolbar(.hidden, for: .navigationBar)
        #if os(iOS)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .sheet(isPresented: $showOptions, onDismiss: revealControls) {
            TrackPickerView(
                model: model,
                previousTitle: model.isVideo ? preceding?.name : nil,
                nextTitle: model.isVideo ? following?.name : nil,
                onPrevious: { playNeighbour(preceding) },
                onNext: { playNeighbour(following) },
                onClose: closeOptions
            )
            .environmentObject(settings)
            .presentationDetents([.medium, .large])
        }
        #endif
        .onAppear {
            model.apply(aspect: settings.aspectMode)
            revealControls()
        }
        .onChange(of: settings.aspectMode) { _, mode in model.apply(aspect: mode) }
        .onChange(of: scenePhase) { _, phase in
            // iPhone and iPad keep playing the sound in the background.
            #if os(tvOS)
            if phase == .background { model.pause() }
            #endif
        }
        .onChange(of: model.position / 10_000) { saveProgress() }
        .onChange(of: model.duration) { _, length in
            if model.phase == .playing { durations.remember(channel, seconds: length / 1000) }
        }
        .onChange(of: model.phase) { _, phase in
            if phase == .playing { library.addRecent(channel) }
            if phase == .ended {
                library.finish(channel)
                nextEpisode = settings.autoplayNextEpisode ? episodeAfter : nil
            }
        }
        // A video can be started before the whole playlist has been read.
        .onChange(of: catalog.revision) { findFollowing(channel) }
        .onDisappear {
            hideTask?.cancel()
            switchTask?.cancel()
            lookupTask?.cancel()
            saveProgress()
            model.stop()
        }
    }

    // MARK: - Channels

    private func play(_ target: Channel) {
        nextEpisode = nil
        channel = target
        episodeAfter = nil
        following = nil
        preceding = nil
        // Step back a little so the scene makes sense when it resumes.
        let resume = max((library.progress(for: target)?.position ?? 0) - 3000, 0)
        model.load(url: target.url, resumeAt: resume)
        revealControls()
        findFollowing(target)
    }

    private func findFollowing(_ current: Channel) {
        // Only what the catalog shows, so hidden and locked groups are left out.
        let all = catalog.snapshot.all
        let siblings = siblings
        lookupTask?.cancel()
        lookupTask = Task {
            // Off the main thread: this reads every title in the playlist.
            let (episode, earlier) = await Task.detached {
                (Episode.next(after: current, in: all), Episode.previous(before: current, in: all))
            }.value
            guard !Task.isCancelled else { return }
            episodeAfter = episode
            following = episode ?? Self.video(after: current, in: siblings)
            preceding = earlier ?? Self.video(after: current, in: siblings.reversed())
        }
    }

    private static func video(after current: Channel, in list: [Channel]) -> Channel? {
        guard let index = list.firstIndex(where: { $0.id == current.id }) else { return nil }
        // Some links don't say what they are; only follow those from another one like it.
        let hint = StreamHint(url: current.url)
        return list[(index + 1)...].first {
            let candidate = StreamHint(url: $0.url)
            return candidate == .video || (candidate == .unknown && hint == .unknown)
        }
    }

    private func playNeighbour(_ target: Channel?) {
        guard let target else { return }
        saveProgress()
        showOptions = false
        play(target)
    }

    private func saveProgress() {
        guard model.isVideo, model.phase == .playing || model.phase == .paused else { return }
        library.saveProgress(channel, position: model.position, duration: model.duration)
    }

    /// Seconds one skip press moves.
    private var skipStep: Int { max(settings.skipInterval, 1) }

    /// Shows the new name at once but waits for the presses to stop before loading.
    private func switchChannel(by offset: Int) {
        let live = liveSiblings
        guard live.count > 1, let index = live.firstIndex(where: { $0.id == channel.id }) else { return }
        let target = live[(index + offset + live.count) % live.count]
        channel = target
        switchTask?.cancel()
        switchTask = Task {
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { play(target) }
        }
    }

    // MARK: - Remote

    #if os(tvOS)
    private func handle(_ command: RemoteCommand) {
        switch command {
        case .playPause:
            if model.scrubTarget != nil { model.commitScrub() } else { model.togglePause() }
        case .wheel(let turns, let speed):
            // Fine control when turning slowly, up to 4x further when spinning fast.
            let perTurn = min(max(Double(model.duration) * 0.04, 60_000), 300_000)
            model.scrub(by: Int(turns * perTurn * min(max(speed, 1), 4)))
        case .slide(let fraction, let speed):
            // Only when paused, so touching the remote during a video does nothing.
            guard model.phase == .paused else { return }
            // Like a mouse: slow slides are precise, quick ones go up to 6x further.
            let width = min(max(Double(model.duration) * 0.01, 30_000), 90_000)
            model.scrub(by: Int(fraction * width * min(max(speed * 2, 1), 6)))
        case .cancelScrub:
            model.cancelScrub()
        case .openOptions:
            guard model.phase != .loading, model.scrubTarget == nil else { break }
            model.refreshTracks()
            showOptions = true
        case .hideControls:
            guard model.scrubTarget == nil else { return }
            hideTask?.cancel()
            showControls = false
            return
        case .skip(let direction, _) where !model.isVideo:
            switchChannel(by: direction)
        case .skip(let direction, let repeats) where model.phase == .paused:
            // Moves the handle about 1% of the bar per press, and glides while held.
            let step = min(max(Double(model.duration) * 0.01, 10_000), 60_000)
            let pace = repeats == 0 ? 1 : (repeats < 10 ? 0.5 : (repeats < 30 ? 1 : 2))
            model.scrub(by: direction * Int(step * pace))
        case .skip(let direction, let repeats):
            // One step per press, growing while the button is held.
            let step = repeats < 5 ? skipStep : (repeats < 15 ? skipStep * 3 : skipStep * 6)
            model.skip(seconds: direction * step)
        }
        revealControls()
    }
    #endif

    private func openOptions() {
        guard model.phase != .loading else { return }
        model.refreshTracks()
        showOptions = true
    }

    private func toggleControls() {
        if showControls {
            hideTask?.cancel()
            showControls = false
        } else {
            revealControls()
        }
    }

    private func closeOptions() {
        showOptions = false
        revealControls()
    }

    private func revealControls() {
        showControls = true
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { showControls = false }
        }
    }

    // MARK: - Overlays

    private var status: String {
        let state: String
        switch model.phase {
        case .loading: state = String(localized: "Loading")
        case .playing: state = String(localized: "Playing")
        case .paused: state = String(localized: "Paused")
        case .ended: state = String(localized: "Ended")
        case .failed: state = String(localized: "Failed")
        }
        let kind = model.isVideo ? String(localized: "Video") : String(localized: "Live")
        return [state, kind, Self.time(model.scrubTarget ?? model.position), PlaybackModel.label(for: model.effectiveRate)]
            .joined(separator: ", ")
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 24) {
            Spacer()
            HStack(spacing: 20) {
                Image(systemName: model.phase == .paused ? "pause.fill" : "play.fill")
                Text(channel.name).font(.title3).lineLimit(1)
                Spacer()
                if model.isVideo {
                    Text(PlaybackModel.label(for: model.selectedRate))
                        .font(.headline)
                        .monospacedDigit()
                } else if model.phase != .loading {
                    Text("LIVE")
                        .font(.caption.bold())
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .background(.red, in: Capsule())
                }
            }

            if !model.isVideo {
                let programmes = guide.nowAndNext(for: channel)
                if let now = programmes.now {
                    Text("Now: \(now.title)").font(.headline).lineLimit(1)
                    ProgressView(
                        value: min(max(Date().timeIntervalSince(now.start), 0), now.end.timeIntervalSince(now.start)),
                        total: now.end.timeIntervalSince(now.start)
                    )
                    .tint(.white)
                }
                if let next = programmes.next {
                    Text("\(next.start.formatted(date: .omitted, time: .shortened))  \(next.title)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            if model.isVideo, model.duration > 0 {
                Timeline(position: model.position, target: model.scrubTarget, duration: model.duration)
                HStack {
                    Text(Self.time(model.position))
                    Spacer()
                    Text(Self.time(model.duration))
                }
                .font(.callout)
                .monospacedDigit()
            }

            Text(model.scrubTarget != nil
                 ? "◀ ▶ move   ·   Slide on the middle to fine-tune   ·   Click to play from here   ·   Back to cancel"
                 : model.isVideo && model.phase == .paused
                 ? "◀ ▶ move along the bar   ·   Slide on the middle to fine-tune   ·   ▼ next video, speed and subtitles"
                 : model.isVideo
                 ? "Circle the wheel to fast-forward   ·   ◀ ▶ skip \(skipStep) seconds   ·   ▼ next video, speed and subtitles"
                 : "◀ ▶ change channel   ·   ▼ audio and subtitles")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 90)
        .padding(.bottom, 60)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
        )
    }

    static func time(_ milliseconds: Int) -> String {
        let total = max(milliseconds, 0) / 1000
        let (hours, minutes, seconds) = (total / 3600, total / 60 % 60, total % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%d:%02d", minutes, seconds)
    }
}

/// Progress bar with a handle and time label while scrubbing.
private struct Timeline: View {
    let position: Int
    let target: Int?
    let duration: Int

    private func fraction(_ value: Int) -> Double {
        duration > 0 ? min(max(Double(value) / Double(duration), 0), 1) : 0
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let current = width * fraction(position)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.3)).frame(height: 10)
                Capsule().fill(.white.opacity(target == nil ? 1 : 0.5)).frame(width: max(current, 10), height: 10)
                if let target {
                    let x = width * fraction(target)
                    Circle().fill(.white).frame(width: 32, height: 32).offset(x: x - 16)
                    Text(PlayerView.time(target))
                        .font(.title3.bold())
                        .monospacedDigit()
                        .fixedSize()
                        .position(x: min(max(x, 80), width - 80), y: -40)
                }
            }
            .frame(height: geometry.size.height)
        }
        .frame(height: 32)
        .padding(.top, target == nil ? 0 : 70)
    }
}

private struct NextEpisodeView: View {
    let title: String
    let onPlay: () -> Void
    let onCancel: () -> Void
    @State private var remaining = 5

    var body: some View {
        VStack(spacing: 30) {
            Text("Next episode in \(remaining) s").font(.headline).foregroundStyle(.secondary)
            Text(title).font(.title3)
            HStack(spacing: 30) {
                Button("Play now", action: onPlay)
                Button("Cancel", action: onCancel)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.8))
        .onExit(perform: onCancel)
        .task {
            while remaining > 0 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                remaining -= 1
            }
            onPlay()
        }
    }
}

private struct VideoSurface: UIViewRepresentable {
    let model: PlaybackModel
    let onReady: () -> Void

    func makeUIView(context: Context) -> SurfaceView {
        let view = SurfaceView()
        view.onLayout = { [weak model = self.model] in model?.viewSizeChanged() }
        view.backgroundColor = .black
        view.isUserInteractionEnabled = false
        // Start after this view update; publishing changes during it isn't allowed.
        DispatchQueue.main.async {
            model.attach(to: view)
            onReady()
        }
        return view
    }

    func updateUIView(_ view: SurfaceView, context: Context) {}
}

/// Tells the player when its size changes, so the picture shape can follow.
private final class SurfaceView: UIView {
    var onLayout: (@MainActor () -> Void)?
    private var lastSize = CGSize.zero

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != lastSize else { return }
        lastSize = bounds.size
        onLayout?()
    }
}
