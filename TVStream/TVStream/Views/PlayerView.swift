import AVKit
import SwiftUI

struct PlayerView: View {
    let channel: Channel
    @StateObject private var model = PlaybackModel()
    @State private var showTracks = false

    var body: some View {
        PlayerRepresentable(url: channel.url, model: model)
            .ignoresSafeArea()
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 20) {
                    if model.selectedSubtitleID != nil {
                        Badge(text: "CC")
                    }
                    Badge(text: PlaybackModel.label(for: model.selectedRate))
                    Button {
                        showTracks = true
                    } label: {
                        Label("Tracks", systemImage: "captions.bubble")
                            .labelStyle(.iconOnly)
                            .font(.callout)
                            .padding(14)
                    }
                    .buttonStyle(.bordered)
                }
                .padding(60)
            }
            .navigationTitle(channel.name)
            .sheet(isPresented: $showTracks) {
                TrackPickerView(model: model)
            }
            .onDisappear { model.stop() }
    }
}

private struct Badge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.callout.weight(.semibold))
            .monospacedDigit()
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(.black.opacity(0.55), in: Capsule())
            .foregroundStyle(.white)
            .allowsHitTesting(false)
    }
}

private struct PlayerRepresentable: UIViewControllerRepresentable {
    let url: URL
    @ObservedObject var model: PlaybackModel

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = model.player
        controller.allowsPictureInPicturePlayback = false
        controller.speeds = model.availableSpeeds.map {
            AVPlaybackSpeed(rate: $0, localizedName: PlaybackModel.label(for: $0))
        }
        model.load(url: url)
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        let speeds = model.availableSpeeds.map {
            AVPlaybackSpeed(rate: $0, localizedName: PlaybackModel.label(for: $0))
        }
        if controller.speeds.map(\.rate) != speeds.map(\.rate) {
            controller.speeds = speeds
        }
    }
}
