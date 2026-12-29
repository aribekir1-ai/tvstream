import SwiftUI

struct ChannelGridView: View {
    @EnvironmentObject private var store: PlaylistStore
    @State private var selectedGroup = ChannelGridView.allGroups
    @State private var query = ""
    /// nil until the first filter pass finishes.
    @State private var visibleChannels: [Channel]?

    static let allGroups = "All"

    private struct FilterKey: Equatable {
        let query: String
        let group: String
        let revision: Int
    }

    private let columns = [GridItem(.adaptive(minimum: 280), spacing: 40)]

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            searchBar

            if store.groups.count > 1 {
                groupPicker
            }

            if let visibleChannels, visibleChannels.isEmpty {
                Text("No channels match your search.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                grid
            }
        }
        .navigationDestination(for: Channel.self) { channel in
            PlayerView(channel: channel)
        }
        .onChange(of: store.revision) {
            if !store.groups.contains(selectedGroup) { selectedGroup = Self.allGroups }
        }
        .task(id: FilterKey(query: query, group: selectedGroup, revision: store.revision)) {
            let channels = store.channels
            let group = selectedGroup == Self.allGroups ? nil : selectedGroup
            let query = query
            // Off the main thread: playlists can hold tens of thousands of entries.
            let result = await Task.detached {
                Self.filter(channels, query: query, group: group)
            }.value
            if !Task.isCancelled { visibleChannels = result }
        }
    }

    /// Every word must appear in the channel name, ignoring case and accents.
    nonisolated static func filter(_ channels: [Channel], query: String, group: String?) -> [Channel] {
        let words = query.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty || group != nil else { return channels }
        return channels.filter { channel in
            (group == nil || channel.group == group)
                && words.allSatisfy { channel.name.localizedStandardContains($0) }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 30) {
            TextField("Search channels and videos", text: $query)
                .autocorrectionDisabled()
                .frame(maxWidth: 900)
                .accessibilityIdentifier("search")
            if !query.isEmpty {
                Button("Clear") { query = "" }
            }
            Spacer()
        }
        .padding(.horizontal, 60)
        .focusSection()
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 40) {
                ForEach(visibleChannels ?? []) { channel in
                    NavigationLink(value: channel) {
                        ChannelCard(channel: channel)
                    }
                    .buttonStyle(.card)
                    .accessibilityIdentifier("channel-\(channel.name)")
                }
            }
            .padding(.horizontal, 60)
            .padding(.vertical, 20)
        }
        .focusSection()
    }

    private var groupPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 20) {
                groupChip(Self.allGroups)
                ForEach(store.groups, id: \.self) { group in
                    groupChip(group)
                }
            }
            .padding(.horizontal, 60)
            .padding(.vertical, 16)
        }
        .focusSection()
    }

    private func groupChip(_ title: String) -> some View {
        Button {
            selectedGroup = title
        } label: {
            Text(title)
                .font(.callout)
                .padding(.horizontal, 28)
                .padding(.vertical, 14)
        }
        .buttonStyle(.bordered)
        .tint(selectedGroup == title ? .accentColor : .secondary)
    }
}

private struct ChannelCard: View {
    let channel: Channel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AsyncImage(url: channel.logo) { image in
                image
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } placeholder: {
                Image(systemName: "tv")
                    .font(.system(size: 44, weight: .thin))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 140, maxHeight: 140)

            Text(channel.name)
                .font(.headline)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            Text(channel.group)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
