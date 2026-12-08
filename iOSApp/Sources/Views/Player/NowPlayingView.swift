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

    public init() {}

    public var body: some View {
        ZStack {
            ArtworkMeshBackdrop(
                artworkUrl: audio.currentSong?.thumbnailUrl,
                isPlaying: audio.isPlaying,
                reduceMotion: appState.reduceMotion
            )

            if let song = audio.currentSong {
                VStack(spacing: 0) {
                    topBar(song: song)

                    if showLyrics {
                        SyncedLyricsView(song: song)
                            .transition(.opacity)
                    } else {
                        artworkStage(song: song)
                            .transition(.opacity)
                    }

                    Spacer(minLength: 10)

                    trackHeader(song: song)
                    scrubberBar
                    transportControls
                    bottomBar(song: song)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
            } else {
                Text("Nothing Playing")
                    .foregroundColor(.white.opacity(0.7))
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showQueue) {
            UpNextQueueView()
        }
        .sheet(isPresented: $showNerdStats) {
            NerdStatsSheet()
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
        }
    }

    private func topBar(song: Song) -> some View {
        VStack(spacing: 10) {
            Capsule()
                .fill(Color.white.opacity(0.35))
                .frame(width: 38, height: 5)
                .padding(.top, 10)

            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.body.weight(.semibold))
                        .foregroundColor(.white.opacity(0.85))
                        .frame(width: 36, height: 36)
                        .background(Color.white.opacity(0.12), in: Circle())
                }

                Spacer()

                if let src = song.playbackSource {
                    VStack(spacing: 1) {
                        Text("PLAYING FROM")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.white.opacity(0.55))
                        Text(src)
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.white.opacity(0.9))
                            .lineLimit(1)
                    }
                }

                Spacer()

                Menu {
                    moreMenu(song: song)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .foregroundColor(.white.opacity(0.85))
                        .frame(width: 36, height: 36)
                        .background(Color.white.opacity(0.12), in: Circle())
                }
            }
        }
        .padding(.bottom, 8)
    }

    private func artworkStage(song: Song) -> some View {
        VStack {
            Spacer(minLength: 8)
            ArtworkImage(urlString: song.thumbnailUrl, targetPx: ArtworkSize.playerPx, cornerRadius: 18)
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: 340, maxHeight: 340)
                .scaleEffect(audio.isPlaying ? 1.0 : 0.88)
                .shadow(color: .black.opacity(audio.isPlaying ? 0.52 : 0.25), radius: audio.isPlaying ? 28 : 12, y: audio.isPlaying ? 16 : 6)
                .animation(.spring(response: 0.45, dampingFraction: 0.78), value: audio.isPlaying)
            Spacer(minLength: 8)
        }
    }

    private func trackHeader(song: Song) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(song.title)
                        .font(.title3.bold())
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
                    .font(.body)
                    .foregroundColor(.white.opacity(0.75))
                    .lineLimit(1)
            }

            Spacer()

            if let stats = audio.nerdStats {
                Button {
                    showNerdStats = true
                } label: {
                    HStack(spacing: 4) {
                        if stats.isLossless {
                            Image(systemName: "waveform.path.ecg")
                                .font(.caption2)
                        }
                        Text(stats.qualityLabel)
                            .font(.system(size: 10, weight: .bold))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.16), in: Capsule())
                    .foregroundColor(.white)
                }
            }

            Button {
                appState.toggleLike(song: song)
            } label: {
                let liked = appState.likedVideoIds.contains(song.videoId)
                Image(systemName: liked ? "heart.fill" : "heart")
                    .font(.title3)
                    .foregroundColor(liked ? BitChordTheme.accentRed : .white.opacity(0.85))
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.12), in: Circle())
            }
        }
        .padding(.bottom, 12)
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
                    Text(err).foregroundColor(.red.opacity(0.9)).lineLimit(1)
                }
                Spacer()
                Text("-\(formatTime(remaining))")
            }
            .font(.caption.monospacedDigit())
            .foregroundColor(.white.opacity(0.65))
        }
        .padding(.bottom, 16)
    }

    private var transportControls: some View {
        HStack(spacing: 28) {
            Button {
                audio.toggleShuffle()
            } label: {
                Image(systemName: "shuffle")
                    .font(.title3)
                    .foregroundColor(audio.shuffleEnabled ? BitChordTheme.accentRed : .white.opacity(0.75))
            }

            Button {
                audio.skipPrevious()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.title)
                    .foregroundColor(.white)
            }

            Button {
                audio.togglePlayPause()
            } label: {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.18))
                        .frame(width: 68, height: 68)
                    if audio.isBuffering {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundColor(.white)
                            .offset(x: audio.isPlaying ? 0 : 2)
                    }
                }
            }

            Button {
                audio.skipNext()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.title)
                    .foregroundColor(.white)
            }

            Button {
                audio.cycleRepeat()
            } label: {
                let icon = audio.repeatMode == .one ? "repeat.1" : "repeat"
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundColor(audio.repeatMode == .off ? .white.opacity(0.75) : BitChordTheme.accentRed)
            }
        }
        .padding(.bottom, 22)
    }

    private func bottomBar(song: Song) -> some View {
        HStack {
            Button {
                withAnimation(.easeInOut(duration: 0.25)) {
                    showLyrics.toggle()
                }
            } label: {
                Image(systemName: showLyrics ? "quote.bubble.fill" : "quote.bubble")
                    .font(.title3)
                    .foregroundColor(showLyrics ? BitChordTheme.accentRed : .white.opacity(0.8))
                    .frame(width: 44, height: 44)
                    .background(showLyrics ? Color.white.opacity(0.18) : Color.clear, in: Circle())
            }

            Spacer()

            AirPlayButton()
                .frame(width: 44, height: 44)

            Spacer()

            Button {
                showQueue = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.title3)
                    .foregroundColor(.white.opacity(0.8))
                    .frame(width: 44, height: 44)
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
