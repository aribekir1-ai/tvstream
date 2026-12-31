import SwiftUI

/// 2:3 for films and shows, 16:9 for channels.
enum CardStyle { case poster, landscape }

/// Pure look, no behaviour: artwork, badges, progress and a title below.
struct MediaCard: View {
    private let title: String
    private let imageURL: URL?
    private let caption: String?
    private let progress: Double?
    private let isWatched: Bool
    private let isFavorite: Bool
    private let style: CardStyle
    /// The video whose length is shown on the artwork.
    private let lengthOf: Channel?

    init(title: String, imageURL: URL?, caption: String? = nil, progress: Double? = nil,
         isWatched: Bool = false, isFavorite: Bool = false, style: CardStyle = .poster,
         lengthOf: Channel? = nil) {
        self.title = title
        self.imageURL = imageURL
        self.caption = caption
        self.progress = progress
        self.isWatched = isWatched
        self.isFavorite = isFavorite
        self.style = style
        self.lengthOf = lengthOf
    }

    private var ratio: CGFloat { style == .poster ? 2.0 / 3.0 : 16.0 / 9.0 }
    private var idealWidth: CGFloat { style == .poster ? Theme.posterWidth : Theme.landscapeWidth }
    private var badgeSize: CGFloat { Platform.isTV ? 24 : 13 }

    var body: some View {
        VStack(alignment: .leading, spacing: Platform.isTV ? 12 : 6) {
            artwork
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Platform.isTV ? .caption : .footnote)
                    .fontWeight(.medium)
                    .foregroundStyle(.primary)
                    .lineLimit(style == .poster ? 2 : 1, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                if let caption, !caption.isEmpty {
                    Text(caption)
                        .font(Platform.isTV ? .caption2 : .caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Platform.isTV ? 12 : 2)
            .padding(.bottom, Platform.isTV ? 12 : 0)
        }
        // Shelves use the ideal width, grids stretch the card to the column.
        .frame(minWidth: 60, idealWidth: idealWidth, maxWidth: .infinity)
    }

    private var artwork: some View {
        Color.white.opacity(0.08)
            .aspectRatio(ratio, contentMode: .fit)
            .overlay { picture }
            .overlay(alignment: .topTrailing) { badges }
            .overlay(alignment: .bottomTrailing) { length }
            .overlay(alignment: .bottom) { progressBar }
            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
    }

    @ViewBuilder
    private var picture: some View {
        if let imageURL {
            AsyncImage(url: imageURL) { phase in
                if let image = phase.image {
                    if style == .poster {
                        image.resizable().scaledToFill()
                    } else {
                        image.resizable().scaledToFit().padding(Platform.isTV ? 24 : 12)
                    }
                } else {
                    placeholder
                }
            }
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        VStack(spacing: 8) {
            Image(systemName: style == .poster ? "film" : "tv")
                .font(Platform.isTV ? .title2 : .title3)
                .foregroundStyle(.secondary)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .padding(8)
    }

    @ViewBuilder
    private var badges: some View {
        if isWatched || isFavorite {
            HStack(spacing: 4) {
                if isFavorite {
                    Image(systemName: "star.fill")
                        .foregroundStyle(.yellow)
                        .accessibilityLabel(Text("Favorite"))
                }
                if isWatched {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .accessibilityLabel(Text("Watched"))
                }
            }
            .font(.system(size: badgeSize, weight: .semibold))
            .padding(.horizontal, Platform.isTV ? 10 : 6)
            .padding(.vertical, Platform.isTV ? 8 : 4)
            .background(Color.black.opacity(0.65), in: Capsule())
            .padding(Platform.isTV ? 10 : 6)
        }
    }

    @ViewBuilder
    private var length: some View {
        if let lengthOf {
            VideoLength(channel: lengthOf, isBadge: true)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white)
                .padding(Platform.isTV ? 12 : 7)
        }
    }

    @ViewBuilder
    private var progressBar: some View {
        if let progress, progress > 0 {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Color.black.opacity(0.5)
                    Color.accentColor
                        .frame(width: geometry.size.width * CGFloat(min(max(progress, 0), 1)))
                }
            }
            .frame(height: Platform.isTV ? 8 : 4)
        }
    }
}
