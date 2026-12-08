import Foundation

public struct QueueSource: Sendable, Equatable {
    public let title: String
    public let type: PlaybackSourceType
    public let id: String?

    public init(title: String, type: PlaybackSourceType, id: String? = nil) {
        self.title = title
        self.type = type
        self.id = id
    }
}

public struct ContextQueueResult: Sendable {
    public let timeline: [Song]
    public let startIndex: Int

    public init(timeline: [Song], startIndex: Int) {
        self.timeline = timeline
        self.startIndex = startIndex
    }
}

public struct JumpOrderPlan: Sendable, Equatable {
    public let isPureSeek: Bool
    public let newOrderIndices: [Int]
    public let newTargetIndex: Int
    public let promoteTargetToContext: Bool

    public init(isPureSeek: Bool, newOrderIndices: [Int], newTargetIndex: Int, promoteTargetToContext: Bool = false) {
        self.isPureSeek = isPureSeek
        self.newOrderIndices = newOrderIndices
        self.newTargetIndex = newTargetIndex
        self.promoteTargetToContext = promoteTargetToContext
    }
}

/// Three-tier queue engine ported from BitChord's `QueueTimeline.kt` & `QueueBuilder.kt`.
public enum QueueTimeline {
    public static let backRestartsAfterSec: TimeInterval = 10.0

    public static func asQueueEntry(_ song: Song, tier: QueueTier, source: QueueSource? = nil) -> Song {
        var copy = song
        copy.queueTier = tier
        if copy.queueEntryId == nil {
            copy.queueEntryId = UUID().uuidString
        }
        if let source = source {
            copy.playbackSource = source.title
            copy.playbackSourceType = source.type
            copy.playbackSourceId = source.id
        }
        return copy
    }

    public static func upcomingUserQueue(in timeline: [Song], currentIndex: Int) -> [Song] {
        guard currentIndex >= 0 && currentIndex + 1 < timeline.count else { return [] }
        return timeline[(currentIndex + 1)...].filter { $0.queueTier == .userQueue }
    }

    /// [Preceding Context] + [Selected Track] + [Preserved USER_QUEUE] + [Following Context].
    public static func buildContextQueue(
        currentTimeline: [Song],
        currentIndex: Int,
        newContextSongs: [Song],
        selectedIndex: Int,
        source: QueueSource
    ) -> ContextQueueResult {
        guard !newContextSongs.isEmpty else {
            return ContextQueueResult(timeline: [], startIndex: 0)
        }
        let preservedUserQueue = upcomingUserQueue(in: currentTimeline, currentIndex: currentIndex)
        let entries = newContextSongs.map { asQueueEntry($0, tier: .context, source: source) }
        let safeIndex = min(max(0, selectedIndex), entries.count - 1)

        let preceding = Array(entries[0..<safeIndex])
        let selected = entries[safeIndex]
        let following = Array(entries[(safeIndex + 1)...])

        let timeline = preceding + [selected] + preservedUserQueue + following
        return ContextQueueResult(timeline: timeline, startIndex: preceding.count)
    }

    /// [Tapped Track] + [Preserved USER_QUEUE].
    public static func buildOneOffQueue(
        currentTimeline: [Song],
        currentIndex: Int,
        tappedSong: Song,
        source: QueueSource
    ) -> [Song] {
        let head = asQueueEntry(tappedSong, tier: .context, source: source)
        return [head] + upcomingUserQueue(in: currentTimeline, currentIndex: currentIndex)
    }

    /// Play Next inserts right after the current track (head of USER_QUEUE).
    public static func insertingPlayNext(
        timeline: [Song],
        currentIndex: Int,
        songs: [Song]
    ) -> [Song] {
        guard !songs.isEmpty else { return timeline }
        var copy = timeline
        let insertAt = min(max(0, currentIndex + 1), copy.count)
        let entries = songs.map { asQueueEntry($0, tier: .userQueue) }
        copy.insert(contentsOf: entries, at: insertAt)
        return copy
    }

    /// Add to Queue inserts at the tail of USER_QUEUE, right before Context/AutoPlay.
    public static func appendingToUserQueue(
        timeline: [Song],
        currentIndex: Int,
        songs: [Song]
    ) -> [Song] {
        guard !songs.isEmpty else { return timeline }
        var copy = timeline
        var insertAt = max(0, currentIndex + 1)
        while insertAt < copy.count && copy[insertAt].queueTier == .userQueue {
            insertAt += 1
        }
        let entries = songs.map { asQueueEntry($0, tier: .userQueue) }
        copy.insert(contentsOf: entries, at: insertAt)
        return copy
    }

    /// Computes Up Next jump behavior (seeking vs pinning skipped user queue vs AutoPlay station pivot).
    public static func computeJumpOrder(
        timeline: [Song],
        currentIndex: Int,
        targetIndex: Int
    ) -> JumpOrderPlan {
        guard timeline.indices.contains(currentIndex),
              timeline.indices.contains(targetIndex),
              targetIndex != currentIndex else {
            return JumpOrderPlan(
                isPureSeek: true,
                newOrderIndices: Array(timeline.indices),
                newTargetIndex: targetIndex
            )
        }

        if targetIndex < currentIndex {
            return JumpOrderPlan(
                isPureSeek: true,
                newOrderIndices: Array(timeline.indices),
                newTargetIndex: targetIndex
            )
        }

        let targetTier = timeline[targetIndex].queueTier
        switch targetTier {
        case .userQueue:
            // Jumping to a later user-queued track drops any skipped user-queued items before it.
            let skippedUserIndices = Set(((currentIndex + 1)..<targetIndex).filter {
                timeline[$0].queueTier == .userQueue
            })
            let remaining = timeline.indices.filter { !skippedUserIndices.contains($0) }
            let newTarget = remaining.firstIndex(of: targetIndex) ?? 0
            return JumpOrderPlan(
                isPureSeek: skippedUserIndices.isEmpty,
                newOrderIndices: remaining,
                newTargetIndex: newTarget
            )

        case .context:
            // Jumping to a context track preserves upcoming user-queued tracks right after the target.
            let skippedUserIndices = ((currentIndex + 1)..<targetIndex).filter {
                timeline[$0].queueTier == .userQueue
            }
            if skippedUserIndices.isEmpty {
                return JumpOrderPlan(
                    isPureSeek: true,
                    newOrderIndices: Array(timeline.indices),
                    newTargetIndex: targetIndex
                )
            }
            let skippedSet = Set(skippedUserIndices)
            var reordered: [Int] = []
            for idx in timeline.indices {
                if skippedSet.contains(idx) { continue }
                reordered.append(idx)
                if idx == targetIndex {
                    reordered.append(contentsOf: skippedUserIndices)
                }
            }
            let newTarget = reordered.firstIndex(of: targetIndex) ?? 0
            return JumpOrderPlan(
                isPureSeek: false,
                newOrderIndices: reordered,
                newTargetIndex: newTarget
            )

        case .autoplay:
            // Station pivot: promote target AutoPlay item to CONTEXT and keep preserved user queue after it.
            let skippedUserIndices = ((currentIndex + 1)..<targetIndex).filter {
                timeline[$0].queueTier == .userQueue
            }
            let skippedSet = Set(skippedUserIndices)
            var reordered: [Int] = []
            for idx in timeline.indices {
                if skippedSet.contains(idx) { continue }
                reordered.append(idx)
                if idx == targetIndex {
                    reordered.append(contentsOf: skippedUserIndices)
                }
            }
            let newTarget = reordered.firstIndex(of: targetIndex) ?? 0
            return JumpOrderPlan(
                isPureSeek: false,
                newOrderIndices: reordered,
                newTargetIndex: newTarget,
                promoteTargetToContext: true
            )
        }
    }

    /// Shuffles upcoming CONTEXT and AUTOPLAY items within their own sections, leaving USER_QUEUE untouched.
    public static func shuffled(timeline: [Song], currentIndex: Int) -> [Song] {
        guard timeline.indices.contains(currentIndex) else { return timeline }
        let pastAndCurrent = Array(timeline[0...currentIndex])
        let upcoming = Array(timeline[(currentIndex + 1)...])
        let user = upcoming.filter { $0.queueTier == .userQueue }
        let context = upcoming.filter { $0.queueTier == .context }.shuffled()
        let autoplay = upcoming.filter { $0.queueTier == .autoplay }.shuffled()
        return pastAndCurrent + user + context + autoplay
    }

    /// Clears only upcoming USER_QUEUE tracks.
    public static func clearingUpcomingUserQueue(timeline: [Song], currentIndex: Int) -> [Song] {
        guard timeline.indices.contains(currentIndex) else { return timeline }
        var result: [Song] = Array(timeline[0...currentIndex])
        if currentIndex + 1 < timeline.count {
            let kept = timeline[(currentIndex + 1)...].filter { $0.queueTier != .userQueue }
            result.append(contentsOf: kept)
        }
        return result
    }

    /// Index where the AutoPlay section begins after `currentIndex`, or nil if none.
    public static func autoplaySectionStart(in timeline: [Song], currentIndex: Int) -> Int? {
        guard currentIndex + 1 < timeline.count else { return nil }
        return ((currentIndex + 1)..<timeline.count).first { timeline[$0].queueTier == .autoplay }
    }

    /// Equal-power crossfade gain curve (from BitChord's `equalPowerFade.ts`).
    public static func equalPowerGains(progress: Double) -> (outgoing: Float, incoming: Float) {
        let clamped = min(max(progress, 0.0), 1.0)
        let angle = clamped * (.pi / 2.0)
        return (Float(cos(angle)), Float(sin(angle)))
    }
}
