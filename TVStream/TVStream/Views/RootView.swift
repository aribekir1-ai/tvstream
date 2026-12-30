import SwiftUI

struct RootView: View {
    @EnvironmentObject private var store: PlaylistStore
    @EnvironmentObject private var guide: GuideStore
    @EnvironmentObject private var additions: AdditionsStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            Group {
                if store.hasContent {
                    ChannelGridView(showSettings: $showSettings)
                } else {
                    EmptyStateView(showSettings: $showSettings)
                }
            }
            .navigationTitle("TVStream")
        }
        // Outside the stack, so it stays open when the screen behind it changes.
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .task {
            if store.channels.isEmpty { await store.loadAtLaunch() }
        }
        .task(id: store.revision) {
            await additions.update(channels: store.channels, playlistURL: store.shownURL)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await store.refreshIfStale() } }
        }
        .task(id: store.revision) {
            await guide.load(url: store.guideURL, channels: store.channels)
        }
        .modifier(StartupPreviewSaver())
    }
}

private struct EmptyStateView: View {
    @EnvironmentObject private var store: PlaylistStore
    @Binding var showSettings: Bool

    var body: some View {
        VStack(spacing: 40) {
            Image(systemName: "tv")
                .font(.system(size: 120, weight: .thin))
                .foregroundStyle(.secondary)

            VStack(spacing: 16) {
                Text("No playlist loaded")
                    .font(.title2)
                Text("Add an M3U or M3U8 playlist URL to start watching.")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }

            Button("Add playlist") {
                showSettings = true
            }

            if let error = store.errorMessage {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 900)
            }
        }
        .padding(80)
    }
}
