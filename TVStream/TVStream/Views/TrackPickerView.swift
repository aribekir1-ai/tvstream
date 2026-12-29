import SwiftUI

struct TrackPickerView: View {
    @ObservedObject var model: PlaybackModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 50) {
                header

                if model.isLoadingTracks {
                    ProgressView("Reading tracks…")
                } else {
                    audioSection
                    subtitleSection
                }
            }
            .padding(80)
            .frame(maxWidth: 1100, alignment: .leading)
        }
    }

    private var header: some View {
        HStack {
            Text("Audio & Subtitles")
                .font(.title2)
            Spacer()
            Button("Done") { dismiss() }
        }
    }

    private var audioSection: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Audio")
                .font(.headline)
                .foregroundStyle(.secondary)

            if model.audioTracks.isEmpty {
                Text("This stream has a single audio track.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.audioTracks) { track in
                    row(
                        title: track.displayName,
                        detail: detail(for: track),
                        isSelected: model.selectedAudioID == track.id
                    ) {
                        model.selectAudio(track)
                    }
                }
            }
        }
    }

    private var subtitleSection: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Subtitles")
                .font(.headline)
                .foregroundStyle(.secondary)

            if model.subtitleTracks.isEmpty {
                Text("This stream has no subtitle tracks.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                row(
                    title: "Off",
                    detail: nil,
                    isSelected: model.selectedSubtitleID == nil
                ) {
                    model.selectSubtitle(nil)
                }

                ForEach(model.subtitleTracks) { track in
                    row(
                        title: track.displayName,
                        detail: detail(for: track),
                        isSelected: model.selectedSubtitleID == track.id
                    ) {
                        model.selectSubtitle(track)
                    }
                }
            }
        }
    }

    private func detail(for track: MediaTrack) -> String? {
        var parts: [String] = []
        if let language = track.languageCode { parts.append(language) }
        if track.isForced { parts.append("forced") }
        if track.isClosedCaption { parts.append("CC") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func row(
        title: String,
        detail: String?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 20) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                    if let detail {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.card)
    }
}
