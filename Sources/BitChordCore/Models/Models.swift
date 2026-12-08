import Foundation

// MARK: - Queue & Playback Models

/// Tier of an item in the playback queue.
public enum QueueTier: String, Codable, Sendable, Equatable {
    /// Explicitly queued by user ("Play Next", "Add to Queue", or preserved user queue).
    case userQueue = "USER_QUEUE"
    /// Part of the active Album, Playlist, or Artist collection context.
    case context = "CONTEXT"
    /// Dynamically generated radio recommendations appended when context/user queue ends.
    case autoplay = "AUTOPLAY"
}

public enum RepeatMode: String, Codable, CaseIterable, Sendable {
    case off
    case all
    case one

    public var next: RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }
}

public enum PlaybackSourceType: String, Codable, Sendable {
    case home = "HOME"
    case search = "SEARCH"
    case history = "HISTORY"
    case replay = "REPLAY"
    case explore = "EXPLORE"
    case browse = "BROWSE"
    case sharedLink = "SHARED_LINK"
    case queue = "QUEUE"
}

public struct ArtistRef: Codable, Hashable, Sendable {
    public let name: String
    public let browseId: String?

    public init(name: String, browseId: String? = nil) {
        self.name = name
        self.browseId = browseId
    }
}

/// A playable YouTube Music or local/downloaded track.
public struct Song: Codable, Hashable, Identifiable, Sendable {
    public let videoId: String
    public let title: String
    public let artist: String
    public let thumbnailUrl: String?
    public let durationText: String?
    public let artistId: String?
    public let artists: [ArtistRef]
    public let albumId: String?
    public let albumName: String?
    public let isVideo: Bool
    public let isVideoOrigin: Bool
    public let setVideoId: String?
    public var queueTier: QueueTier
    public var queueEntryId: String?
    public var radioName: String?
    public var localPath: String?
    public var downloadFormat: String?
    public let trackNumber: Int?
    public let sourceQuality: String?
    public let sourceHiRes: Bool
    public let isExplicit: Bool?
    public var playbackSource: String?
    public var playbackSourceType: PlaybackSourceType?
    public var playbackSourceId: String?
    public let feedbackToken: String?

    public var id: String {
        queueEntryId ?? videoId
    }

    public var fromAutoplay: Bool {
        queueTier == .autoplay
    }

    public init(
        videoId: String,
        title: String,
        artist: String,
        thumbnailUrl: String? = nil,
        durationText: String? = nil,
        artistId: String? = nil,
        artists: [ArtistRef] = [],
        albumId: String? = nil,
        albumName: String? = nil,
        isVideo: Bool = false,
        isVideoOrigin: Bool? = nil,
        setVideoId: String? = nil,
        queueTier: QueueTier = .context,
        queueEntryId: String? = nil,
        radioName: String? = nil,
        localPath: String? = nil,
        downloadFormat: String? = nil,
        trackNumber: Int? = nil,
        sourceQuality: String? = nil,
        sourceHiRes: Bool = false,
        isExplicit: Bool? = nil,
        playbackSource: String? = nil,
        playbackSourceType: PlaybackSourceType? = nil,
        playbackSourceId: String? = nil,
        feedbackToken: String? = nil
    ) {
        self.videoId = videoId
        self.title = title
        self.artist = artist
        self.thumbnailUrl = thumbnailUrl
        self.durationText = durationText
        self.artistId = artistId
        self.artists = artists
        self.albumId = albumId
        self.albumName = albumName
        self.isVideo = isVideo
        self.isVideoOrigin = isVideoOrigin ?? isVideo
        self.setVideoId = setVideoId
        self.queueTier = queueTier
        self.queueEntryId = queueEntryId
        self.radioName = radioName
        self.localPath = localPath
        self.downloadFormat = downloadFormat
        self.trackNumber = trackNumber
        self.sourceQuality = sourceQuality
        self.sourceHiRes = sourceHiRes
        self.isExplicit = isExplicit
        self.playbackSource = playbackSource
        self.playbackSourceType = playbackSourceType
        self.playbackSourceId = playbackSourceId
        self.feedbackToken = feedbackToken
    }

    public var durationMillis: Int64 {
        ArtworkURL.durationMillis(durationText)
    }

    public func artwork(px: Int) -> String? {
        ArtworkURL.sized(thumbnailUrl, px: px)
    }

    public func isSameTrack(as other: Song?) -> Bool {
        guard let other = other else { return false }
        return title == other.title && artist == other.artist
    }
}

// MARK: - Artwork URL Sizing Ladder (matches BitChord Models.kt)

public enum ArtworkSize {
    public static let rowPx = 160
    public static let cardPx = 480
    public static let headerPx = 720
    public static let notificationPx = 544
    public static let playerPx = 1200
}

public enum ArtworkURL {
    private static let sizeHintPattern = try! NSRegularExpression(pattern: #"w\d+-h\d+"#)
    private static let paramSizePattern = try! NSRegularExpression(pattern: #"=s\d+"#)
    private static let ytThumbPattern = try! NSRegularExpression(
        pattern: #"/(default|mqdefault|hqdefault|sddefault|hq720|maxresdefault)\.([a-zA-Z0-9]+)"#
    )
    private static let upgradedRenditions: Set<String> = ["sddefault", "hq720", "maxresdefault"]

    public static func sized(_ url: String?, px: Int) -> String? {
        guard let url = url, !url.isEmpty else { return nil }
        let range = NSRange(url.startIndex..<url.endIndex, in: url)
        let sized = sizeHintPattern.stringByReplacingMatches(
            in: url,
            range: range,
            withTemplate: "w\(px)-h\(px)"
        )
        if isGoogleImageHost(url) {
            let r = NSRange(sized.startIndex..<sized.endIndex, in: sized)
            return paramSizePattern.stringByReplacingMatches(in: sized, range: r, withTemplate: "=s\(px)")
        } else if isYouTubeThumbnailHost(url) {
            return upgradeYouTubeThumbnail(sized, px: px)
        }
        return sized
    }

    public static func youtubeFallback(_ url: String) -> String? {
        guard isYouTubeThumbnailHost(url) else { return nil }
        let nsRange = NSRange(url.startIndex..<url.endIndex, in: url)
        guard let match = ytThumbPattern.firstMatch(in: url, range: nsRange),
              let renditionRange = Range(match.range(at: 1), in: url),
              let extRange = Range(match.range(at: 2), in: url),
              let fullRange = Range(match.range, in: url) else {
            return nil
        }
        let current = String(url[renditionRange])
        guard upgradedRenditions.contains(current) else { return nil }
        let ext = String(url[extRange])
        let replaced = url.replacingCharacters(in: fullRange, with: "/hqdefault.\(ext)")
        return replaced.split(separator: "?", maxSplits: 1).first.map(String.init) ?? replaced
    }

    private static func upgradeYouTubeThumbnail(_ url: String, px: Int) -> String {
        let nsRange = NSRange(url.startIndex..<url.endIndex, in: url)
        guard let match = ytThumbPattern.firstMatch(in: url, range: nsRange),
              let renditionRange = Range(match.range(at: 1), in: url),
              let extRange = Range(match.range(at: 2), in: url),
              let fullRange = Range(match.range, in: url) else {
            return url
        }
        let current = String(url[renditionRange])
        let target: String
        if px >= 480 {
            target = "maxresdefault"
        } else if px >= 240 {
            target = "sddefault"
        } else if upgradedRenditions.contains(current) {
            target = "hqdefault"
        } else {
            return url
        }
        if target == current { return url }
        let ext = String(url[extRange])
        let replaced = url.replacingCharacters(in: fullRange, with: "/\(target).\(ext)")
        return replaced.split(separator: "?", maxSplits: 1).first.map(String.init) ?? replaced
    }

    private static func hostOf(_ url: String) -> String {
        guard let parsed = URL(string: url), let host = parsed.host?.lowercased() else {
            return ""
        }
        return host
    }

    private static func isGoogleImageHost(_ url: String) -> Bool {
        let host = hostOf(url)
        return host == "ggpht.com" || host.hasSuffix(".ggpht.com")
            || host == "googleusercontent.com" || host.hasSuffix(".googleusercontent.com")
    }

    private static func isYouTubeThumbnailHost(_ url: String) -> Bool {
        let host = hostOf(url)
        return host == "i.ytimg.com" || host.hasSuffix(".ytimg.com")
            || host == "img.youtube.com" || host.hasSuffix(".youtube.com")
    }

    public static func durationMillis(_ text: String?) -> Int64 {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return 0
        }
        let parts = trimmed.split(separator: ":").compactMap { Int64($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == trimmed.split(separator: ":").count else { return 0 }
        let seconds: Int64
        switch parts.count {
        case 2:
            seconds = parts[0] * 60 + parts[1]
        case 3:
            seconds = parts[0] * 3600 + parts[1] * 60 + parts[2]
        default:
            return 0
        }
        return max(0, seconds * 1000)
    }
}

// MARK: - Browse, Search, Home & Library Models

public enum BrowseType: String, Codable, Sendable {
    case album
    case artist
    case playlist
    case other
}

public struct BrowseItem: Codable, Hashable, Identifiable, Sendable {
    public let browseId: String
    public let title: String
    public let subtitle: String
    public let thumbnailUrl: String?
    public let type: BrowseType

    public var id: String { browseId }

    public init(browseId: String, title: String, subtitle: String, thumbnailUrl: String?, type: BrowseType) {
        self.browseId = browseId
        self.title = title
        self.subtitle = subtitle
        self.thumbnailUrl = thumbnailUrl
        self.type = type
    }
}

public enum SearchResult: Hashable, Identifiable, Sendable {
    case topTrack(Song)
    case track(Song)
    case browse(BrowseItem)

    public var id: String {
        switch self {
        case .topTrack(let s): return "top_\(s.videoId)"
        case .track(let s): return "trk_\(s.videoId)"
        case .browse(let b): return "brw_\(b.browseId)"
        }
    }
}

public enum SearchFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case songs = "Songs"
    case videos = "Videos"
    case albums = "Albums"
    case artists = "Artists"
    case playlists = "Playlists"
    case library = "Library"

    public var id: String { rawValue }

    public var params: String? {
        switch self {
        case .all: return nil
        case .songs: return "EgWKAQIIAWoKEAkQChAFEAMQBA=="
        case .videos: return "EgWKAQIQAWoKEAkQChAFEAMQBA=="
        case .albums: return "EgWKAQIYAWoKEAkQChAFEAMQBA=="
        case .artists: return "EgWKAQIgAWoKEAkQChAFEAMQBA=="
        case .playlists: return "EgWKAQIoAWoKEAkQChAFEAMQBA=="
        case .library: return "agIYBA=="
        }
    }

    public var requiresAuth: Bool {
        self == .library
    }
}

public struct ShelfItem: Codable, Hashable, Identifiable, Sendable {
    public let title: String
    public let subtitle: String
    public let thumbnailUrl: String?
    public let videoId: String?
    public let browseId: String?
    public let params: String?
    public let isVideo: Bool

    public var id: String {
        if let videoId = videoId { return "v:\(videoId)" }
        if let browseId = browseId { return "b:\(browseId):\(params ?? "")" }
        return "\(title)|\(subtitle)"
    }

    public init(
        title: String,
        subtitle: String,
        thumbnailUrl: String?,
        videoId: String?,
        browseId: String?,
        params: String? = nil,
        isVideo: Bool = false
    ) {
        self.title = title
        self.subtitle = subtitle
        self.thumbnailUrl = thumbnailUrl
        self.videoId = videoId
        self.browseId = browseId
        self.params = params
        self.isVideo = isVideo
    }
}

public enum ShelfLayout: String, Codable, Sendable {
    case cards
    case list
    case video
}

public struct HomeShelf: Codable, Hashable, Identifiable, Sendable {
    public let title: String
    public let items: [ShelfItem]
    public let subtitle: String
    public let moreBrowseId: String?
    public let moreParams: String?
    public let layout: ShelfLayout

    public var id: String { "\(title)|\(moreBrowseId ?? "")|\(items.count)" }

    public init(
        title: String,
        items: [ShelfItem],
        subtitle: String = "",
        moreBrowseId: String? = nil,
        moreParams: String? = nil,
        layout: ShelfLayout = .cards
    ) {
        self.title = title
        self.items = items
        self.subtitle = subtitle
        self.moreBrowseId = moreBrowseId
        self.moreParams = moreParams
        self.layout = layout
    }

    public static func layoutFor(title: String, items: [ShelfItem], fromList: Bool) -> ShelfLayout {
        guard let first = items.first else { return .cards }
        if fromList && !(first.videoId?.isEmpty ?? true) { return .list }
        if title.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare("Listen again") == .orderedSame {
            return .list
        }
        if items.filter({ $0.isVideo }).count * 2 > items.count {
            return .video
        }
        return .cards
    }
}

private extension Optional where Wrapped == String {
    var nullOrEmpty: Bool {
        self == nil || self?.isEmpty == true
    }
}

public struct HomeFeed: Sendable {
    public let shelves: [HomeShelf]
    public let continuation: String?

    public init(shelves: [HomeShelf], continuation: String?) {
        self.shelves = shelves
        self.continuation = continuation
    }
}

public struct MoodGenre: Codable, Hashable, Identifiable, Sendable {
    public let title: String
    public let browseId: String
    public let params: String?
    public let stripeColor: Int64?

    public var id: String { "\(browseId)|\(params ?? "")|\(title)" }

    public init(title: String, browseId: String, params: String?, stripeColor: Int64?) {
        self.title = title
        self.browseId = browseId
        self.params = params
        self.stripeColor = stripeColor
    }
}

public struct MoodGenreSection: Codable, Hashable, Identifiable, Sendable {
    public let title: String
    public let items: [MoodGenre]

    public var id: String { title }

    public init(title: String, items: [MoodGenre]) {
        self.title = title
        self.items = items
    }
}

public struct WatchTarget: Codable, Hashable, Sendable {
    public let playlistId: String
    public let videoId: String?
    public let params: String?

    public init(playlistId: String, videoId: String?, params: String?) {
        self.playlistId = playlistId
        self.videoId = videoId
        self.params = params
    }
}

public struct SubscriptionState: Codable, Hashable, Sendable {
    public let channelId: String
    public let subscribed: Bool

    public init(channelId: String, subscribed: Bool) {
        self.channelId = channelId
        self.subscribed = subscribed
    }
}

public struct ArtistPage: Sendable {
    public let songs: [Song]
    public let moreSongsBrowseId: String?
    public let shelves: [HomeShelf]
    public let thumbnailUrl: String?
    public let name: String?
    public let description: String?
    public let subscriberCountText: String?
    public let monthlyListenerCount: String?
    public let subscription: SubscriptionState?
    public let radio: WatchTarget?
    public let shuffle: WatchTarget?

    public init(
        songs: [Song],
        moreSongsBrowseId: String?,
        shelves: [HomeShelf],
        thumbnailUrl: String?,
        name: String?,
        description: String?,
        subscriberCountText: String?,
        monthlyListenerCount: String?,
        subscription: SubscriptionState?,
        radio: WatchTarget?,
        shuffle: WatchTarget?
    ) {
        self.songs = songs
        self.moreSongsBrowseId = moreSongsBrowseId
        self.shelves = shelves
        self.thumbnailUrl = thumbnailUrl
        self.name = name
        self.description = description
        self.subscriberCountText = subscriberCountText
        self.monthlyListenerCount = monthlyListenerCount
        self.subscription = subscription
        self.radio = radio
        self.shuffle = shuffle
    }
}

public struct BrowseHeader: Sendable {
    public let title: String
    public let subtitle: String
    public let thumbnailUrl: String?

    public init(title: String, subtitle: String, thumbnailUrl: String?) {
        self.title = title
        self.subtitle = subtitle
        self.thumbnailUrl = thumbnailUrl
    }
}

public struct BrowseDetailPage: Sendable {
    public let header: BrowseHeader?
    public let songs: [Song]
    public let description: String?
    public let albumPlaylistId: String?
    public let continuation: String?

    public init(
        header: BrowseHeader?,
        songs: [Song],
        description: String?,
        albumPlaylistId: String?,
        continuation: String?
    ) {
        self.header = header
        self.songs = songs
        self.description = description
        self.albumPlaylistId = albumPlaylistId
        self.continuation = continuation
    }
}

// MARK: - Account & Telemetry Models

public struct Account: Codable, Sendable {
    public let name: String
    public let email: String
    public let thumbnailUrl: String?

    public init(name: String, email: String, thumbnailUrl: String?) {
        self.name = name
        self.email = email
        self.thumbnailUrl = thumbnailUrl
    }
}

public struct AccountChannel: Codable, Hashable, Identifiable, Sendable {
    public let name: String
    public let subtitle: String
    public let thumbnailUrl: String?
    public let pageId: String?
    public let dataSyncId: String?
    public let activeOnWeb: Bool

    public var id: String { pageId ?? dataSyncId ?? name }

    public init(
        name: String,
        subtitle: String,
        thumbnailUrl: String?,
        pageId: String?,
        dataSyncId: String?,
        activeOnWeb: Bool
    ) {
        self.name = name
        self.subtitle = subtitle
        self.thumbnailUrl = thumbnailUrl
        self.pageId = pageId
        self.dataSyncId = dataSyncId
        self.activeOnWeb = activeOnWeb
    }
}

public enum LikeStatus: String, Codable, Sendable {
    case like = "LIKE"
    case dislike = "DISLIKE"
    case indifferent = "INDIFFERENT"
}

public enum AudioQualityTier: String, Codable, CaseIterable, Identifiable, Sendable {
    case low = "Low (64 kbps)"
    case normal = "Normal (128 kbps)"
    case high = "High (256 kbps)"
    case maximum = "Maximum Available"

    public var id: String { rawValue }

    public var maxKbps: Int {
        switch self {
        case .low: return 70
        case .normal: return 145
        case .high: return 280
        case .maximum: return Int.max
        }
    }
}

public struct NerdStatsSnapshot: Equatable, Sendable {
    public let videoId: String
    public let codec: String
    public let mimeType: String
    public let bitrateKbps: Int?
    public let sampleRateHz: Int?
    public let channels: Int?
    public let bitDepth: Int?
    public let clientName: String
    public let loudnessDb: Double?
    public let container: String?
    public let streamHost: String?

    public var isLossless: Bool {
        let lower = mimeType.lowercased()
        return lower.contains("flac") || lower.contains("alac") || lower.contains("wav") || lower.contains("pcm")
    }

    public var isHiResLossless: Bool {
        guard isLossless else { return false }
        return (bitDepth ?? 16) > 16 || (sampleRateHz ?? 44100) > 48000
    }

    public var qualityLabel: String {
        if isHiResLossless { return "Hi-Res Lossless" }
        if isLossless { return "Lossless" }
        if let kbps = bitrateKbps, kbps >= 220 { return "High Quality" }
        return codec
    }

    public init(
        videoId: String,
        codec: String,
        mimeType: String,
        bitrateKbps: Int?,
        sampleRateHz: Int?,
        channels: Int?,
        bitDepth: Int?,
        clientName: String,
        loudnessDb: Double?,
        container: String?,
        streamHost: String?
    ) {
        self.videoId = videoId
        self.codec = codec
        self.mimeType = mimeType
        self.bitrateKbps = bitrateKbps
        self.sampleRateHz = sampleRateHz
        self.channels = channels
        self.bitDepth = bitDepth
        self.clientName = clientName
        self.loudnessDb = loudnessDb
        self.container = container
        self.streamHost = streamHost
    }
}
