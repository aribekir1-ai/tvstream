import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: PlaylistStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage(ChannelSection.startupKey) private var startup = ChannelSection.all
    @State private var isSubmitting = false

    private static let version =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"

    private var startupChoices: [ChannelSection] {
        var choices = ChannelSection.builtIn
        if store.groups.count > 1 { choices += store.groups.map(ChannelSection.group) }
        // A chosen group can disappear from the playlist.
        if !choices.contains(startup) { choices.append(startup) }
        return choices
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Text("Settings")
                .font(.title2)

            VStack(alignment: .leading, spacing: 16) {
                Text("Playlist address (M3U or M3U8)")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                TextField("https://example.com/list.m3u", text: $store.playlistURL)
                    .textContentType(.URL)
            }

            if let error = store.errorMessage {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 30) {
                Button {
                    isSubmitting = true
                    Task {
                        await store.load()
                        isSubmitting = false
                        if store.errorMessage == nil, !store.channels.isEmpty {
                            dismiss()
                        }
                    }
                } label: {
                    Text(isSubmitting ? "Loading…" : "Load playlist")
                }
                .disabled(isSubmitting)

                Button("Done") {
                    if store.hasNewAddress { Task { await store.load() } }
                    dismiss()
                }
            }
            // Full-width sections, so up and down work wherever the buttons are.
            .frame(maxWidth: .infinity, alignment: .leading)
            .focusSection()

            if !store.channels.isEmpty {
                Text("\(store.channels.count) channels in \(store.groups.count) groups")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 16) {
                Text("When the app opens, show")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                Picker("When the app opens, show", selection: $startup) {
                    ForEach(startupChoices, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .accessibilityIdentifier("startup-section")

                Text("If that section is empty, the app opens on All.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .focusSection()

            Spacer()

            Text("Version \(Self.version)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(80)
        .frame(maxWidth: 1200, alignment: .leading)
    }
}
