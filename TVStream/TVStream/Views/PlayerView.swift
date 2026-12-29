import SwiftUI
import UIKit

struct PlayerView: View {
    /// Channels to switch between with left and right during live TV.
    private let siblings: [Channel]
    @State private var channel: Channel
    @State private var nextEpisode: Channel?
    @State private var switchTask: Task<Void, Never>?
    @EnvironmentObject private var store: PlaylistStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var guide: GuideStore
    @StateObject private var model = PlaybackModel()
    @State private var showOptions = false
    @State private var showControls = true
    @State private var hideTask: Task<Void, Never>?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    init(channel: Channel, siblings: [Channel]) {
        _channel = State(initialValue: channel)
        self.siblings = siblings
    }

    private var failure: String? {
        if case .failed(let message) = model.phase { return message }
        return nil
    }

    var body: some View {
        ZStack {
            Color.black
            VideoSurface(model: model) { play(channel) }

            RemoteInputView(
                isActive: !showOptions && failure == nil && nextEpisode == nil,
                status: status,
                onCommand: handle
            )

            if let failure {
                failureView(failure)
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
                if showOptions {
                    TrackPickerView(model: model)
                        .onExitCommand { closeOptions() }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else if showControls || model.phase != .playing {
                    controls.allowsHitTesting(false).transition(.opacity)
                }
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.2), value: showControls)
        .animation(.easeInOut(duration: 0.2), value: showOptions)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { revealControls() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { model.pause() }
        }
        .onChange(of: model.position / 10_000) { saveProgress() }
        .onChange(of: model.phase) { _, phase in
            if phase == .playing { library.markWatched(channel) }
            if phase == .ended {
                library.clearProgress(channel)
                nextEpisode = Episode.next(after: channel, in: store.channels)
            }
        }
        .onDisappear {
            hideTask?.cancel()
            switchTask?.cancel()
            saveProgress()
            model.stop()
        }
    }

    // MARK: - Channels

    private func play(_ target: Channel) {
        nextEpisode = nil
        channel = target
        // Step back a little so the scene makes sense when it resumes.
        let resume = max((library.progress(for: target)?.position ?? 0) - 3000, 0)
        model.load(url: target.url, resumeAt: resume)
        revealControls()
    }

    private func saveProgress() {
        guard model.isVideo, model.phase == .playing || model.phase == .paused else { return }
        library.saveProgress(channel, position: model.position, duration: model.duration)
    }

    /// Shows the new name at once but waits for the presses to stop before loading.
    private func switchChannel(by offset: Int) {
        let live = siblings.filter { StreamHint(url: $0.url) != .video }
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

    private func handle(_ command: RemoteCommand) {
        switch command {
        case .playPause:
            model.togglePause()
        case .openOptions:
            guard model.phase != .loading else { break }
            model.refreshTracks()
            showOptions = true
        case .skip(let direction, _) where !model.isVideo:
            switchChannel(by: direction)
        case .skip(let direction, let repeats):
            // 10 s per press, growing while the button is held.
            let step = repeats < 5 ? 10 : (repeats < 15 ? 30 : 60)
            model.skip(seconds: direction * step)
        }
        revealControls()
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
        return [state, kind, Self.time(model.position), PlaybackModel.label(for: model.effectiveRate)]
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
                ProgressView(value: Double(min(model.position, model.duration)), total: Double(model.duration))
                    .tint(.white)
                HStack {
                    Text(Self.time(model.position))
                    Spacer()
                    Text(Self.time(model.duration))
                }
                .font(.callout)
                .monospacedDigit()
            }

            Text(model.isVideo
                 ? "◀ ▶ skip 10 seconds   ·   ▼ speed, audio and subtitles"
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

    private func failureView(_ message: String) -> some View {
        VStack(spacing: 30) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 80))
            Text(channel.name).font(.title3)
            Text(message).foregroundStyle(.secondary)
            HStack(spacing: 30) {
                Button("Try again") { model.retry() }
                Button("Back") { dismiss() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
    }

    static func time(_ milliseconds: Int) -> String {
        let total = max(milliseconds, 0) / 1000
        let (hours, minutes, seconds) = (total / 3600, total / 60 % 60, total % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%d:%02d", minutes, seconds)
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
        .onExitCommand(perform: onCancel)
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

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        view.isUserInteractionEnabled = false
        // Start after this view update; publishing changes during it isn't allowed.
        DispatchQueue.main.async {
            model.attach(to: view)
            onReady()
        }
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
}
