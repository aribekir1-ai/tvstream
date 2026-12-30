import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: PlaylistStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var profiles: ProfileStore
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var parental: ParentalControl
    @Environment(\.scenePhase) private var scenePhase

    /// The playlist editor sheet: a new playlist when `profile` is nil.
    private struct EditorTarget: Identifiable {
        let id = UUID()
        let profile: PlaylistProfile?
    }

    private enum PinFlow: Int, Identifiable {
        case authorize, unlock, create
        var id: Int { rawValue }
    }

    private enum DataAction: Int, Identifiable {
        case history, watched, favorites
        var id: Int { rawValue }

        var message: String {
            switch self {
            case .history:
                return String(localized: "This clears recently watched items and all resume positions.")
            case .watched:
                return String(localized: "This removes every watched mark.")
            case .favorites:
                return String(localized: "This removes all favorites.")
            }
        }
    }

    private struct LanguageChoice: Identifiable {
        let value: String
        let title: String
        var id: String { value }
    }

    @State private var editorTarget: EditorTarget?
    @State private var chosenProfile: PlaylistProfile?
    @State private var profileToDelete: PlaylistProfile?
    @State private var dataAction: DataAction?
    @State private var pinFlow: PinFlow?
    @State private var pendingAction: (() -> Void)?
    /// True after the PIN was entered once during this visit.
    @State private var isAuthorized = false
    @State private var showLockedGroups = false
    @State private var showHiddenGroups = false
    @State private var isRefreshing = false

    init() {}

    private static let version =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    private static let build =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"

    // Values are the language names the player reports for tracks.
    private static let languages: [LanguageChoice] = [
        LanguageChoice(value: "English", title: String(localized: "English")),
        LanguageChoice(value: "Turkish", title: String(localized: "Turkish")),
        LanguageChoice(value: "German", title: String(localized: "German")),
        LanguageChoice(value: "French", title: String(localized: "French")),
        LanguageChoice(value: "Spanish", title: String(localized: "Spanish")),
        LanguageChoice(value: "Italian", title: String(localized: "Italian")),
        LanguageChoice(value: "Dutch", title: String(localized: "Dutch")),
        LanguageChoice(value: "Portuguese", title: String(localized: "Portuguese")),
        LanguageChoice(value: "Russian", title: String(localized: "Russian")),
        LanguageChoice(value: "Arabic", title: String(localized: "Arabic"))
    ]

    var body: some View {
        Form {
            playlistSection
            refreshSection
            startSection
            playbackSection
            appearanceSection
            parentalSection
            dataSection
            aboutSection
        }
        .navigationTitle(Text("Settings"))
        .navigationDestination(isPresented: $showLockedGroups) {
            GroupPickerView(mode: .locked)
        }
        .navigationDestination(isPresented: $showHiddenGroups) {
            GroupPickerView(mode: .hidden)
        }
        .sheet(item: $editorTarget) { target in
            editor(for: target)
        }
        .sheet(item: $pinFlow) { flow in
            pinSheet(for: flow)
        }
        .confirmationDialog(
            Text(chosenProfile?.name ?? ""),
            isPresented: presence($chosenProfile),
            titleVisibility: .visible,
            presenting: chosenProfile
        ) { profile in
            if profile.id != profiles.activeID {
                Button("Use this playlist") {
                    Task { await profiles.activate(profile, in: store) }
                }
            }
            Button("Edit") {
                editorTarget = EditorTarget(profile: profile)
            }
            Button("Delete", role: .destructive) {
                profileToDelete = profile
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert(
            "Delete this playlist?",
            isPresented: presence($profileToDelete),
            presenting: profileToDelete
        ) { profile in
            Button("Delete", role: .destructive) {
                Task { await profiles.remove(profile, in: store) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { profile in
            Text("\"\(profile.name)\" will be removed from this device. Favorites and watched marks stay.")
        }
        .alert(
            "Are you sure?",
            isPresented: presence($dataAction),
            presenting: dataAction
        ) { action in
            Button("Clear", role: .destructive) {
                perform(action)
            }
            Button("Cancel", role: .cancel) {}
        } message: { action in
            Text(action.message)
        }
        // The PIN authorisation only lasts while this screen stays in front.
        .onDisappear {
            isAuthorized = false
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                isAuthorized = false
                pendingAction = nil
                pinFlow = nil
            }
        }
    }

    // MARK: - Playlists

    private var playlistSection: some View {
        Section {
            ForEach(profiles.profiles) { profile in
                Button {
                    chosenProfile = profile
                } label: {
                    profileRow(profile)
                }
                .accessibilityIdentifier("playlist-\(profile.name)")
            }

            Button {
                editorTarget = EditorTarget(profile: nil)
            } label: {
                Label("Add playlist", systemImage: "plus")
            }
            .accessibilityIdentifier("settings-add-playlist")
        } header: {
            Text("Playlists")
        } footer: {
            if profiles.profiles.isEmpty {
                Text("Add a playlist link or an Xtream login to start watching.")
            } else {
                Text("Choose a playlist to use, edit or delete it.")
            }
        }
    }

    private func profileRow(_ profile: PlaylistProfile) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(profile.name)
                    .foregroundStyle(.primary)
                Text(sourceLabel(profile))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if profile.id == profiles.activeID {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.tint)
                    .accessibilityLabel(Text("Active"))
            }
        }
    }

    private func sourceLabel(_ profile: PlaylistProfile) -> String {
        switch profile.source {
        case .url(let address):
            return URLComponents(string: address)?.host ?? String(localized: "Playlist link")
        case .xtream(let server, let username, _):
            return String(localized: "Xtream login: \(username) at \(server)")
        }
    }

    private var refreshSection: some View {
        Section {
            if store.isLoading {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Updating the playlist…")
                        .foregroundStyle(.secondary)
                }
            } else if !store.channels.isEmpty {
                Text("\(store.channels.count) entries in \(store.groups.count) groups")
                    .foregroundStyle(.secondary)
            }

            if let error = store.errorMessage {
                Text(error)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                refresh()
            } label: {
                Label("Refresh now", systemImage: "arrow.clockwise")
            }
            .disabled(isRefreshing || store.isLoading || profiles.active == nil)

            Picker("Refresh automatically", selection: $settings.refreshMinutes) {
                ForEach(refreshChoices, id: \.self) { minutes in
                    Text(refreshLabel(minutes)).tag(minutes)
                }
            }
        } header: {
            Text("Current playlist")
        }
    }

    private var refreshChoices: [Int] {
        var choices = AppSettings.refreshChoices
        if !choices.contains(settings.refreshMinutes) { choices.append(settings.refreshMinutes) }
        return choices
    }

    private func refreshLabel(_ minutes: Int) -> String {
        if minutes < 60 { return String(localized: "Every \(minutes) minutes") }
        let hours = minutes / 60
        if hours == 1 { return String(localized: "Every hour") }
        return String(localized: "Every \(hours) hours")
    }

    private func refresh() {
        isRefreshing = true
        Task {
            await store.load()
            isRefreshing = false
        }
    }

    // MARK: - General

    private var startSection: some View {
        Section {
            Picker("Start on", selection: $settings.startupTab) {
                ForEach(AppSettings.Tab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .accessibilityIdentifier("startup-tab")

            Toggle("Hide watched movies and series", isOn: $settings.hideWatched)
        } header: {
            Text("General")
        }
    }

    private var playbackSection: some View {
        Section {
            Toggle("Play the next episode automatically", isOn: $settings.autoplayNextEpisode)

            Picker("Skip step", selection: $settings.skipInterval) {
                ForEach(skipChoices, id: \.self) { seconds in
                    Text("\(seconds) seconds").tag(seconds)
                }
            }

            Picker("Audio language", selection: $settings.preferredAudioLanguage) {
                Text("Automatic").tag("")
                ForEach(languageChoices(including: settings.preferredAudioLanguage)) { choice in
                    Text(choice.title).tag(choice.value)
                }
            }

            Picker("Subtitles", selection: $settings.preferredSubtitleLanguage) {
                Text("Automatic").tag("")
                Text("Off").tag("off")
                ForEach(languageChoices(including: settings.preferredSubtitleLanguage)) { choice in
                    Text(choice.title).tag(choice.value)
                }
            }
        } header: {
            Text("Playback")
        } footer: {
            Text("The language is used when a stream offers it. You can still change tracks while watching.")
        }
    }

    private var skipChoices: [Int] {
        var choices = AppSettings.skipChoices
        if !choices.contains(settings.skipInterval) { choices.append(settings.skipInterval) }
        return choices
    }

    /// The fixed list, plus the saved value when the player stored another language.
    private func languageChoices(including current: String) -> [LanguageChoice] {
        var choices = Self.languages
        if !current.isEmpty, current != "off", !choices.contains(where: { $0.value == current }) {
            choices.append(LanguageChoice(value: current, title: current))
        }
        return choices
    }

    private var appearanceSection: some View {
        Section {
            Picker("Accent color", selection: $settings.accent) {
                ForEach(AppSettings.Accent.allCases) { accent in
                    Text(accent.title).tag(accent)
                }
            }
        } header: {
            Text("Appearance")
        }
    }

    // MARK: - Parental controls

    private var parentalSection: some View {
        Section {
            if parental.hasPIN {
                if parental.isUnlocked {
                    Button {
                        parental.lock()
                        isAuthorized = false
                    } label: {
                        Label("Lock now", systemImage: "lock")
                    }
                } else {
                    Button {
                        pinFlow = .unlock
                    } label: {
                        Label("Unlock locked groups", systemImage: "lock.open")
                    }
                }

                Button("Change PIN") {
                    guarded { pinFlow = .create }
                }

                Button("Remove PIN", role: .destructive) {
                    guarded {
                        parental.removePIN()
                        isAuthorized = false
                    }
                }
            } else {
                Button {
                    pinFlow = .create
                } label: {
                    Label("Set a PIN", systemImage: "lock")
                }
            }

            Button {
                guarded { showLockedGroups = true }
            } label: {
                countRow(String(localized: "Locked groups"), count: parental.lockedGroups.count)
            }

            Button {
                guarded { showHiddenGroups = true }
            } label: {
                countRow(String(localized: "Hidden groups"), count: parental.hiddenGroups.count)
            }
        } header: {
            Text("Parental controls")
        } footer: {
            if parental.hasPIN {
                Text("Locked groups appear only after the PIN is entered. Hidden groups never appear.")
            } else {
                Text("Set a PIN to lock groups. Without a PIN, locked groups stay visible.")
            }
        }
    }

    private func countRow(_ title: String, count: Int) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.primary)
            Spacer()
            Text("\(count)")
                .foregroundStyle(.secondary)
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// Runs the action right away, or after the PIN when one is set.
    private func guarded(_ action: @escaping () -> Void) {
        if parental.hasPIN && !isAuthorized {
            pendingAction = action
            pinFlow = .authorize
        } else {
            action()
        }
    }

    @ViewBuilder
    private func pinSheet(for flow: PinFlow) -> some View {
        switch flow {
        case .authorize:
            PINEntryView(
                title: String(localized: "Enter your PIN"),
                onSubmit: { pin in
                    guard parental.check(pin) else { return false }
                    isAuthorized = true
                    pinFlow = nil
                    let action = pendingAction
                    pendingAction = nil
                    // Wait until the sheet is gone before the next screen opens.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                        action?()
                    }
                    return true
                },
                onCancel: {
                    pendingAction = nil
                    pinFlow = nil
                }
            )
        case .unlock:
            PINEntryView(
                title: String(localized: "Enter your PIN"),
                onSubmit: { pin in
                    guard parental.unlock(with: pin) else { return false }
                    isAuthorized = true
                    pinFlow = nil
                    return true
                },
                onCancel: {
                    pinFlow = nil
                }
            )
        case .create:
            NewPINView(
                onDone: { pin in
                    parental.setPIN(pin)
                    isAuthorized = true
                    pinFlow = nil
                },
                onCancel: {
                    pinFlow = nil
                }
            )
        }
    }

    // MARK: - Data and about

    private var dataSection: some View {
        Section {
            Button("Clear history", role: .destructive) {
                dataAction = .history
            }
            Button("Clear watched marks", role: .destructive) {
                dataAction = .watched
            }
            Button("Clear favorites", role: .destructive) {
                dataAction = .favorites
            }
        } header: {
            Text("Data")
        }
    }

    private func perform(_ action: DataAction) {
        switch action {
        case .history: library.clearHistory()
        case .watched: library.clearWatched()
        case .favorites: library.clearFavorites()
        }
    }

    private var aboutSection: some View {
        Section {
            HStack {
                Text("Version")
                Spacer()
                Text("\(Self.version) (\(Self.build))")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("About")
        } footer: {
            Text("TVStream One plays the playlists you add. It does not come with any channels.")
        }
    }

    // MARK: - Helpers

    private func editor(for target: EditorTarget) -> some View {
        PlaylistEditorView(profile: target.profile) { saved in
            if target.profile == nil {
                Task { await profiles.add(saved, in: store) }
            } else {
                Task { await profiles.update(saved, in: store) }
            }
        }
    }

    /// True while the optional holds a value; setting false clears it.
    private func presence<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
        Binding(
            get: { value.wrappedValue != nil },
            set: { isPresented in
                if !isPresented { value.wrappedValue = nil }
            }
        )
    }
}
