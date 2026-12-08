import SwiftUI
import BitChordCore

public struct UpNextQueueView: View {
    @ObservedObject private var audio = AudioEngine.shared
    @ObservedObject private var appState = AppState.shared
    @Environment(\.dismiss) private var dismiss

    public init() {}

    private var autoplayStart: Int? {
        QueueTimeline.autoplaySectionStart(in: audio.queue, currentIndex: audio.currentIndex)
    }

    public var body: some View {
        NavigationStack {
            List {
                if let current = audio.currentSong {
                    Section("Now Playing") {
                        queueRow(song: current, index: audio.currentIndex, isCurrent: true)
                    }
                }

                if audio.currentIndex + 1 < audio.queue.count {
                    Section {
                        ForEach((audio.currentIndex + 1)..<audio.queue.count, id: \.self) { idx in
                            let song = audio.queue[idx]
                            VStack(alignment: .leading, spacing: 4) {
                                if idx == autoplayStart {
                                    HStack(spacing: 6) {
                                        Image(systemName: "infinity")
                                            .foregroundColor(BitChordTheme.accentRed)
                                        Text("AutoPlay")
                                            .font(.caption.bold())
                                            .foregroundColor(.secondary)
                                    }
                                    .padding(.top, 6)
                                }
                                queueRow(song: song, index: idx, isCurrent: false)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    audio.removeQueueItem(at: idx)
                                } label: {
                                    Label("Remove", systemImage: "trash")
                                }
                            }
                        }
                        .onMove { src, dst in
                            let offsetSrc = IndexSet(src.map { $0 + audio.currentIndex + 1 })
                            audio.moveQueueItem(from: offsetSrc, to: dst + audio.currentIndex + 1)
                        }
                    } header: {
                        HStack {
                            Text("Up Next")
                            Spacer()
                            if !QueueTimeline.upcomingUserQueue(in: audio.queue, currentIndex: audio.currentIndex).isEmpty {
                                Button("Clear Queued") {
                                    audio.clearUpcomingUserQueue()
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundColor(BitChordTheme.accentRed)
                            }
                        }
                    }
                }

                Section("Playback Options") {
                    Toggle(isOn: $audio.autoPlayEnabled) {
                        Label("AutoPlay (∞)", systemImage: "infinity")
                    }
                    .tint(BitChordTheme.accentRed)

                    Picker("Crossfade", selection: $appState.crossfadeSeconds) {
                        Text("Off").tag(0.0)
                        Text("3s").tag(3.0)
                        Text("6s").tag(6.0)
                        Text("9s").tag(9.0)
                        Text("12s").tag(12.0)
                    }
                }
            }
            .navigationTitle("Up Next")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    EditButton()
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func queueRow(song: Song, index: Int, isCurrent: Bool) -> some View {
        Button {
            if !isCurrent {
                audio.jumpToQueueIndex(index)
            }
        } label: {
            HStack(spacing: 12) {
                ArtworkImage(urlString: song.thumbnailUrl, targetPx: ArtworkSize.rowPx, cornerRadius: 8)
                    .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title)
                        .font(.body.weight(isCurrent ? .bold : .medium))
                        .foregroundColor(isCurrent ? BitChordTheme.accentRed : .primary)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        if song.queueTier == .userQueue {
                            Text("QUEUED")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(BitChordTheme.accentRed.opacity(0.18), in: Capsule())
                                .foregroundColor(BitChordTheme.accentRed)
                        }
                        Text(song.artist)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if let dur = song.durationText {
                    Text(dur)
                        .font(.caption.monospacedDigit())
                        .foregroundColor(.secondary)
                }
            }
        }
        .buttonStyle(.plain)
    }
}
