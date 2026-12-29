import SwiftUI

struct ChannelGridView: View {
    @EnvironmentObject private var store: PlaylistStore
    @State private var selectedGroup = ChannelGridView.allGroups

    static let allGroups = "All"

    private var filteredChannels: [Channel] {
        guard selectedGroup != Self.allGroups else { return store.channels }
        return store.channels.filter { $0.group == selectedGroup }
    }

    private let columns = [GridItem(.adaptive(minimum: 280), spacing: 40)]

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            if store.groups.count > 1 {
                groupPicker
            }

            ScrollView {
                LazyVGrid(columns: columns, spacing: 40) {
                    ForEach(filteredChannels) { channel in
                        NavigationLink(value: channel) {
                            ChannelCard(channel: channel)
                        }
                        .buttonStyle(.card)
                    }
                }
                .padding(.horizontal, 60)
                .padding(.vertical, 20)
            }
        }
        .navigationDestination(for: Channel.self) { channel in
            PlayerView(channel: channel)
        }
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
        }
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
