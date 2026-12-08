import Foundation
import AVFoundation
import MediaPlayer
import Combine
import BitChordCore
#if canImport(UIKit)
import UIKit
#endif

@MainActor
public final class AudioEngine: ObservableObject {
    public static let shared = AudioEngine()

    @Published public private(set) var queue: [Song] = []
    @Published public private(set) var currentIndex: Int = -1
    @Published public private(set) var isPlaying: Bool = false
    @Published public private(set) var isBuffering: Bool = false
    @Published public private(set) var currentTime: TimeInterval = 0
    @Published public private(set) var duration: TimeInterval = 0
    @Published public private(set) var errorMessage: String?
    @Published public private(set) var nerdStats: NerdStatsSnapshot?

    @Published public var shuffleEnabled: Bool = false
    @Published public var repeatMode: RepeatMode = .off
    @Published public var autoPlayEnabled: Bool = true
    @Published public var crossfadeSeconds: Double = 0
    @Published public var playbackSpeed: Float = 1.0 {
        didSet {
            if isPlaying {
                activePlayer.rate = playbackSpeed
            }
            updateNowPlayingInfo()
        }
    }
    @Published public var sleepTimerRemaining: TimeInterval?
    @Published public var stopAfterCurrentTrack: Bool = false

    public var currentSong: Song? {
        guard queue.indices.contains(currentIndex) else { return nil }
        return queue[currentIndex]
    }

    private var unshuffledQueue: [Song]?
    private var deckA = AVPlayer()
    private var deckB = AVPlayer()
    private var usingDeckA = true
    private var activePlayer: AVPlayer { usingDeckA ? deckA : deckB }
    private var standbyPlayer: AVPlayer { usingDeckA ? deckB : deckA }

    private var timeObserver: Any?
    private weak var observedPlayer: AVPlayer?
    private var statusObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var sleepTimerTask: Task<Void, Never>?
    private var loadTask: Task<Void, Never>?
    private var crossfadeTask: Task<Void, Never>?
    private var isCrossfading = false
    private var crossfadedNextIndex: Int?
    private var requestedAutoPlaySeeds = Set<String>()
    private var activeClientName: String?
    private var retriedTrackIds = Set<String>()
    private var maxKbpsProvider: () -> Int = { Int.max }

    private init() {
        configureAudioSession()
        configureRemoteCommands()
    }

    public func setMaxKbpsProvider(_ provider: @escaping () -> Int) {
        self.maxKbpsProvider = provider
    }

    private func configureAudioSession() {
        #if os(iOS)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {
            self.errorMessage = "Audio session error: \(error.localizedDescription)"
        }
        #endif
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.play() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skipNext() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skipPrevious() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let pos = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: pos.positionTime) }
            return .success
        }
    }

    // MARK: - Queue Control

    public func playSong(_ song: Song, source: QueueSource) {
        let newQueue = QueueTimeline.buildOneOffQueue(
            currentTimeline: queue,
            currentIndex: currentIndex,
            tappedSong: song,
            source: source
        )
        setQueue(newQueue, startIndex: 0)
    }

    public func playContext(_ songs: [Song], startAt index: Int, source: QueueSource) {
        let built = QueueTimeline.buildContextQueue(
            currentTimeline: queue,
            currentIndex: currentIndex,
            newContextSongs: songs,
            selectedIndex: index,
            source: source
        )
        guard !built.timeline.isEmpty else { return }
        if shuffleEnabled {
            let selected = built.timeline[built.startIndex]
            let rest = built.timeline.enumerated().filter { $0.offset != built.startIndex }.map { $0.element }.shuffled()
            unshuffledQueue = built.timeline
            setQueue([selected] + rest, startIndex: 0)
        } else {
            unshuffledQueue = nil
            setQueue(built.timeline, startIndex: built.startIndex)
        }
    }

    public func playNext(_ song: Song) {
        if queue.isEmpty {
            playSong(song, source: QueueSource(title: "Queue", type: .queue))
            return
        }
        queue = QueueTimeline.insertingPlayNext(timeline: queue, currentIndex: currentIndex, songs: [song])
    }

    public func addToQueue(_ song: Song) {
        if queue.isEmpty {
            playSong(song, source: QueueSource(title: "Queue", type: .queue))
            return
        }
        queue = QueueTimeline.appendingToUserQueue(timeline: queue, currentIndex: currentIndex, songs: [song])
    }

    public func clearUpcomingUserQueue() {
        queue = QueueTimeline.clearingUpcomingUserQueue(timeline: queue, currentIndex: currentIndex)
    }

    public func removeQueueItem(at index: Int) {
        guard queue.indices.contains(index), index != currentIndex else { return }
        queue.remove(at: index)
        if index < currentIndex {
            currentIndex -= 1
        }
    }

    public func moveQueueItem(from source: IndexSet, to destination: Int) {
        var copy = queue
        let movingCurrent = currentSong?.queueEntryId
        copy.move(fromOffsets: source, toOffset: destination)
        queue = copy
        if let curId = movingCurrent, let newIdx = queue.firstIndex(where: { $0.queueEntryId == curId }) {
            currentIndex = newIdx
        }
    }

    public func jumpToQueueIndex(_ index: Int) {
        guard queue.indices.contains(index) else { return }
        let plan = QueueTimeline.computeJumpOrder(timeline: queue, currentIndex: currentIndex, targetIndex: index)
        if !plan.isPureSeek {
            var reordered = plan.newOrderIndices.map { queue[$0] }
            if plan.promoteTargetToContext && reordered.indices.contains(plan.newTargetIndex) {
                reordered[plan.newTargetIndex].queueTier = .context
            }
            queue = reordered
        }
        currentIndex = plan.newTargetIndex
        loadCurrentTrack()
    }

    public func toggleShuffle() {
        shuffleEnabled.toggle()
        if shuffleEnabled {
            unshuffledQueue = queue
            queue = QueueTimeline.shuffled(timeline: queue, currentIndex: currentIndex)
        } else if let original = unshuffledQueue, let current = currentSong {
            queue = original
            if let restoredIdx = original.firstIndex(where: { $0.queueEntryId == current.queueEntryId }) {
                currentIndex = restoredIdx
            }
            unshuffledQueue = nil
        }
    }

    public func cycleRepeat() {
        repeatMode = repeatMode.next
    }

    private func setQueue(_ newQueue: [Song], startIndex: Int) {
        queue = newQueue
        currentIndex = startIndex
        loadCurrentTrack()
        extendAutoPlayIfNeeded()
    }

    // MARK: - Transport

    public func togglePlayPause() {
        if isPlaying { pause() } else { play() }
    }

    public func play() {
        guard currentSong != nil else { return }
        activePlayer.play()
        activePlayer.rate = playbackSpeed
        isPlaying = true
        updateNowPlayingInfo()
    }

    public func pause() {
        cancelCrossfade()
        activePlayer.pause()
        isPlaying = false
        updateNowPlayingInfo()
    }

    public func seek(to seconds: TimeInterval) {
        cancelCrossfade()
        let cm = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        activePlayer.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                self?.currentTime = seconds
                self?.updateNowPlayingInfo()
            }
        }
    }

    public func skipNext() {
        cancelCrossfade()
        if stopAfterCurrentTrack {
            stopAfterCurrentTrack = false
            pause()
            return
        }
        if currentIndex + 1 < queue.count {
            currentIndex += 1
            loadCurrentTrack()
            extendAutoPlayIfNeeded()
        } else if repeatMode == .all, !queue.isEmpty {
            currentIndex = 0
            loadCurrentTrack()
        } else {
            pause()
        }
    }

    public func skipPrevious() {
        cancelCrossfade()
        if currentTime > QueueTimeline.backRestartsAfterSec {
            seek(to: 0)
            return
        }
        if currentIndex > 0 {
            currentIndex -= 1
            loadCurrentTrack()
        } else {
            seek(to: 0)
        }
    }

    // MARK: - Sleep Timer

    public func setSleepTimer(minutes: Int?) {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        guard let minutes = minutes, minutes > 0 else {
            sleepTimerRemaining = nil
            return
        }
        var remaining = TimeInterval(minutes * 60)
        sleepTimerRemaining = remaining
        sleepTimerTask = Task {
            while remaining > 0 && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
                remaining -= 1
                self.sleepTimerRemaining = remaining
            }
            if !Task.isCancelled {
                self.sleepTimerRemaining = nil
                self.pause()
            }
        }
    }

    // MARK: - Playback Loading & Crossfade

    private func loadCurrentTrack() {
        loadTask?.cancel()
        cancelCrossfade()
        crossfadedNextIndex = nil
        errorMessage = nil
        nerdStats = nil
        currentTime = 0
        duration = 0

        guard let song = currentSong else { return }
        isBuffering = true

        loadTask = Task {
            do {
                let item: AVPlayerItem
                if let localFile = DownloadManager.shared.localFileURL(for: song.videoId) {
                    let asset = AVURLAsset(url: localFile)
                    item = AVPlayerItem(asset: asset)
                    self.nerdStats = NerdStatsSnapshot(
                        videoId: song.videoId,
                        codec: "M4A / Offline",
                        mimeType: "audio/mp4",
                        bitrateKbps: 256,
                        sampleRateHz: 44100,
                        channels: 2,
                        bitDepth: 16,
                        clientName: "LOCAL",
                        loudnessDb: nil,
                        container: "MP4",
                        streamHost: "Device Storage"
                    )
                } else {
                    let resolved = try await StreamResolver.shared.resolve(
                        videoId: song.videoId,
                        maxKbps: maxKbpsProvider()
                    )
                    if Task.isCancelled { return }
                    self.activeClientName = resolved.clientName
                    let asset: AVURLAsset
                    if resolved.headers.isEmpty {
                        asset = AVURLAsset(url: resolved.url)
                    } else {
                        asset = AVURLAsset(
                            url: resolved.url,
                            options: ["AVURLAssetHTTPHeaderFieldsKey": resolved.headers]
                        )
                    }
                    item = AVPlayerItem(asset: asset)
                    self.nerdStats = NerdStatsSnapshot(
                        videoId: song.videoId,
                        codec: resolved.codec,
                        mimeType: resolved.mimeType,
                        bitrateKbps: resolved.bitrateKbps,
                        sampleRateHz: resolved.sampleRateHz,
                        channels: resolved.channels,
                        bitDepth: nil,
                        clientName: resolved.clientName,
                        loudnessDb: resolved.loudnessDb,
                        container: resolved.mimeType.contains("mp4") ? "MP4" : "WebM",
                        streamHost: resolved.url.host
                    )
                    if let dur = resolved.durationSeconds {
                        self.duration = dur
                    }
                }

                if Task.isCancelled { return }
                standbyPlayer.pause()
                activePlayer.replaceCurrentItem(with: item)
                activePlayer.volume = 1.0
                attachObservers(to: activePlayer, item: item)
                activePlayer.play()
                activePlayer.rate = playbackSpeed
                isPlaying = true
                isBuffering = false
                updateNowPlayingInfo()
            } catch {
                if Task.isCancelled { return }
                isBuffering = false
                isPlaying = false
                errorMessage = error.localizedDescription
            }
        }
    }

    private func attachObservers(to player: AVPlayer, item: AVPlayerItem) {
        if let prevObs = timeObserver, let prevPlayer = observedPlayer {
            prevPlayer.removeTimeObserver(prevObs)
        }
        statusObservation?.invalidate()
        statusObservation = nil
        if let endObs = endObserver {
            NotificationCenter.default.removeObserver(endObs)
        }

        statusObservation = item.observe(\.status, options: [.new]) { [weak self] playerItem, _ in
            Task { @MainActor in
                guard let self = self else { return }
                if playerItem.status == .readyToPlay {
                    self.isBuffering = false
                } else if playerItem.status == .failed {
                    self.isBuffering = false
                    self.isPlaying = false
                    let errText = playerItem.error?.localizedDescription ?? "Stream playback failed"
                    if let song = self.currentSong,
                       let client = self.activeClientName,
                       !self.retriedTrackIds.contains(song.videoId) {
                        self.retriedTrackIds.insert(song.videoId)
                        await StreamResolver.shared.excludeClient(client, for: song.videoId)
                        self.loadCurrentTrack()
                    } else {
                        self.errorMessage = errText
                    }
                }
            }
        }

        observedPlayer = player
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self = self else { return }
                let sec = time.seconds
                if sec.isFinite {
                    self.currentTime = sec
                }
                if let itemDur = player.currentItem?.duration.seconds, itemDur.isFinite && itemDur > 0 {
                    self.duration = itemDur
                }
                self.checkCrossfadeTrigger()
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                if self.repeatMode == .one {
                    self.seek(to: 0)
                    self.play()
                } else {
                    self.skipNext()
                }
            }
        }
    }

    private func checkCrossfadeTrigger() {
        guard crossfadeSeconds > 0.5,
              repeatMode != .one,
              !stopAfterCurrentTrack,
              !isCrossfading,
              isPlaying,
              duration > crossfadeSeconds + 3,
              currentIndex + 1 < queue.count,
              crossfadedNextIndex != currentIndex + 1 else {
            return
        }
        let remaining = duration - currentTime
        if remaining <= crossfadeSeconds && remaining > 0.5 {
            startCrossfade(to: currentIndex + 1, duration: remaining)
        }
    }

    private func startCrossfade(to nextIdx: Int, duration fadeDuration: TimeInterval) {
        let nextSong = queue[nextIdx]
        isCrossfading = true
        crossfadedNextIndex = nextIdx

        crossfadeTask = Task {
            do {
                let item: AVPlayerItem
                if let local = DownloadManager.shared.localFileURL(for: nextSong.videoId) {
                    item = AVPlayerItem(asset: AVURLAsset(url: local))
                } else {
                    let resolved = try await StreamResolver.shared.resolve(
                        videoId: nextSong.videoId,
                        maxKbps: maxKbpsProvider()
                    )
                    let asset = AVURLAsset(url: resolved.url, options: ["AVURLAssetHTTPHeaderFieldsKey": resolved.headers])
                    item = AVPlayerItem(asset: asset)
                }
                if Task.isCancelled { return }

                let outgoing = activePlayer
                let incoming = standbyPlayer
                incoming.replaceCurrentItem(with: item)
                incoming.volume = 0
                incoming.play()
                incoming.rate = playbackSpeed

                let steps = max(10, Int(fadeDuration * 20))
                let stepNs = UInt64((fadeDuration / Double(steps)) * 1_000_000_000)
                for step in 1...steps {
                    if Task.isCancelled { return }
                    let progress = Double(step) / Double(steps)
                    let gains = QueueTimeline.equalPowerGains(progress: progress)
                    outgoing.volume = gains.outgoing
                    incoming.volume = gains.incoming
                    try? await Task.sleep(nanoseconds: stepNs)
                }
                if Task.isCancelled { return }

                outgoing.pause()
                outgoing.replaceCurrentItem(with: nil)
                usingDeckA.toggle()
                currentIndex = nextIdx
                isCrossfading = false
                attachObservers(to: activePlayer, item: item)
                updateNowPlayingInfo()
                extendAutoPlayIfNeeded()
            } catch {
                isCrossfading = false
            }
        }
    }

    private func cancelCrossfade() {
        crossfadeTask?.cancel()
        crossfadeTask = nil
        if isCrossfading {
            standbyPlayer.pause()
            standbyPlayer.replaceCurrentItem(with: nil)
            activePlayer.volume = 1.0
            isCrossfading = false
        }
    }

    private func extendAutoPlayIfNeeded() {
        guard autoPlayEnabled,
              repeatMode == .off,
              let lastSong = queue.last,
              (queue.count - 1 - currentIndex) < 3,
              !requestedAutoPlaySeeds.contains(lastSong.videoId) else {
            return
        }
        requestedAutoPlaySeeds.insert(lastSong.videoId)
        Task {
            guard let candidates = try? await YtMusicRepository.shared.radioQueue(seedVideoId: lastSong.videoId) else {
                return
            }
            let existingIds = Set(self.queue.map { $0.videoId })
            let filtered = candidates
                .filter { !existingIds.contains($0.videoId) }
                .prefix(10)
                .map { QueueTimeline.asQueueEntry($0, tier: .autoplay) }
            self.queue.append(contentsOf: filtered)
        }
    }

    // MARK: - Lock Screen & Control Center

    private func updateNowPlayingInfo() {
        guard let song = currentSong else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.artist,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(playbackSpeed) : 0.0
        ]
        if let album = song.albumName {
            info[MPMediaItemPropertyAlbumTitle] = album
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info

        #if os(iOS)
        if let artUrlStr = song.artwork(px: ArtworkSize.notificationPx),
           let url = URL(string: artUrlStr) {
            Task.detached {
                guard let (data, _) = try? await URLSession.shared.data(from: url),
                      let image = UIImage(data: data) else { return }
                let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                await MainActor.run {
                    var updated = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
                    updated[MPMediaItemPropertyArtwork] = artwork
                    MPNowPlayingInfoCenter.default().nowPlayingInfo = updated
                }
            }
        }
        #endif
    }
}
