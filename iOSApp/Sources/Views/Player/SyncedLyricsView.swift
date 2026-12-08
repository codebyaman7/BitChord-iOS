import SwiftUI
import BitChordCore

public struct SyncedLyricsView: View {
    public let song: Song

    @ObservedObject private var audio = AudioEngine.shared
    @ObservedObject private var appState = AppState.shared

    @State private var result: LyricsResult?
    @State private var isLoading = true
    @State private var selectedSourceOverride: LyricsSource?

    public init(song: Song) {
        self.song = song
    }

    private var activeIndex: Int? {
        guard let lines = result?.lines, !lines.isEmpty else { return nil }
        let posMs = Int64(audio.currentTime * 1000.0)
        guard lines.contains(where: { $0.timeMs > 0 }) else { return nil }
        var match: Int?
        for (i, line) in lines.enumerated() {
            if line.timeMs <= posMs {
                match = i
            } else {
                break
            }
        }
        return match
    }

    public var body: some View {
        VStack(spacing: 8) {
            providerBar

            if isLoading {
                Spacer()
                ProgressView("Fetching lyrics…")
                    .tint(.white)
                    .foregroundColor(.white.opacity(0.8))
                Spacer()
            } else if let lines = result?.lines, !lines.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            Spacer().frame(height: 36)

                            ForEach(lines.indices, id: \.self) { idx in
                                let line = lines[idx]
                                let isActive = (idx == activeIndex)
                                let isSynced = line.timeMs > 0 || !line.words.isEmpty

                                lyricLineView(line: line, isActive: isActive, isSynced: isSynced)
                                    .id(idx)
                                    .onTapGesture {
                                        if isSynced {
                                            audio.seek(to: Double(line.timeMs) / 1000.0)
                                        }
                                    }
                            }

                            Spacer().frame(height: 80)
                        }
                        .padding(.vertical, 12)
                    }
                    .onChange(of: activeIndex) { newIdx in
                        guard let target = newIdx else { return }
                        withAnimation(.easeInOut(duration: 0.45)) {
                            proxy.scrollTo(target, anchor: .center)
                        }
                    }
                }
            } else {
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: "quote.bubble")
                        .font(.largeTitle)
                        .foregroundColor(.white.opacity(0.4))
                    Text("No lyrics found")
                        .font(.headline)
                        .foregroundColor(.white.opacity(0.85))
                    Text("Try picking another provider above.")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.55))
                }
                Spacer()
            }
        }
        .task(id: "\(song.videoId)|\(selectedSourceOverride?.rawValue ?? "auto")") {
            await loadLyrics()
        }
    }

    private var providerBar: some View {
        HStack {
            Menu {
                Button("Automatic (Best Match)") {
                    selectedSourceOverride = nil
                }
                Divider()
                ForEach(LyricsSource.offered) { src in
                    Button {
                        selectedSourceOverride = src
                    } label: {
                        HStack {
                            Text(src.label)
                            if src.wordSynced {
                                Text("• Word-synced")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "sparkles")
                        .font(.caption2)
                    Text(result?.source.label ?? selectedSourceOverride?.label ?? "Auto Lyrics")
                        .font(.caption.weight(.semibold))
                    if result?.lines.contains(where: { $0.isWordSynced }) == true {
                        Text("WORD")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(BitChordTheme.accentRed.opacity(0.85), in: Capsule())
                    }
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.14), in: Capsule())
            }
            Spacer()
        }
    }

    @ViewBuilder
    private func lyricLineView(line: LyricLine, isActive: Bool, isSynced: Bool) -> some View {
        let alignTrailing = (line.alignment == .trailing)
        let posMs = Int64(audio.currentTime * 1000.0)

        VStack(alignment: alignTrailing ? .trailing : .leading, spacing: 4) {
            if line.isInstrumental {
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { _ in
                        Circle()
                            .fill(Color.white.opacity(isActive ? 0.95 : 0.35))
                            .frame(width: 8, height: 8)
                    }
                }
                .padding(.vertical, 6)
            } else if isActive && !line.words.isEmpty {
                wordSyncedFlow(words: line.words, posMs: posMs, alignTrailing: alignTrailing)
            } else {
                Text(line.text)
                    .font(.system(size: isActive ? 28 : 23, weight: .bold, design: .rounded))
                    .foregroundColor(
                        !isSynced
                            ? .white.opacity(0.85)
                            : (isActive ? .white : .white.opacity(0.42))
                    )
                    .multilineTextAlignment(alignTrailing ? .trailing : .leading)
                    .scaleEffect(isActive ? 1.02 : 1.0, anchor: alignTrailing ? .trailing : .leading)
                    .animation(.easeOut(duration: 0.25), value: isActive)
            }

            if let bg = line.backgroundText, !bg.isEmpty {
                Text(bg)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundColor(.white.opacity(isActive ? 0.72 : 0.32))
                    .multilineTextAlignment(alignTrailing ? .trailing : .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: alignTrailing ? .trailing : .leading)
    }

    private func wordSyncedFlow(words: [LyricWord], posMs: Int64, alignTrailing: Bool) -> some View {
        // Combine words using AttributedString for crisp native wrapping with per-word opacity highlight
        var combined = AttributedString()
        for (idx, word) in words.enumerated() {
            var part = AttributedString(word.text + (idx < words.count - 1 ? " " : ""))
            if posMs >= word.endMs {
                part.foregroundColor = .white
            } else if posMs >= word.startMs {
                part.foregroundColor = .white
            } else {
                part.foregroundColor = .white.opacity(0.42)
            }
            combined.append(part)
        }
        return Text(combined)
            .font(.system(size: 28, weight: .bold, design: .rounded))
            .multilineTextAlignment(alignTrailing ? .trailing : .leading)
    }

    private func loadLyrics() async {
        isLoading = true
        result = await LyricsRepository.shared.lyrics(
            videoId: song.videoId,
            title: song.title,
            artist: song.artist,
            durationMs: song.durationMillis,
            album: song.albumName,
            enabledSources: appState.enabledLyricsSources,
            order: appState.lyricsSourceOrder,
            preferSyllableSync: appState.preferSyllableSync,
            forcedSource: selectedSourceOverride
        )
        isLoading = false
    }
}
