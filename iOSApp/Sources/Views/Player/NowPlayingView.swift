import SwiftUI
import AVKit
import BitChordCore

public struct NowPlayingView: View {
    @ObservedObject private var audio = AudioEngine.shared
    @ObservedObject private var appState = AppState.shared
    @ObservedObject private var downloads = DownloadManager.shared
    @Environment(\.dismiss) private var dismiss

    @State private var showLyrics = false
    @State private var showQueue = false
    @State private var showNerdStats = false
    @State private var showEqualizer = false
    @State private var isDraggingScrubber = false
    @State private var dragTime: TimeInterval = 0
    @State private var inlineLyrics: [LyricLine] = []

    public init() {}

    private var currentInlineLyricText: String? {
        guard !inlineLyrics.isEmpty else { return nil }
        let posMs = Int64(audio.currentTime * 1000.0)
        var current: LyricLine?
        for line in inlineLyrics where line.timeMs > 0 {
            if line.timeMs <= posMs { current = line } else { break }
        }
        guard let line = current, !line.isInstrumental else { return nil }
        return line.text
    }

    public var body: some View {
        ZStack {
            ArtworkMeshBackdrop(
                artworkUrl: audio.currentSong?.thumbnailUrl,
                isPlaying: audio.isPlaying,
                reduceMotion: appState.reduceMotion
            )

            if let song = audio.currentSong {
                if showLyrics {
                    lyricsFullStage(song: song)
                        .transition(.opacity)
                } else {
                    coverFullStage(song: song)
                        .transition(.opacity)
                }
            } else {
                VStack {
                    Button("Close") { dismiss() }
                    Text("Nothing Playing").foregroundColor(.white.opacity(0.7))
                }
            }
        }
        .preferredColorScheme(.dark)
        .task(id: audio.currentSong?.videoId) {
            inlineLyrics = []
            guard let s = audio.currentSong else { return }
            if let res = await LyricsRepository.shared.lyrics(
                videoId: s.videoId,
                title: s.title,
                artist: s.artist,
                durationMs: s.durationMillis,
                album: s.albumName,
                enabledSources: appState.enabledLyricsSources,
                order: appState.lyricsSourceOrder,
                preferSyllableSync: appState.preferSyllableSync
            ) {
                inlineLyrics = res.lines
            }
        }
        .sheet(isPresented: $showQueue) {
            UpNextQueueView().preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showNerdStats) {
            NerdStatsSheet().preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showEqualizer) {
            NavigationStack {
                EqualizerView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showEqualizer = false }
                        }
                    }
            }
            .preferredColorScheme(.dark)
        }
    }

    // MARK: - BitChord Full-Bleed Artwork Stage (matches Banner.png center phone)

    private func coverFullStage(song: Song) -> some View {
        GeometryReader { geo in
            let artHeight = geo.size.height * 0.56

            ZStack(alignment: .top) {
                // Full-bleed edge-to-edge album art fading seamlessly into the mesh backdrop
                ArtworkImage(urlString: song.thumbnailUrl, targetPx: ArtworkSize.playerPx, cornerRadius: 0)
                    .frame(width: geo.size.width, height: artHeight)
                    .clipped()
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .white, location: 0.0),
                                .init(color: .white, location: 0.62),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .ignoresSafeArea(edges: .top)

                VStack(spacing: 0) {
                    // Top header over artwork
                    VStack(spacing: 6) {
                        Capsule()
                            .fill(Color.white.opacity(0.48))
                            .frame(width: 38, height: 4)
                            .padding(.top, 10)

                        HStack {
                            Button {
                                dismiss()
                            } label: {
                                Image(systemName: "chevron.down")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundColor(.white.opacity(0.9))
                                    .frame(width: 32, height: 32)
                                    .background(Color.black.opacity(0.28), in: Circle())
                            }

                            Spacer()

                            if let src = song.playbackSource {
                                Text("Playing from \(src)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.white.opacity(0.92))
                                    .shadow(color: .black.opacity(0.6), radius: 6, y: 1)
                                    .lineLimit(1)
                            }

                            Spacer()

                            Color.clear.frame(width: 32, height: 32)
                        }
                        .padding(.horizontal, 18)
                    }

                    Spacer()

                    // Track info + Star / More buttons
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .center, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(song.title)
                                        .font(.system(size: 23, weight: .bold, design: .rounded))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    if song.isExplicit == true {
                                        Text("E")
                                            .font(.system(size: 9, weight: .bold))
                                            .padding(.horizontal, 4)
                                            .padding(.vertical, 1)
                                            .background(Color.white.opacity(0.24), in: RoundedRectangle(cornerRadius: 3))
                                            .foregroundColor(.white)
                                    }
                                }

                                Text(song.artist)
                                    .font(.system(size: 18, weight: .regular))
                                    .foregroundColor(.white.opacity(0.76))
                                    .lineLimit(1)
                            }

                            Spacer()

                            Button {
                                appState.toggleLike(song: song)
                            } label: {
                                let liked = appState.likedVideoIds.contains(song.videoId)
                                Image(systemName: liked ? "star.fill" : "star")
                                    .font(.body.weight(.semibold))
                                    .foregroundColor(liked ? BitChordTheme.accentRed : .white)
                                    .frame(width: 36, height: 36)
                                    .background(Color.white.opacity(0.16), in: Circle())
                            }

                            Menu {
                                moreMenu(song: song)
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.body.weight(.semibold))
                                    .foregroundColor(.white)
                                    .frame(width: 36, height: 36)
                                    .background(Color.white.opacity(0.16), in: Circle())
                            }
                        }

                        // Inline Live Lyric Line (matches BitChord Banner.png!)
                        if let liveLine = currentInlineLyricText {
                            Button {
                                withAnimation(.easeInOut(duration: 0.25)) {
                                    showLyrics = true
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Text(liveLine)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundColor(.white.opacity(0.88))
                                        .lineLimit(1)
                                    Image(systemName: "chevron.right")
                                        .font(.caption2.bold())
                                        .foregroundColor(.white.opacity(0.6))
                                }
                            }
                            .buttonStyle(.plain)
                        }

                        scrubberBar
                        transportControls
                        bottomRow
                    }
                    .padding(.horizontal, 22)
                    .padding(.bottom, 22)
                }
            }
        }
    }

    // MARK: - BitChord Full-Screen Lyrics Stage (matches Banner.png left phone)

    private func lyricsFullStage(song: Song) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                ArtworkImage(urlString: song.thumbnailUrl, targetPx: ArtworkSize.rowPx, cornerRadius: 8)
                    .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        if song.isExplicit == true {
                            Text("E")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Color.white.opacity(0.24), in: RoundedRectangle(cornerRadius: 3))
                                .foregroundColor(.white)
                        }
                        Text(song.title)
                            .font(.subheadline.bold())
                            .foregroundColor(.white)
                            .lineLimit(1)
                    }
                    Text(song.artist)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.7))
                        .lineLimit(1)
                }

                Spacer()

                Button {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        showLyrics = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.bold())
                        .foregroundColor(.white)
                        .frame(width: 32, height: 32)
                        .background(Color.white.opacity(0.16), in: Circle())
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 14)

            SyncedLyricsView(song: song)
                .padding(.horizontal, 22)

            scrubberBar
                .padding(.horizontal, 22)
            transportControls
                .padding(.horizontal, 22)
                .padding(.bottom, 16)
        }
    }

    private var scrubberBar: some View {
        let shownTime = isDraggingScrubber ? dragTime : audio.currentTime
        let total = max(audio.duration, 1)
        let remaining = max(0, total - shownTime)

        return VStack(spacing: 6) {
            Slider(
                value: Binding(
                    get: { shownTime },
                    set: { newVal in
                        isDraggingScrubber = true
                        dragTime = newVal
                    }
                ),
                in: 0...total,
                onEditingChanged: { editing in
                    if !editing {
                        audio.seek(to: dragTime)
                        isDraggingScrubber = false
                    }
                }
            )
            .tint(.white)

            HStack {
                Text(formatTime(shownTime))
                Spacer()
                if audio.isBuffering {
                    Text("Buffering…")
                } else if let err = audio.errorMessage {
                    Text(err).foregroundColor(.red.opacity(0.95)).lineLimit(1)
                }
                Spacer()
                Text("-\(formatTime(remaining))")
            }
            .font(.caption.monospacedDigit())
            .foregroundColor(.white.opacity(0.65))
        }
    }

    private var transportControls: some View {
        HStack(spacing: 42) {
            Button {
                audio.skipPrevious()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundColor(.white)
            }

            Button {
                audio.togglePlayPause()
            } label: {
                Group {
                    if audio.isBuffering {
                        ProgressView().tint(.white).scaleEffect(1.2)
                    } else {
                        Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 42, weight: .bold))
                            .foregroundColor(.white)
                    }
                }
                .frame(width: 60, height: 56)
            }

            Button {
                audio.skipNext()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundColor(.white)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    private var bottomRow: some View {
        HStack {
            Button {
                audio.toggleShuffle()
            } label: {
                Image(systemName: "shuffle")
                    .font(.body.weight(.semibold))
                    .foregroundColor(audio.shuffleEnabled ? BitChordTheme.accentRed : .white.opacity(0.7))
                    .frame(width: 36, height: 36)
            }

            Spacer()

            Button {
                withAnimation(.easeInOut(duration: 0.25)) {
                    showLyrics.toggle()
                }
            } label: {
                Image(systemName: showLyrics ? "quote.bubble.fill" : "quote.bubble")
                    .font(.body.weight(.semibold))
                    .foregroundColor(showLyrics ? BitChordTheme.accentRed : .white.opacity(0.75))
                    .frame(width: 36, height: 36)
            }

            Spacer()

            if let stats = audio.nerdStats {
                Button {
                    showNerdStats = true
                } label: {
                    Text(stats.qualityLabel)
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.14), in: Capsule())
                        .foregroundColor(.white.opacity(0.9))
                }
                Spacer()
            }

            AirPlayButton()
                .frame(width: 36, height: 36)

            Spacer()

            Button {
                showQueue = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.body.weight(.semibold))
                    .foregroundColor(.white.opacity(0.75))
                    .frame(width: 36, height: 36)
            }

            Spacer()

            Button {
                audio.cycleRepeat()
            } label: {
                let icon = audio.repeatMode == .one ? "repeat.1" : "repeat"
                Image(systemName: icon)
                    .font(.body.weight(.semibold))
                    .foregroundColor(audio.repeatMode == .off ? .white.opacity(0.7) : BitChordTheme.accentRed)
                    .frame(width: 36, height: 36)
            }
        }
    }

    @ViewBuilder
    private func moreMenu(song: Song) -> some View {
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

        Button {
            showNerdStats = true
        } label: {
            Label("Stats for Nerds", systemImage: "chart.bar.doc.horizontal")
        }

        Button {
            showEqualizer = true
        } label: {
            Label("Equalizer", systemImage: "slider.vertical.3")
        }

        Menu("Playback Speed (\(String(format: "%.2gx", audio.playbackSpeed)))") {
            ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                Button("\(String(format: "%.2gx", rate))") {
                    audio.playbackSpeed = Float(rate)
                }
            }
        }

        Menu("Sleep Timer") {
            Button("Off") {
                audio.setSleepTimer(minutes: nil)
                audio.stopAfterCurrentTrack = false
            }
            Button("Stop After This Track") {
                audio.setSleepTimer(minutes: nil)
                audio.stopAfterCurrentTrack = true
            }
            ForEach([15, 30, 45, 60], id: \.self) { mins in
                Button("\(mins) minutes") {
                    audio.stopAfterCurrentTrack = false
                    audio.setSleepTimer(minutes: mins)
                }
            }
        }
    }

    private func formatTime(_ t: TimeInterval) -> String {
        guard t.isFinite && t >= 0 else { return "0:00" }
        let total = Int(t)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }
}

private struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = .white.withAlphaComponent(0.85)
        picker.activeTintColor = UIColor(red: 0.98, green: 0.176, blue: 0.282, alpha: 1.0)
        picker.prioritizesVideoDevices = false
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

public struct NerdStatsSheet: View {
    @ObservedObject private var audio = AudioEngine.shared
    @Environment(\.dismiss) private var dismiss

    public init() {}

    public var body: some View {
        NavigationStack {
            List {
                if let s = audio.nerdStats {
                    Section("Decoder & Stream") {
                        row("Video ID", s.videoId)
                        row("Quality Tier", s.qualityLabel)
                        row("Codec", s.codec)
                        row("MIME Type", s.mimeType)
                        if let kbps = s.bitrateKbps { row("Bitrate", "\(kbps) kbps") }
                        if let sr = s.sampleRateHz { row("Sample Rate", "\(sr) Hz") }
                        if let ch = s.channels { row("Channels", "\(ch)") }
                        if let ldb = s.loudnessDb { row("Loudness", String(format: "%.1f dB", ldb)) }
                        row("InnerTube Client", s.clientName)
                        if let host = s.streamHost { row("Stream Host", host) }
                    }
                } else {
                    Text("No active stream telemetry.")
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("Stats for Nerds")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundColor(.secondary)
            Spacer()
            Text(value).font(.body.monospaced())
        }
    }
}
