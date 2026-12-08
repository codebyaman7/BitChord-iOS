import SwiftUI
import BitChordCore

public struct SongRowView: View {
    public let song: Song
    public var indexNumber: Int? = nil
    public let onTap: () -> Void
    public var onNavigate: ((NavigationTarget) -> Void)? = nil

    @ObservedObject private var audio = AudioEngine.shared
    @ObservedObject private var downloads = DownloadManager.shared
    @ObservedObject private var appState = AppState.shared

    private var isCurrent: Bool {
        guard let cur = audio.currentSong else { return false }
        return cur.videoId == song.videoId || cur.isSameTrack(as: song)
    }

    public init(
        song: Song,
        indexNumber: Int? = nil,
        onTap: @escaping () -> Void,
        onNavigate: ((NavigationTarget) -> Void)? = nil
    ) {
        self.song = song
        self.indexNumber = indexNumber
        self.onTap = onTap
        self.onNavigate = onNavigate
    }

    public var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                if let num = indexNumber {
                    Text("\(num)")
                        .font(.subheadline.monospacedDigit())
                        .foregroundColor(isCurrent ? BitChordTheme.accentRed : .secondary)
                        .frame(width: 24, alignment: .center)
                } else {
                    ZStack {
                        ArtworkImage(urlString: song.thumbnailUrl, targetPx: ArtworkSize.rowPx, cornerRadius: 8)
                            .frame(width: 50, height: 50)
                        if isCurrent {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.black.opacity(0.45))
                                .frame(width: 50, height: 50)
                            Image(systemName: audio.isPlaying ? "waveform" : "pause.fill")
                                .font(.caption.bold())
                                .foregroundColor(BitChordTheme.accentRed)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(song.title)
                            .font(.body.weight(.medium))
                            .foregroundColor(isCurrent ? BitChordTheme.accentRed : .primary)
                            .lineLimit(1)

                        if song.isExplicit == true {
                            Text("E")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Color.secondary.opacity(0.25), in: RoundedRectangle(cornerRadius: 3))
                                .foregroundColor(.secondary)
                        }
                    }

                    HStack(spacing: 4) {
                        if downloads.isDownloaded(song.videoId) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        Text(song.artist)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                if let duration = song.durationText {
                    Text(duration)
                        .font(.caption.monospacedDigit())
                        .foregroundColor(.secondary)
                }

                Menu {
                    menuContent
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body)
                        .foregroundColor(.secondary)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
            }
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { menuContent }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                audio.playNext(song)
            } label: {
                Label("Play Next", systemImage: "text.insert")
            }
            .tint(.indigo)
        }
    }

    @ViewBuilder
    private var menuContent: some View {
        Button {
            audio.playNext(song)
        } label: {
            Label("Play Next", systemImage: "text.insert")
        }

        Button {
            audio.addToQueue(song)
        } label: {
            Label("Add to Queue", systemImage: "text.append")
        }

        Divider()

        let liked = appState.likedVideoIds.contains(song.videoId)
        Button {
            appState.toggleLike(song: song)
        } label: {
            Label(liked ? "Remove Favorite" : "Favorite", systemImage: liked ? "heart.slash" : "heart")
        }

        if downloads.isDownloaded(song.videoId) {
            Button(role: .destructive) {
                downloads.deleteDownload(song.videoId)
            } label: {
                Label("Remove Download", systemImage: "trash")
            }
        } else {
            Button {
                downloads.download(song)
            } label: {
                Label("Download Offline", systemImage: "arrow.down.circle")
            }
        }

        if let albumId = song.albumId, let nav = onNavigate {
            Button {
                nav(.browse(browseId: albumId, title: song.albumName ?? "Album", params: nil, subtitle: song.artist, thumbnailUrl: song.thumbnailUrl))
            } label: {
                Label("Go to Album", systemImage: "square.stack")
            }
        }

        if let artistId = song.artistId, let nav = onNavigate {
            Button {
                nav(.artist(browseId: artistId, name: song.artist))
            } label: {
                Label("Go to Artist", systemImage: "music.mic")
            }
        }
    }
}
