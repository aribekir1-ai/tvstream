import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: PlaylistStore
    @Environment(\.dismiss) private var dismiss

    private static let version =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"

    var body: some View {
        VStack(alignment: .leading, spacing: 40) {
            Text("Playlist")
                .font(.title2)

            VStack(alignment: .leading, spacing: 16) {
                Text("M3U or M3U8 URL")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                TextField("https://example.com/list.m3u", text: $store.playlistURL)
                    .textContentType(.URL)
            }

            if let error = store.errorMessage {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(.red)
            }

            HStack(spacing: 30) {
                Button {
                    Task {
                        await store.load()
                        if store.errorMessage == nil, !store.channels.isEmpty {
                            dismiss()
                        }
                    }
                } label: {
                    Text(store.isLoading ? "Loading…" : "Load playlist")
                }
                .disabled(store.isLoading)

                Button("Cancel") {
                    dismiss()
                }
            }

            if !store.channels.isEmpty {
                Text("\(store.channels.count) channels in \(store.groups.count) groups")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text("Version \(Self.version)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(80)
        .frame(maxWidth: 1200, alignment: .leading)
    }
}
