import SwiftUI

/// Adds or edits a playlist: a plain link, or an Xtream Codes login.
struct PlaylistEditorView: View {
    private let profile: PlaylistProfile?
    private let onSave: (PlaylistProfile) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var usesLogin: Bool
    @State private var name: String
    @State private var link: String
    @State private var server: String
    @State private var username: String
    @State private var password: String
    @State private var problem: String?

    init(profile: PlaylistProfile?, onSave: @escaping (PlaylistProfile) -> Void) {
        self.profile = profile
        self.onSave = onSave

        var usesLogin = false
        var link = ""
        var server = ""
        var username = ""
        var password = ""
        if let profile {
            switch profile.source {
            case .url(let address):
                link = address
            case .xtream(let savedServer, let savedUsername, let savedPassword):
                usesLogin = true
                server = savedServer
                username = savedUsername
                password = savedPassword
            }
        }
        _usesLogin = State(initialValue: usesLogin)
        _name = State(initialValue: profile?.name ?? "")
        _link = State(initialValue: link)
        _server = State(initialValue: server)
        _username = State(initialValue: username)
        _password = State(initialValue: password)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("My playlist", text: $name)
                        .autocorrectionDisabled()
                }

                Section("Type") {
                    Picker("Type", selection: $usesLogin) {
                        Text("Playlist link").tag(false)
                        Text("Xtream login").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                if usesLogin {
                    Section {
                        TextField("Server, for example http://example.com:8080", text: $server)
                            .textContentType(.URL)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                        TextField("Username", text: $username)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                        SecureField("Password", text: $password)
                    } header: {
                        Text("Xtream login")
                    } footer: {
                        Text("Use the server address, username and password from your provider.")
                    }
                } else {
                    Section {
                        TextField("https://example.com/list.m3u", text: $link)
                            .textContentType(.URL)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    } header: {
                        Text("Playlist link (M3U or M3U8)")
                    } footer: {
                        Text("The link must start with http:// or https://")
                    }
                }

                if let problem {
                    Section {
                        Text(problem)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Section {
                    Button("Save") { save() }
                        .accessibilityIdentifier("playlist-save")
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
            .navigationTitle(profile == nil ? Text("Add playlist") : Text("Edit playlist"))
        }
    }

    @MainActor
    private func save() {
        let source: PlaylistProfile.Source
        var fallbackName = String(localized: "My playlist")

        if usesLogin {
            let cleanServer = server.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanPassword = password.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanServer.isEmpty else {
                problem = String(localized: "Enter the server address.")
                return
            }
            let withScheme = cleanServer.contains("://") ? cleanServer : "http://" + cleanServer
            guard let host = Self.host(of: withScheme) else {
                problem = String(localized: "The server address is not valid. It should look like http://example.com:8080")
                return
            }
            guard !cleanUsername.isEmpty else {
                problem = String(localized: "Enter the username.")
                return
            }
            guard !cleanPassword.isEmpty else {
                problem = String(localized: "Enter the password.")
                return
            }
            fallbackName = host
            source = .xtream(server: cleanServer, username: cleanUsername, password: cleanPassword)
        } else {
            let cleanLink = link.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanLink.isEmpty else {
                problem = String(localized: "Enter the playlist link.")
                return
            }
            guard let host = Self.host(of: cleanLink) else {
                problem = String(localized: "The link is not valid. It must start with http:// or https:// and contain a server name.")
                return
            }
            fallbackName = host
            source = .url(cleanLink)
        }

        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = cleanName.isEmpty ? fallbackName : cleanName
        problem = nil

        if var edited = profile {
            edited.name = finalName
            edited.source = source
            onSave(edited)
        } else {
            onSave(PlaylistProfile(name: finalName, source: source))
        }
        dismiss()
    }

    /// The host of an http(s) address, or nil when the address is not usable.
    private static func host(of address: String) -> String? {
        guard let components = URLComponents(string: address),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty else { return nil }
        return host
    }
}
