import SwiftUI
import UIKit

#if os(iOS)
/// Touch controls drawn over the video on iPhone and iPad.
struct TouchControlsView: View {
    @ObservedObject var model: PlaybackModel
    let channel: Channel
    let isVisible: Bool
    /// Seconds one skip button press moves.
    let skipInterval: Int
    let canSwitchChannel: Bool
    /// A tap on the picture: shows or hides the controls.
    let onTap: () -> Void
    /// Any use of a control: keeps the controls on screen a little longer.
    let onInteract: () -> Void
    let onClose: () -> Void
    let onOptions: () -> Void
    let onPrevious: () -> Void
    let onNext: () -> Void

    @EnvironmentObject private var guide: GuideStore
    /// Where the thumb is while the user drags it, in milliseconds.
    @State private var dragValue: Double = 0
    @State private var isDragging = false

    private var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    private var sideInset: CGFloat { isPhone ? 56 : 40 }

    var body: some View {
        ZStack {
            // The whole picture takes taps, also while the controls are hidden.
            Color.black.opacity(isVisible ? 0.45 : 0.001)
                .contentShape(Rectangle())
                .onTapGesture { onTap() }
                .accessibilityIdentifier("player")

            if isVisible {
                VStack(spacing: 0) {
                    topBar
                    Spacer(minLength: 0)
                    centerButtons
                    Spacer(minLength: 0)
                    bottomBar
                }
                .foregroundStyle(.white)
                .padding(.horizontal, sideInset)
                .padding(.top, 28)
                .padding(.bottom, 32)
                .transition(.opacity)
            }
        }
    }

    // MARK: - Top

    private var topBar: some View {
        HStack(spacing: 16) {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.title3.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel(Text("Close"))
            .accessibilityIdentifier("player-close")

            Text(channel.name)
                .font(.headline)
                .lineLimit(1)

            if !model.isVideo, model.phase != .loading {
                Text("LIVE")
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.red, in: Capsule())
            }

            Spacer(minLength: 8)

            if let remaining = model.sleepRemaining {
                Label(TrackPickerView.clock(remaining), systemImage: "moon.fill")
                    .font(.caption)
                    .monospacedDigit()
            }

            if model.isVideo {
                Text(PlaybackModel.label(for: model.selectedRate))
                    .font(.subheadline)
                    .monospacedDigit()
            }

            Button {
                onInteract()
                onOptions()
            } label: {
                Image(systemName: "ellipsis")
                    .font(.title3.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel(Text("Options"))
            .accessibilityIdentifier("player-options")
        }
    }

    // MARK: - Middle

    private var centerButtons: some View {
        HStack(spacing: isPhone ? 44 : 70) {
            if model.isVideo {
                roundButton("gobackward", label: Text("Back \(skipInterval) seconds")) {
                    model.skip(seconds: -skipInterval)
                }
            } else if canSwitchChannel {
                roundButton("backward.end.fill", label: Text("Previous channel"), action: onPrevious)
            }

            Button {
                onInteract()
                model.togglePause()
            } label: {
                Image(systemName: playIcon)
                    .font(.system(size: 44, weight: .semibold))
                    .frame(width: 88, height: 88)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel(model.phase == .playing ? Text("Pause") : Text("Play"))
            .accessibilityIdentifier("player-play-pause")
            .opacity(model.phase == .loading ? 0.4 : 1)

            if model.isVideo {
                roundButton("goforward", label: Text("Forward \(skipInterval) seconds")) {
                    model.skip(seconds: skipInterval)
                }
            } else if canSwitchChannel {
                roundButton("forward.end.fill", label: Text("Next channel"), action: onNext)
            }
        }
    }

    private var playIcon: String {
        switch model.phase {
        case .playing: return "pause.fill"
        case .ended: return "arrow.counterclockwise"
        default: return "play.fill"
        }
    }

    private func roundButton(_ icon: String, label: Text, action: @escaping () -> Void) -> some View {
        Button {
            onInteract()
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 26, weight: .semibold))
                .frame(width: 64, height: 64)
                .background(.ultraThinMaterial, in: Circle())
        }
        .accessibilityLabel(label)
    }

    // MARK: - Bottom

    @ViewBuilder
    private var bottomBar: some View {
        if model.isVideo {
            if model.duration > 0 {
                scrubber
            }
        } else {
            liveInfo
        }
    }

    private var scrubber: some View {
        let length = max(Double(model.duration), 1)
        let value = Binding<Double>(
            get: { isDragging ? dragValue : min(Double(model.position), length) },
            set: { newValue in
                dragValue = newValue
                onInteract()
            }
        )
        return VStack(spacing: 4) {
            Slider(value: value, in: 0...length, onEditingChanged: { editing in
                if editing {
                    dragValue = min(Double(model.position), length)
                    isDragging = true
                } else {
                    model.seek(toMilliseconds: Int(dragValue))
                    isDragging = false
                }
                onInteract()
            })
            .tint(.white)
            .accessibilityLabel(Text("Position"))

            HStack {
                Text(PlayerView.time(isDragging ? Int(dragValue) : model.position))
                Spacer()
                Text(PlayerView.time(model.duration))
            }
            .font(.caption)
            .monospacedDigit()
        }
    }

    private var liveInfo: some View {
        let programmes = guide.nowAndNext(for: channel)
        return VStack(alignment: .leading, spacing: 8) {
            if let now = programmes.now {
                Text("Now: \(now.title)")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                ProgressView(
                    value: min(max(Date().timeIntervalSince(now.start), 0), now.end.timeIntervalSince(now.start)),
                    total: max(now.end.timeIntervalSince(now.start), 1)
                )
                .tint(.white)
            }
            if let next = programmes.next {
                Text("\(next.start.formatted(date: .omitted, time: .shortened))  \(next.title)")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
