import Foundation

public struct ResolvedStream: Sendable {
    public let videoId: String
    public let url: URL
    public let downloadURL: URL?
    public let headers: [String: String]
    public let mimeType: String
    public let codec: String
    public let bitrateKbps: Int?
    public let sampleRateHz: Int?
    public let channels: Int?
    public let loudnessDb: Double?
    public let durationSeconds: Double?
    public let clientName: String

    public init(
        videoId: String,
        url: URL,
        downloadURL: URL? = nil,
        headers: [String: String],
        mimeType: String,
        codec: String,
        bitrateKbps: Int?,
        sampleRateHz: Int?,
        channels: Int?,
        loudnessDb: Double?,
        durationSeconds: Double?,
        clientName: String
    ) {
        self.videoId = videoId
        self.url = url
        self.downloadURL = downloadURL
        self.headers = headers
        self.mimeType = mimeType
        self.codec = codec
        self.bitrateKbps = bitrateKbps
        self.sampleRateHz = sampleRateHz
        self.channels = channels
        self.loudnessDb = loudnessDb
        self.durationSeconds = durationSeconds
        self.clientName = clientName
    }
}

public enum StreamResolveError: Error, LocalizedError {
    case unplayable(String, ageGated: Bool)
    case noPlayableFormat

    public var errorDescription: String? {
        switch self {
        case .unplayable(let reason, _): return reason
        case .noPlayableFormat: return "No iOS-compatible audio stream found"
        }
    }
}

/// Multi-client InnerTube stream resolver tailored for iOS AVPlayer / AVAudioEngine.
public actor StreamResolver {
    public static let shared = StreamResolver()

    private let session: URLSession
    private var cache: [String: (expiresAt: Date, stream: ResolvedStream)] = [:]
    private var unplayableCache: [String: (expiresAt: Date, reason: String, ageGated: Bool)] = [:]
    private var excludedClients: [String: [String: Date]] = [:]

    private let cacheTTL: TimeInterval = 45 * 60
    private let excludeTTL: TimeInterval = 10 * 60

    /// VISIONOS is first because it returns Apple-native HLS (`hlsManifestUrl`) and direct AAC/MP4
    /// without custom-header User-Agent locks that cause CoreMedia -12660 HTTP 403 in AVPlayer.
    private let clientOrder: [PlayerClientProfile] = [
        .visionOS,
        .androidVR,
        .ios,
        .androidMusic
    ]

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func forgetCachedStreams() {
        cache.removeAll()
    }

    public func excludeClient(_ clientName: String, for videoId: String) {
        var map = excludedClients[videoId] ?? [:]
        map[clientName] = Date().addingTimeInterval(excludeTTL)
        excludedClients[videoId] = map
        cache.removeValue(forKey: videoId)
    }

    public func resolve(videoId: String, maxKbps: Int = Int.max) async throws -> ResolvedStream {
        let now = Date()
        if let cached = cache[videoId], cached.expiresAt > now {
            if let kbps = cached.stream.bitrateKbps, kbps <= maxKbps {
                return cached.stream
            } else if maxKbps == Int.max {
                return cached.stream
            }
        }
        if let verdict = unplayableCache[videoId], verdict.expiresAt > now {
            throw StreamResolveError.unplayable(verdict.reason, ageGated: verdict.ageGated)
        }

        var lastError: Error = StreamResolveError.noPlayableFormat
        let excluded = excludedClients[videoId] ?? [:]

        for client in clientOrder {
            if let until = excluded[client.clientName], until > now {
                continue
            }
            do {
                let response = try await InnerTubeClient.shared.player(videoId: videoId, client: client)
                if let verdict = parsePlayabilityError(response) {
                    if verdict.permanent {
                        unplayableCache[videoId] = (now.addingTimeInterval(excludeTTL), verdict.reason, verdict.ageGated)
                        throw StreamResolveError.unplayable(verdict.reason, ageGated: verdict.ageGated)
                    }
                    excludeClient(client.clientName, for: videoId)
                    lastError = StreamResolveError.unplayable(verdict.reason, ageGated: verdict.ageGated)
                    continue
                }

                if let stream = pickBestFormat(from: response, videoId: videoId, client: client, maxKbps: maxKbps) {
                    let ok = await probe(url: stream.url, headers: stream.headers)
                    if ok {
                        cache[videoId] = (now.addingTimeInterval(cacheTTL), stream)
                        return stream
                    } else {
                        excludeClient(client.clientName, for: videoId)
                    }
                }
            } catch let err as StreamResolveError {
                if case .unplayable(_, let ageGated) = err, !ageGated {
                    throw err
                }
                lastError = err
            } catch {
                lastError = error
            }
        }

        throw lastError
    }

    // MARK: - Format Picking & Parsing

    public func pickBestFormat(
        from response: [String: Any],
        videoId: String,
        client: PlayerClientProfile,
        maxKbps: Int
    ) -> ResolvedStream? {
        guard let streaming = response["streamingData"] as? [String: Any] else { return nil }
        let adaptive = streaming["adaptiveFormats"] as? [[String: Any]] ?? []
        let legacy = streaming["formats"] as? [[String: Any]] ?? []
        let hlsUrlString = streaming["hlsManifestUrl"] as? String
        let hlsUrl = hlsUrlString.flatMap(URL.init(string:))

        let loudnessDb = ((response["playerConfig"] as? [String: Any])?["audioConfig"] as? [String: Any])?["loudnessDb"] as? Double
        let durationSeconds = ((response["videoDetails"] as? [String: Any])?["lengthSeconds"] as? String).flatMap(Double.init)

        struct Candidate {
            let url: URL
            let mimeType: String
            let codec: String
            let kbps: Int
            let sampleRateHz: Int?
            let channels: Int?
            let isAVPlayerNative: Bool
        }

        let candidates: [Candidate] = (adaptive + legacy).compactMap { fmt in
            guard let urlString = fmt["url"] as? String,
                  let url = URL(string: urlString),
                  let mime = fmt["mimeType"] as? String,
                  mime.lowercased().hasPrefix("audio/") else {
                return nil
            }
            let bitrate = (fmt["bitrate"] as? Int) ?? (fmt["averageBitrate"] as? Int) ?? 128_000
            let kbps = max(1, bitrate / 1000)
            let sampleRate = (fmt["audioSampleRate"] as? String).flatMap(Int.init) ?? (fmt["audioSampleRate"] as? Int)
            let channels = fmt["audioChannels"] as? Int
            let lowerMime = mime.lowercased()
            let isNative = lowerMime.contains("audio/mp4") || lowerMime.contains("mp4a") || lowerMime.contains("audio/mpeg")
            let codec = extractCodec(from: mime)
            return Candidate(
                url: url,
                mimeType: mime.split(separator: ";").first.map(String.init) ?? mime,
                codec: codec,
                kbps: kbps,
                sampleRateHz: sampleRate,
                channels: channels,
                isAVPlayerNative: isNative
            )
        }

        let native = candidates.filter { $0.isAVPlayerNative }
        let pool = native.isEmpty ? candidates : native
        let underCeiling = pool.filter { $0.kbps <= maxKbps }
        let chosen = underCeiling.max(by: { $0.kbps < $1.kbps }) ?? pool.min(by: { $0.kbps < $1.kbps })

        // VISIONOS requests carry no custom Origin/Referer/UA headers so AVPlayer streams natively.
        let mediaHeaders: [String: String] = (client.clientName == "VISIONOS") ? [:] : client.mediaHeaders()

        // Prefer Apple-native HLS manifest when VISIONOS provides one (exact duration & zero CoreMedia 403)
        if client.clientName == "VISIONOS", let hls = hlsUrl {
            return ResolvedStream(
                videoId: videoId,
                url: hls,
                downloadURL: chosen?.url,
                headers: [:],
                mimeType: chosen?.mimeType ?? "application/vnd.apple.mpegurl",
                codec: chosen?.codec ?? "AAC (HLS)",
                bitrateKbps: chosen?.kbps ?? 128,
                sampleRateHz: chosen?.sampleRateHz ?? 44100,
                channels: chosen?.channels ?? 2,
                loudnessDb: loudnessDb,
                durationSeconds: durationSeconds,
                clientName: client.clientName
            )
        }

        guard let chosen = chosen else { return nil }
        return ResolvedStream(
            videoId: videoId,
            url: chosen.url,
            downloadURL: chosen.url,
            headers: mediaHeaders,
            mimeType: chosen.mimeType,
            codec: chosen.codec,
            bitrateKbps: chosen.kbps,
            sampleRateHz: chosen.sampleRateHz,
            channels: chosen.channels,
            loudnessDb: loudnessDb,
            durationSeconds: durationSeconds,
            clientName: client.clientName
        )
    }

    private func extractCodec(from mime: String) -> String {
        if let range = mime.range(of: #"codecs="([^"]+)""#, options: .regularExpression) {
            let sub = mime[range]
            let cleaned = sub.replacingOccurrences(of: "codecs=\"", with: "").replacingOccurrences(of: "\"", with: "")
            if cleaned.hasPrefix("mp4a") { return "AAC" }
            if cleaned == "opus" { return "Opus" }
            return cleaned.uppercased()
        }
        return mime.contains("mp4") ? "AAC" : "Audio"
    }

    private func parsePlayabilityError(_ response: [String: Any]) -> (reason: String, permanent: Bool, ageGated: Bool)? {
        guard let statusObj = response["playabilityStatus"] as? [String: Any],
              let status = statusObj["status"] as? String else { return nil }
        if status == "OK" { return nil }
        let reason = (statusObj["reason"] as? String) ?? status
        let lower = reason.lowercased()
        let ageGated = lower.contains("age") || status == "LOGIN_REQUIRED"
        let permanent = status == "UNPLAYABLE" || status == "ERROR" || ageGated
        return (reason, permanent, ageGated)
    }

    private func probe(url: URL, headers: [String: String]) async -> Bool {
        var req = URLRequest(url: url, timeoutInterval: 6)
        req.httpMethod = "GET"
        if !url.absoluteString.contains("manifest.googlevideo.com") {
            req.setValue("bytes=0-1023", forHTTPHeaderField: "Range")
        }
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        do {
            let (_, resp) = try await session.data(for: req)
            if let http = resp as? HTTPURLResponse {
                return http.statusCode == 200 || http.statusCode == 206
            }
            return false
        } catch {
            return false
        }
    }
}
