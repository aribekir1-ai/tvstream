import SwiftUI
import UIKit

struct PlayerView: View {
    let channel: Channel
    @StateObject private var model = PlaybackModel()
    @State private var showOptions = false
    @State private var showControls = true
    @State private var hideTask: Task<Void, Never>?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    private var failure: String? {
        if case .failed(let message) = model.phase { return message }
        return nil
    }

    var body: some View {
        ZStack {
            Color.black
            VideoSurface(url: channel.url, model: model)

            RemoteInputView(
                isActive: !showOptions && failure == nil,
                status: status,
                onCommand: handle
            )

            if let failure {
                failureView(failure)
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
        .onDisappear {
            hideTask?.cancel()
            model.stop()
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
        case .loading: state = "Loading"
        case .playing: state = "Playing"
        case .paused: state = "Paused"
        case .ended: state = "Ended"
        case .failed: state = "Failed"
        }
        let kind = model.isVideo ? "Video" : "Live"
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
                 : "▼ audio and subtitles")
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

private struct VideoSurface: UIViewRepresentable {
    let url: URL
    let model: PlaybackModel

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        view.isUserInteractionEnabled = false
        // Start after this view update; publishing changes during it isn't allowed.
        DispatchQueue.main.async { model.start(url: url, in: view) }
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
}
