import SwiftUI

/// TV guide: one row per channel with what is on now and the next three programmes.
struct GuideView: View {
    @EnvironmentObject private var catalog: Catalog
    @EnvironmentObject private var guide: GuideStore
    @EnvironmentObject private var player: PlayerCoordinator

    @State private var group: String?
    @State private var shown: [Channel] = []
    @State private var groups: [String] = []
    @State private var hasFiltered = false

    init() {}

    private struct FilterKey: Equatable {
        let group: String?
        let catalogRevision: Int
        let guideRevision: Int
    }

    private var filterKey: FilterKey {
        FilterKey(group: group, catalogRevision: catalog.revision, guideRevision: guide.revision)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.gridSpacing) {
                if !groups.isEmpty {
                    ChipBar(items: groups, selection: $group)
                        .tvFocusSection()
                }
                content
            }
            .padding(.vertical, Theme.gridSpacing)
        }
        .navigationTitle(Text("TV Guide"))
        .inlineTitle()
        .task(id: filterKey) { await filter() }
    }

    @ViewBuilder
    private var content: some View {
        if !shown.isEmpty {
            // One clock for all rows; it ticks once a minute.
            TimelineView(.periodic(from: Date(), by: 60)) { context in
                LazyVStack(alignment: .leading, spacing: Platform.isTV ? 28 : 12) {
                    ForEach(shown) { channel in
                        Button {
                            player.play(channel, siblings: shown)
                        } label: {
                            GuideRow(channel: channel,
                                     programmes: guide.programmes(for: channel, from: context.date),
                                     date: context.date)
                        }
                        .cardButtonStyle()
                        .accessibilityIdentifier("channel-\(channel.name)")
                    }
                }
                .screenPadding()
            }
            .tvFocusSection()
        } else if !hasFiltered || catalog.isBuilding {
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .padding(.top, 80)
        } else if !guide.hasGuide {
            EmptyState(icon: "list.bullet.rectangle",
                       title: String(localized: "No TV guide"),
                       message: String(localized: "This playlist does not come with a programme guide."))
        } else if group != nil {
            EmptyState(icon: "list.bullet.rectangle",
                       title: String(localized: "No guide for this group"),
                       message: nil,
                       actionTitle: String(localized: "Show all groups"),
                       action: { group = nil })
        } else {
            EmptyState(icon: "list.bullet.rectangle",
                       title: String(localized: "No programmes"),
                       message: String(localized: "The guide has nothing for your channels right now."))
        }
    }

    /// Keeps the channels the guide knows, off the main thread.
    private func filter() async {
        let live = catalog.snapshot.live
        let keys = guide.guideKeys
        let wantedGroup = group

        let result = await Task.detached(priority: .userInitiated) { () -> (channels: [Channel], groups: [String]) in
            let covered = live.filter { channel in
                if let id = channel.guideID, keys.contains(id) { return true }
                return keys.contains(channel.name.folded)
            }
            let groups = Set(covered.map(\.group)).sorted {
                $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
            }
            if let wantedGroup, groups.contains(wantedGroup) {
                return (covered.filter { $0.group == wantedGroup }, groups)
            }
            return (covered, groups)
        }.value

        guard !Task.isCancelled else { return }
        shown = result.channels
        groups = result.groups
        hasFiltered = true
        if let wantedGroup, !result.groups.contains(wantedGroup) { group = nil }
    }
}

/// One channel in the guide. Pure look; the parent makes it a button.
private struct GuideRow: View {
    let channel: Channel
    /// The programme on air first (if any), then the later ones.
    let programmes: [Programme]
    let date: Date

    private var current: Programme? {
        guard let first = programmes.first, first.start <= date else { return nil }
        return first
    }

    private var upcoming: [Programme] {
        Array(programmes.filter { $0.start > date }.prefix(3))
    }

    private var logoWidth: CGFloat { Platform.isTV ? 150 : (Platform.isPad ? 96 : 64) }

    var body: some View {
        HStack(alignment: .top, spacing: Platform.isTV ? 30 : 12) {
            logo
            VStack(alignment: .leading, spacing: Platform.isTV ? 10 : 6) {
                Text(channel.name)
                    .font(.headline)
                    .lineLimit(1)
                now
                ForEach(upcoming, id: \.start) { programme in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(Self.time(programme.start))
                            .monospacedDigit()
                        Text(programme.title)
                            .lineLimit(1)
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "play.fill")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(Platform.isTV ? 24 : 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
    }

    @ViewBuilder
    private var now: some View {
        if let current {
            VStack(alignment: .leading, spacing: 4) {
                Text(current.title)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text("\(Self.time(current.start)) – \(Self.time(current.end))")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                ProgressView(value: Self.fraction(of: current, at: date))
                    .frame(maxWidth: Platform.isTV ? 600 : 320)
            }
        } else {
            Text("No programme information")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var logo: some View {
        AsyncImage(url: channel.logo) { phase in
            if let image = phase.image {
                image
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "tv")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: logoWidth, height: logoWidth * 9 / 16)
    }

    private static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    private static func fraction(of programme: Programme, at date: Date) -> Double {
        let length = programme.end.timeIntervalSince(programme.start)
        guard length > 0 else { return 0 }
        return min(max(date.timeIntervalSince(programme.start) / length, 0), 1)
    }
}
