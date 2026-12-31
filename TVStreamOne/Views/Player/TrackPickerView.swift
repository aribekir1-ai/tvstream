import SwiftUI

/// Next video, speed, audio, subtitle, picture and sleep timer options.
/// Shown over the video on Apple TV and as a sheet on iPhone and iPad.
struct TrackPickerView: View {
    @ObservedObject var model: PlaybackModel
    /// The videos the Previous and Next buttons open, if there are any.
    let previousTitle: String?
    let nextTitle: String?
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onClose: () -> Void
    @EnvironmentObject private var settings: AppSettings
    @FocusState private var focused: String?

    private static let sleepChoices = [15, 30, 60, 90]

    #if os(tvOS)
    private let inset: CGFloat = 90
    private let rowSpacing: CGFloat = 30
    #else
    private let inset: CGFloat = 20
    private let rowSpacing: CGFloat = 18
    #endif

    /// Side by side, or stacked where an iPhone is too narrow for two titles.
    private var neighbourLayout: AnyLayout {
        Platform.isPhone
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(spacing: 24))
    }

    private var initialFocus: String {
        if nextTitle != nil { return "next-video" }
        if previousTitle != nil { return "previous-video" }
        return model.isVideo ? speedID(model.selectedRate) : (model.audioTracks.first.map(audioID) ?? "sub--1")
    }

    /// The sleep choice that is running now, if any.
    private var activeSleepChoice: Int? {
        guard let remaining = model.sleepRemaining else { return nil }
        return Self.sleepChoices.first { $0 * 60 >= remaining } ?? Self.sleepChoices.last
    }

    var body: some View {
        #if os(tvOS)
        VStack {
            Spacer()
            panel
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
        #else
        VStack(spacing: 0) {
            HStack {
                Text("Options").font(.headline)
                Spacer()
                Button("Done", action: onClose)
                    .accessibilityIdentifier("options-done")
            }
            .padding(.horizontal, inset)
            .padding(.vertical, 14)
            ScrollView {
                panel
                    .padding(.bottom, 30)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(.white)
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        #endif
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            #if os(tvOS)
            // Moving up from the top row puts focus here, which closes the panel.
            Image(systemName: "chevron.compact.up")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .focusable()
                .focused($focused, equals: Self.closeID)
                .tvFocusSection()
                .accessibilityHidden(true)
            #endif

            if previousTitle != nil || nextTitle != nil {
                neighbourLayout {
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
                .padding(.horizontal, inset)
                .frame(maxWidth: .infinity, alignment: .leading)
                .tvFocusSection()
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

            section("Picture") {
                ForEach(AppSettings.AspectMode.allCases) { mode in
                    option(
                        mode.title,
                        id: "aspect-\(mode.rawValue)",
                        isSelected: settings.aspectMode == mode
                    ) {
                        settings.aspectMode = mode
                        model.apply(aspect: mode)
                    }
                }
            }

            section(sleepTitle) {
                option(String(localized: "Off"), id: "sleep-0", isSelected: model.sleepRemaining == nil) {
                    model.setSleepTimer(minutes: nil)
                }
                ForEach(Self.sleepChoices, id: \.self) { minutes in
                    option(
                        String(localized: "\(minutes) min"),
                        id: "sleep-\(minutes)",
                        isSelected: activeSleepChoice == minutes
                    ) { model.setSleepTimer(minutes: minutes) }
                }
            }
        }
    }

    private var sleepTitle: LocalizedStringKey {
        if let remaining = model.sleepRemaining {
            return "Sleep timer  ·  \(Self.clock(remaining)) left"
        }
        return "Sleep timer"
    }

    /// Seconds as 1:05 or 1:02:03.
    static func clock(_ seconds: Int) -> String {
        let total = max(seconds, 0)
        let (hours, minutes, rest) = (total / 3600, total / 60 % 60, total % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, rest)
            : String(format: "%d:%02d", minutes, rest)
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
                .padding(.horizontal, inset)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 24) { content() }
                    .padding(.horizontal, inset)
                    .padding(.vertical, 16)
            }
            .tvFocusSection()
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
