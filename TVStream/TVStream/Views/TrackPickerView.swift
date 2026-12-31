import SwiftUI

/// Next video, speed, audio and subtitle options shown over the video.
struct TrackPickerView: View {
    @ObservedObject var model: PlaybackModel
    /// The videos the Previous and Next buttons open, if there are any.
    let previousTitle: String?
    let nextTitle: String?
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onClose: () -> Void
    @FocusState private var focused: String?

    private var initialFocus: String {
        if nextTitle != nil { return "next-video" }
        if previousTitle != nil { return "previous-video" }
        return model.isVideo ? speedID(model.selectedRate) : (model.audioTracks.first.map(audioID) ?? "sub--1")
    }

    var body: some View {
        VStack {
            Spacer()
            VStack(alignment: .leading, spacing: 30) {
                // Moving up from the top row puts focus here, which closes the panel.
                Image(systemName: "chevron.compact.up")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .focusable()
                    .focused($focused, equals: Self.closeID)
                    .focusSection()
                    .accessibilityHidden(true)

                if previousTitle != nil || nextTitle != nil {
                    HStack(spacing: 24) {
                        if let previousTitle {
                            Button(action: onPrevious) {
                                Label("Previous: \(previousTitle)", systemImage: "backward.end.fill")
                                    .font(.callout)
                                    .lineLimit(1)
                            }
                            .focused($focused, equals: "previous-video")
                            .accessibilityIdentifier("previous-video")
                        }
                        if let nextTitle {
                            Button(action: onNext) {
                                Label("Next: \(nextTitle)", systemImage: "forward.end.fill")
                                    .font(.callout)
                                    .lineLimit(1)
                            }
                            .focused($focused, equals: "next-video")
                            .accessibilityIdentifier("next-video")
                        }
                    }
                    .padding(.horizontal, 90)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .focusSection()
                }

                if model.isVideo {
                    section("Speed") {
                        ForEach(PlaybackModel.speeds, id: \.self) { rate in
                            option(
                                PlaybackModel.label(for: rate),
                                id: speedID(rate),
                                isSelected: model.selectedRate == rate
                            ) { model.apply(rate: rate) }
                        }
                    }
                }

                if !model.audioTracks.isEmpty {
                    section("Audio") {
                        ForEach(model.audioTracks) { track in
                            option(
                                track.displayName,
                                id: audioID(track),
                                isSelected: model.selectedAudioID == track.id
                            ) { model.selectAudio(track) }
                        }
                    }
                }

                section("Subtitles") {
                    option(String(localized: "Off"), id: "sub--1", isSelected: model.selectedSubtitleID < 0) {
                        model.selectSubtitle(nil)
                    }
                    ForEach(model.subtitleTracks) { track in
                        option(
                            track.displayName,
                            id: "sub-\(track.id)",
                            isSelected: model.selectedSubtitleID == track.id
                        ) { model.selectSubtitle(track) }
                    }
                }
            }
            .padding(.top, 20)
            .padding(.bottom, 50)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.black.opacity(0.85))
        }
        .defaultFocus($focused, initialFocus)
        .onAppear { focused = initialFocus }
        .onChange(of: focused) { previous, current in
            // Ignore focus landing here while the panel is still opening.
            if previous != nil, current == Self.closeID { onClose() }
        }
    }

    private static let closeID = "close"

    private func speedID(_ rate: Float) -> String { "speed-\(PlaybackModel.label(for: rate))" }
    private func audioID(_ track: MediaTrack) -> String { "audio-\(track.id)" }

    private func section<Content: View>(
        _ title: LocalizedStringKey,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 90)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 24) { content() }
                    .padding(.horizontal, 90)
                    .padding(.vertical, 16)
            }
            .focusSection()
        }
    }

    private func option(
        _ title: String,
        id: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if isSelected { Image(systemName: "checkmark") }
                Text(title)
            }
            .font(.callout)
        }
        .focused($focused, equals: id)
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
