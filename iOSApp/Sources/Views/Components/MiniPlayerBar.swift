import SwiftUI
import BitChordCore

public struct MiniPlayerBar: View {
    @ObservedObject private var audio = AudioEngine.shared
    @ObservedObject private var appState = AppState.shared

    public init() {}

    public var body: some View {
        if let song = audio.currentSong {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ArtworkImage(urlString: song.thumbnailUrl, targetPx: ArtworkSize.rowPx, cornerRadius: 8)
                        .frame(width: 44, height: 44)
                        .shadow(color: .black.opacity(0.25), radius: 4, y: 2)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(song.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.primary)
                            .lineLimit(1)
                        Text(audio.isBuffering ? "Loading stream…" : song.artist)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    if audio.isBuffering {
                        ProgressView()
                            .scaleEffect(0.85)
                            .padding(.horizontal, 8)
                    } else {
                        Button {
                            audio.togglePlayPause()
                        } label: {
                            Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                                .font(.title3)
                                .foregroundColor(.primary)
                                .frame(width: 36, height: 36)
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        audio.skipNext()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.body)
                            .foregroundColor(.primary)
                            .frame(width: 34, height: 36)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                GeometryReader { geo in
                    let pct = audio.duration > 0 ? min(max(audio.currentTime / audio.duration, 0), 1) : 0
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(Color.primary.opacity(0.08))
                        Rectangle()
                            .fill(BitChordTheme.accentRed)
                            .frame(width: geo.size.width * pct)
                    }
                }
                .frame(height: 2)
            }
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.primary.opacity(0.1), lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
            .padding(.horizontal, 12)
            .contentShape(Rectangle())
            .onTapGesture {
                appState.isNowPlayingPresented = true
            }
        }
    }
}
