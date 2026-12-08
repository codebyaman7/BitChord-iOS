import SwiftUI
import BitChordCore

public struct ShelfSectionView: View {
    public let shelf: HomeShelf
    public let onItemTap: (ShelfItem) -> Void
    public var onMoreTap: ((String, String?, String) -> Void)? = nil

    public init(
        shelf: HomeShelf,
        onItemTap: @escaping (ShelfItem) -> Void,
        onMoreTap: ((String, String?, String) -> Void)? = nil
    ) {
        self.shelf = shelf
        self.onItemTap = onItemTap
        self.onMoreTap = onMoreTap
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    if !shelf.subtitle.isEmpty {
                        Text(shelf.subtitle.uppercased())
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.secondary)
                    }
                    Text(shelf.title)
                        .font(.title3.bold())
                        .foregroundColor(.primary)
                }

                Spacer()

                if let moreId = shelf.moreBrowseId, let onMoreTap = onMoreTap {
                    Button {
                        onMoreTap(moreId, shelf.moreParams, shelf.title)
                    } label: {
                        HStack(spacing: 3) {
                            Text("See All")
                            Image(systemName: "chevron.right")
                                .font(.caption2.bold())
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(BitChordTheme.accentRed)
                    }
                }
            }
            .padding(.horizontal, 16)

            switch shelf.layout {
            case .list:
                listShelf
            case .video:
                videoShelf
            case .cards:
                cardsShelf
            }
        }
    }

    private var cardsShelf: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(shelf.items) { item in
                    Button {
                        onItemTap(item)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            ArtworkImage(
                                urlString: item.thumbnailUrl,
                                targetPx: ArtworkSize.cardPx,
                                cornerRadius: 12,
                                isCircle: item.browseId?.hasPrefix("UC") == true
                            )
                            .frame(width: 156, height: 156)

                            Text(item.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.primary)
                                .lineLimit(1)
                                .frame(width: 156, alignment: .leading)

                            if !item.subtitle.isEmpty {
                                Text(item.subtitle)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                                    .frame(width: 156, alignment: .leading)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var videoShelf: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(shelf.items) { item in
                    Button {
                        onItemTap(item)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            ArtworkImage(
                                urlString: item.thumbnailUrl,
                                targetPx: ArtworkSize.cardPx,
                                cornerRadius: 12
                            )
                            .frame(width: 240, height: 135)

                            Text(item.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.primary)
                                .lineLimit(1)
                                .frame(width: 240, alignment: .leading)

                            if !item.subtitle.isEmpty {
                                Text(item.subtitle)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                                    .frame(width: 240, alignment: .leading)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var listShelf: some View {
        let columns = stride(from: 0, to: shelf.items.count, by: 4).map { idx in
            Array(shelf.items[idx..<min(idx + 4, shelf.items.count)])
        }
        return ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(columns.indices, id: \.self) { colIdx in
                    VStack(spacing: 10) {
                        ForEach(columns[colIdx]) { item in
                            Button {
                                onItemTap(item)
                            } label: {
                                HStack(spacing: 12) {
                                    ArtworkImage(urlString: item.thumbnailUrl, targetPx: ArtworkSize.rowPx, cornerRadius: 8)
                                        .frame(width: 52, height: 52)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.title)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundColor(.primary)
                                            .lineLimit(1)
                                        Text(item.subtitle)
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Image(systemName: "play.fill")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                .frame(width: 295)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }
}
