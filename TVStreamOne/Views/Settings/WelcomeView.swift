import SwiftUI

/// First run: says what the app does and offers to add a playlist.
struct WelcomeView: View {
    @EnvironmentObject private var store: PlaylistStore
    @EnvironmentObject private var profiles: ProfileStore

    @State private var isAdding = false

    init() {}

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                Image(systemName: "play.tv.fill")
                    .font(.system(size: 80))
                    .foregroundStyle(.tint)

                Text("Welcome to TVStream One")
                    .font(.largeTitle)
                    .bold()
                    .multilineTextAlignment(.center)

                Text("Watch live TV, movies and series from your own playlist on Apple TV, iPhone and iPad.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                VStack(alignment: .leading, spacing: 18) {
                    feature("tv", String(localized: "Live channels with a TV guide"))
                    feature("film", String(localized: "Movies and series with resume and watched marks"))
                    feature("heart", String(localized: "Favorites, search and several playlists"))
                    feature("lock", String(localized: "Parental controls with a PIN"))
                }

                Button {
                    isAdding = true
                } label: {
                    Label("Add playlist", systemImage: "plus")
                        .padding(.horizontal, 24)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("welcome-add-playlist")

                if store.isLoading {
                    ProgressView("Loading playlist…")
                }

                if let error = store.errorMessage {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }

                Text("You need a playlist link (M3U) or an Xtream login from your TV provider.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: 900)
            .padding(40)
            .frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $isAdding) {
            PlaylistEditorView(profile: nil) { profile in
                Task { await profiles.add(profile, in: store) }
            }
        }
    }

    private func feature(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 44)
            Text(text)
                .font(.body)
        }
    }
}
