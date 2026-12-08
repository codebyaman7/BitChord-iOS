import Foundation

public struct LyricsResult: Sendable {
    public let source: LyricsSource
    public let lines: [LyricLine]

    public init(source: LyricsSource, lines: [LyricLine]) {
        self.source = source
        self.lines = lines
    }
}

/// Multi-provider concurrent lyrics engine ported from BitChord's `LyricsRepository.kt`.
public actor LyricsRepository {
    public static let shared = LyricsRepository()

    private let session: URLSession
    private var cache: [String: (timestamp: Date, result: LyricsResult)] = [:]
    private var isrcCache: [String: String] = [:]
    private var lastGoodLyricsPlusMirror: String?
    private let cacheTTL: TimeInterval = 12 * 3600

    private let lyricsPlusMirrors = [
        "https://lyricsplus.prjktla.my.id",
        "https://lyricsplus.atomix.one",
        "https://lyricsplus.binimum.org",
        "https://lyricsplus.prjktla.workers.dev",
        "https://lyricsplus-seven.vercel.app",
        "https://lyrics-plus-backend.vercel.app"
    ]

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func clearCache(for videoId: String? = nil) {
        if let videoId = videoId {
            cache.removeValue(forKey: videoId)
        } else {
            cache.removeAll()
        }
    }

    public func lyrics(
        videoId: String,
        title: String,
        artist: String,
        durationMs: Int64,
        album: String? = nil,
        enabledSources: Set<LyricsSource> = Set(LyricsSource.offered),
        order: [LyricsSource] = LyricsSource.offered,
        preferSyllableSync: Bool = true,
        forcedSource: LyricsSource? = nil
    ) async -> LyricsResult? {
        if forcedSource == nil, let cached = cache[videoId], Date().timeIntervalSince(cached.timestamp) < cacheTTL {
            return cached.result
        }

        let searchTitle = LyricsQueryCleaner.cleanTitle(title)
        let searchArtist = LyricsQueryCleaner.cleanArtist(artist)

        var sequence: [LyricsSource]
        if let forced = forcedSource {
            sequence = [forced]
        } else {
            var ordered = order.filter { enabledSources.contains($0) }
            for s in LyricsSource.offered where enabledSources.contains(s) && !ordered.contains(s) {
                ordered.append(s)
            }
            sequence = ordered
        }

        guard !sequence.isEmpty else { return nil }

        // 1. Identify ISRC recording via BiniLyrics when enabled (so lrc.red & LyricsPlus match exact recording)
        var isrc = isrcCache[videoId]
        var biniUrl: String?
        if isrc == nil && sequence.contains(.biniLyrics) {
            if let hit = await identifyBiniLyrics(title: searchTitle, artist: searchArtist, durationMs: durationMs, album: album) {
                isrc = hit.isrc
                biniUrl = hit.lyricsUrl
                if let code = hit.isrc, !code.isEmpty {
                    isrcCache[videoId] = code
                }
            }
        }

        // 2. Ask all non-Genius providers concurrently, keeping priority order
        let nonGenius = sequence.filter { $0 != .genius }
        var resultsBySource: [LyricsSource: LyricsResult] = [:]

        await withTaskGroup(of: (LyricsSource, [LyricLine]?).self) { group in
            for source in nonGenius {
                let capturedIsrc = isrc
                let capturedBiniUrl = biniUrl
                group.addTask {
                    let lines = await self.fetch(
                        source: source,
                        videoId: videoId,
                        title: searchTitle,
                        artist: searchArtist,
                        durationMs: durationMs,
                        album: album,
                        isrc: capturedIsrc,
                        biniUrl: capturedBiniUrl
                    )
                    return (source, lines)
                }
            }
            for await (source, lines) in group {
                if let lines = lines, !lines.isEmpty {
                    resultsBySource[source] = LyricsResult(source: source, lines: lines)
                }
            }
        }

        var fallbackLineSynced: LyricsResult?
        for source in nonGenius {
            guard let res = resultsBySource[source] else { continue }
            let hasWordSync = res.lines.contains(where: { $0.isWordSynced })
            if hasWordSync || !preferSyllableSync {
                cache[videoId] = (Date(), res)
                return res
            }
            if fallbackLineSynced == nil {
                fallbackLineSynced = res
            }
        }

        if let fallback = fallbackLineSynced {
            cache[videoId] = (Date(), fallback)
            return fallback
        }

        // 3. Lazy Genius fallback only if all synced sources missed
        if sequence.contains(.genius),
           let geniusLines = await fetchGenius(title: searchTitle, artist: searchArtist),
           !geniusLines.isEmpty {
            let res = LyricsResult(source: .genius, lines: geniusLines)
            cache[videoId] = (Date(), res)
            return res
        }

        return nil
    }

    // MARK: - Individual Providers

    private func fetch(
        source: LyricsSource,
        videoId: String,
        title: String,
        artist: String,
        durationMs: Int64,
        album: String?,
        isrc: String?,
        biniUrl: String?
    ) async -> [LyricLine]? {
        switch source {
        case .lrcRed:
            return await fetchLrcRed(title: title, artist: artist, durationMs: durationMs, isrc: isrc)
        case .biniLyrics:
            return await fetchBiniLyrics(title: title, artist: artist, durationMs: durationMs, album: album, prefetchedUrl: biniUrl)
        case .betterLyrics:
            return await fetchBetterLyrics(endpoint: "https://lyrics-api.boidu.dev/getLyrics", title: title, artist: artist, durationMs: durationMs, album: album)
        case .betterLyricsPortato:
            return await fetchBetterLyrics(endpoint: "https://lyrics-api.boidu.dev/qq/getLyrics", title: title, artist: artist, durationMs: durationMs, album: album)
        case .lyricsPlus:
            return await fetchLyricsPlus(title: title, artist: artist, durationMs: durationMs, album: album, isrc: isrc)
        case .unison:
            return await fetchUnison(title: title, artist: artist, durationMs: durationMs, album: album)
        case .youtubeMusic:
            return await InnerTubeClient.shared.fetchYouTubeMusicLyrics(videoId: videoId)
        case .youtubeTranscript:
            return await InnerTubeClient.shared.fetchYouTubeTranscriptLyrics(videoId: videoId)
        case .kugou:
            return await fetchKuGou(title: title, artist: artist, durationMs: durationMs)
        case .lrcLib:
            return await fetchLrcLib(title: title, artist: artist, durationMs: durationMs)
        case .genius:
            return await fetchGenius(title: title, artist: artist)
        }
    }

    private func getText(_ url: URL, userAgent: String = "BitChord/1.10.1", timeout: TimeInterval = 7.0) async -> String? {
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }

    // MARK: lrc.red
    private func fetchLrcRed(title: String, artist: String, durationMs: Int64, isrc: String?) async -> [LyricLine]? {
        let isrcRegex = try! NSRegularExpression(pattern: #"^[A-Z]{2}[A-Z0-9]{3}\d{7}$"#)
        if let code = isrc?.trimmingCharacters(in: .whitespaces).uppercased(),
           isrcRegex.firstMatch(in: code, range: NSRange(code.startIndex..<code.endIndex, in: code)) != nil,
           let url = URL(string: "https://lrc.red/s/\(code).ttml"),
           let body = await getText(url) {
            let parsed = LyricsParsers.parseTTML(body)
            if !parsed.isEmpty { return parsed }
        }
        var comps = URLComponents(string: "https://lrc.red/search.json")
        comps?.queryItems = [URLQueryItem(name: "q", value: "\(title) \(artist)".trimmingCharacters(in: .whitespaces))]
        guard let searchUrl = comps?.url,
              let jsonText = await getText(searchUrl),
              let data = jsonText.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let hits = obj["hits"] as? [[String: Any]] else { return nil }

        let targetSec = Double(durationMs) / 1000.0
        let best = hits.filter { hit in
            guard let hTitle = hit["title"] as? String,
                  let hIsrc = hit["isrc"] as? String, !hIsrc.isEmpty else { return false }
            let d = (hit["duration"] as? Double) ?? targetSec
            let titleMatch = hTitle.lowercased().contains(title.lowercased()) || title.lowercased().contains(hTitle.lowercased())
            return titleMatch && (durationMs <= 0 || abs(d - targetSec) <= 4.0)
        }.first

        guard let matchedIsrc = best?["isrc"] as? String,
              let ttmlUrl = URL(string: "https://lrc.red/s/\(matchedIsrc.uppercased()).ttml"),
              let ttml = await getText(ttmlUrl) else { return nil }
        let parsed = LyricsParsers.parseTTML(ttml)
        return parsed.isEmpty ? nil : parsed
    }

    // MARK: BiniLyrics
    private struct BiniHit {
        let isrc: String?
        let lyricsUrl: String?
    }

    private func identifyBiniLyrics(title: String, artist: String, durationMs: Int64, album: String?) async -> BiniHit? {
        var comps = URLComponents(string: "https://lyrics-api.binimum.org/")
        var items = [
            URLQueryItem(name: "track", value: title),
            URLQueryItem(name: "artist", value: artist)
        ]
        if let album = album, !album.isEmpty { items.append(URLQueryItem(name: "album", value: album)) }
        let sec = durationMs / 1000
        if sec > 0 { items.append(URLQueryItem(name: "duration", value: String(sec))) }
        comps?.queryItems = items

        guard let url = comps?.url,
              let body = await getText(url, timeout: 2.5),
              let data = body.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = obj["results"] as? [[String: Any]],
              let first = results.first else { return nil }
        return BiniHit(isrc: first["isrc"] as? String, lyricsUrl: first["lyricsUrl"] as? String)
    }

    private func fetchBiniLyrics(title: String, artist: String, durationMs: Int64, album: String?, prefetchedUrl: String?) async -> [LyricLine]? {
        let urlString: String?
        if let prefetchedUrl = prefetchedUrl {
            urlString = prefetchedUrl
        } else {
            urlString = await identifyBiniLyrics(title: title, artist: artist, durationMs: durationMs, album: album)?.lyricsUrl
        }
        guard let u = urlString, let url = URL(string: u), let ttml = await getText(url) else { return nil }
        let parsed = LyricsParsers.parseTTML(ttml)
        return parsed.isEmpty ? nil : parsed
    }

    // MARK: BetterLyrics
    private func fetchBetterLyrics(endpoint: String, title: String, artist: String, durationMs: Int64, album: String?) async -> [LyricLine]? {
        var comps = URLComponents(string: endpoint)
        var items = [
            URLQueryItem(name: "s", value: title),
            URLQueryItem(name: "a", value: artist)
        ]
        let sec = durationMs / 1000
        if sec > 0 { items.append(URLQueryItem(name: "d", value: String(sec))) }
        if let album = album, !album.isEmpty { items.append(URLQueryItem(name: "al", value: album)) }
        comps?.queryItems = items
        guard let url = comps?.url, let body = await getText(url) else { return nil }
        return LyricsParsers.parseProviderBody(body)
    }

    // MARK: LyricsPlus
    private func fetchLyricsPlus(title: String, artist: String, durationMs: Int64, album: String?, isrc: String?) async -> [LyricLine]? {
        var hosts = lyricsPlusMirrors
        if let last = lastGoodLyricsPlusMirror {
            hosts = [last] + hosts.filter { $0 != last }
        }
        for host in hosts {
            var comps = URLComponents(string: "\(host)/v2/lyrics/get")
            var items = [
                URLQueryItem(name: "title", value: title),
                URLQueryItem(name: "artist", value: artist)
            ]
            let sec = durationMs / 1000
            if sec > 0 { items.append(URLQueryItem(name: "duration", value: String(sec))) }
            if let album = album, !album.isEmpty { items.append(URLQueryItem(name: "album", value: album)) }
            if let isrc = isrc, !isrc.isEmpty { items.append(URLQueryItem(name: "isrc", value: isrc)) }
            comps?.queryItems = items

            guard let url = comps?.url,
                  let body = await getText(url, timeout: 4.5),
                  let data = body.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let rawLines = obj["lyrics"] as? [[String: Any]] else {
                continue
            }

            let parsed: [LyricLine] = rawLines.compactMap { lineObj in
                guard let start = (lineObj["time"] as? NSNumber)?.int64Value else { return nil }
                if let syllabus = lineObj["syllabus"] as? [[String: Any]], !syllabus.isEmpty {
                    let runs: [TimedRun] = syllabus.compactMap { syl in
                        guard let t = syl["text"] as? String,
                              let st = (syl["time"] as? NSNumber)?.int64Value else { return nil }
                        let dur = (syl["duration"] as? NSNumber)?.int64Value ?? 0
                        return TimedRun(startMs: st, endMs: st + dur, text: t)
                    }
                    let words = LyricsParsers.wordsFromRuns(runs)
                    if !words.isEmpty {
                        return LyricLine(
                            timeMs: min(start, words[0].startMs),
                            text: words.map { $0.text }.joined(separator: " "),
                            words: words
                        )
                    }
                }
                if let text = lineObj["text"] as? String, !text.trimmingCharacters(in: .whitespaces).isEmpty {
                    let dur = (lineObj["duration"] as? NSNumber)?.int64Value ?? 0
                    return LyricLine(timeMs: start, text: text, sungUntilMs: dur > 0 ? start + dur : nil)
                }
                return nil
            }
            if !parsed.isEmpty {
                lastGoodLyricsPlusMirror = host
                return LyricsParsers.insertingInstrumentalGaps(parsed)
            }
        }
        return nil
    }

    // MARK: Unison
    private func fetchUnison(title: String, artist: String, durationMs: Int64, album: String?) async -> [LyricLine]? {
        var comps = URLComponents(string: "https://unison.boidu.dev/lyrics")
        var items = [
            URLQueryItem(name: "song", value: title),
            URLQueryItem(name: "artist", value: artist)
        ]
        if let album = album, !album.isEmpty { items.append(URLQueryItem(name: "album", value: album)) }
        let sec = durationMs / 1000
        if sec > 0 { items.append(URLQueryItem(name: "duration", value: String(sec))) }
        comps?.queryItems = items

        guard let url = comps?.url,
              let body = await getText(url),
              let data = body.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (obj["success"] as? Bool) == true,
              let entry = obj["data"] as? [String: Any],
              let lyricsText = entry["lyrics"] as? String, !lyricsText.isEmpty else { return nil }

        let format = (entry["format"] as? String)?.lowercased()
        let syncType = (entry["syncType"] as? String)?.lowercased()
        if format == "ttml" {
            let parsed = LyricsParsers.parseTTML(lyricsText)
            return parsed.isEmpty ? nil : parsed
        } else if syncType == "plain" {
            let parsed = LyricsParsers.parsePlain(lyricsText)
            return parsed.isEmpty ? nil : parsed
        } else {
            let enhanced = LyricsParsers.parseEnhancedLRC(lyricsText)
            if !enhanced.isEmpty { return enhanced }
            let lrc = LyricsParsers.parseLRC(lyricsText)
            return lrc.isEmpty ? nil : lrc
        }
    }

    // MARK: LRCLIB
    private func fetchLrcLib(title: String, artist: String, durationMs: Int64) async -> [LyricLine]? {
        let sec = Int(durationMs / 1000)
        var exactComps = URLComponents(string: "https://lrclib.net/api/get")
        exactComps?.queryItems = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist),
            URLQueryItem(name: "duration", value: String(sec))
        ]
        if let url = exactComps?.url,
           let body = await getText(url, userAgent: "BitChord (https://github.com/kushagrasinghx/BitChord)"),
           let data = body.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let synced = obj["syncedLyrics"] as? String, !synced.isEmpty {
            let parsed = LyricsParsers.parseLRC(synced)
            if !parsed.isEmpty { return parsed }
        }

        var searchComps = URLComponents(string: "https://lrclib.net/api/search")
        searchComps?.queryItems = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist)
        ]
        guard let sUrl = searchComps?.url,
              let body = await getText(sUrl, userAgent: "BitChord (https://github.com/kushagrasinghx/BitChord)"),
              let data = body.data(using: .utf8),
              let hits = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }

        let target = Double(sec)
        let best = hits
            .filter { ($0["syncedLyrics"] as? String)?.isEmpty == false }
            .min { a, b in
                let da = (a["duration"] as? Double) ?? 0
                let db = (b["duration"] as? Double) ?? 0
                return abs(da - target) < abs(db - target)
            }
        guard let synced = best?["syncedLyrics"] as? String else { return nil }
        let parsed = LyricsParsers.parseLRC(synced)
        return parsed.isEmpty ? nil : parsed
    }

    // MARK: KuGou
    private func fetchKuGou(title: String, artist: String, durationMs: Int64) async -> [LyricLine]? {
        var comps = URLComponents(string: "https://krcs.kugou.com/search")
        comps?.queryItems = [
            URLQueryItem(name: "ver", value: "1"),
            URLQueryItem(name: "man", value: "yes"),
            URLQueryItem(name: "client", value: "mobi"),
            URLQueryItem(name: "keyword", value: "\(artist) - \(title)"),
            URLQueryItem(name: "duration", value: String(durationMs))
        ]
        guard let url = comps?.url,
              let body = await getText(url),
              let data = body.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = obj["candidates"] as? [[String: Any]],
              let first = candidates.first,
              let id = first["id"] as? String,
              let accessKey = first["accesskey"] as? String else { return nil }

        var dlComps = URLComponents(string: "https://lyrics.kugou.com/download")
        dlComps?.queryItems = [
            URLQueryItem(name: "ver", value: "1"),
            URLQueryItem(name: "client", value: "pc"),
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "accesskey", value: accessKey),
            URLQueryItem(name: "fmt", value: "lrc"),
            URLQueryItem(name: "charset", value: "utf8")
        ]
        guard let dlUrl = dlComps?.url,
              let dlBody = await getText(dlUrl),
              let dlData = dlBody.data(using: .utf8),
              let dlObj = try? JSONSerialization.jsonObject(with: dlData) as? [String: Any],
              let b64 = dlObj["content"] as? String,
              let decodedData = Data(base64Encoded: b64),
              let lrc = String(data: decodedData, encoding: .utf8) else { return nil }
        let parsed = LyricsParsers.parseLRC(lrc)
        return parsed.isEmpty ? nil : parsed
    }

    // MARK: Genius (last-resort plain text)
    private func fetchGenius(title: String, artist: String) async -> [LyricLine]? {
        var comps = URLComponents(string: "https://genius.com/api/search/multi")
        comps?.queryItems = [URLQueryItem(name: "q", value: "\(artist) \(title)")]
        guard let url = comps?.url,
              let body = await getText(url, userAgent: "BitChord", timeout: 8.0),
              let data = body.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let resp = obj["response"] as? [String: Any],
              let sections = resp["sections"] as? [[String: Any]] else { return nil }

        var songUrl: String?
        for section in sections {
            guard (section["type"] as? String) == "song" || (section["type"] as? String) == "top_hit",
                  let hits = section["hits"] as? [[String: Any]] else { continue }
            for hit in hits {
                if (hit["type"] as? String) == "song",
                   let result = hit["result"] as? [String: Any],
                   let u = result["url"] as? String {
                    songUrl = u
                    break
                }
            }
            if songUrl != nil { break }
        }
        guard let pageUrlStr = songUrl, let pageUrl = URL(string: pageUrlStr),
              let html = await getText(pageUrl, userAgent: "BitChord", timeout: 8.0) else { return nil }

        let extracted = extractGeniusHtmlLyrics(html)
        let parsed = LyricsParsers.parsePlain(extracted)
        return parsed.isEmpty ? nil : parsed
    }

    private func extractGeniusHtmlLyrics(_ html: String) -> String {
        let pattern = try! NSRegularExpression(pattern: #"<div[^>]*data-lyrics-container="true"[^>]*>([\s\S]*?)</div>"#, options: [.caseInsensitive])
        let nsRange = NSRange(html.startIndex..<html.endIndex, in: html)
        let matches = pattern.matches(in: html, range: nsRange)
        let chunks = matches.compactMap { m -> String? in
            guard let r = Range(m.range(at: 1), in: html) else { return nil }
            var chunk = String(html[r])
            chunk = chunk.replacingOccurrences(of: "<br>", with: "\n", options: .caseInsensitive)
            chunk = chunk.replacingOccurrences(of: "<br/>", with: "\n", options: .caseInsensitive)
            chunk = chunk.replacingOccurrences(of: "<br />", with: "\n", options: .caseInsensitive)
            let tagRegex = try! NSRegularExpression(pattern: #"<[^>]+>"#)
            let cr = NSRange(chunk.startIndex..<chunk.endIndex, in: chunk)
            chunk = tagRegex.stringByReplacingMatches(in: chunk, range: cr, withTemplate: "")
            return LyricsParsers.decodeHtmlEntities(chunk)
        }
        return chunks.joined(separator: "\n")
    }
}
