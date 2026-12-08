import Foundation

/// Recursive & structured InnerTube JSON parser ported from BitChord's `InnertubeParser.kt`.
public enum InnerTubeParser {
    private static let durationRegex = try! NSRegularExpression(pattern: #"^\d{1,2}:\d{2}(:\d{2})?$"#)
    private static let tallyRegex = try! NSRegularExpression(pattern: #"^[\d.,]+[KMB]?\s+(plays?|views?|listeners?)$"#, options: [.caseInsensitive])
    private static let videoWordRegex = try! NSRegularExpression(pattern: #"\bvideos?\b"#, options: [.caseInsensitive])

    private static let typeWords: Set<String> = ["song", "video", "album", "single", "ep", "playlist", "artist", "episode", "podcast"]

    // MARK: - Search

    public struct SearchPage: Sendable {
        public let rows: [SearchResult]
        public let continuation: String?
    }

    public static func parseSearchPage(_ response: [String: Any], includeVideos: Bool = false) -> SearchPage {
        var topResults: [SearchResult] = []
        if !includeVideos {
            for card in collectObjects(in: response, named: "musicCardShelfRenderer") {
                if let song = parseCardShelfSong(card) {
                    topResults.append(.topTrack(song))
                } else if let browse = parseCardShelfBrowse(card) {
                    topResults.append(.browse(browse))
                }
            }
        }

        let rows = collectObjects(in: response, named: "musicResponsiveListItemRenderer")
        var seen = Set<String>()
        var parsed: [SearchResult] = []

        for result in topResults {
            switch result {
            case .topTrack(let song):
                if !song.isVideo && seen.insert("v:\(song.videoId)").inserted {
                    parsed.append(result)
                }
            case .browse(let item):
                if seen.insert("b:\(item.browseId)").inserted {
                    parsed.append(result)
                }
            case .track:
                break
            }
        }

        for renderer in rows {
            if let browse = parseBrowseItem(renderer) {
                if seen.insert("b:\(browse.browseId)").inserted {
                    parsed.append(.browse(browse))
                }
            } else if let song = parseResponsiveListItem(renderer) {
                if song.isVideo == includeVideos && seen.insert("v:\(song.videoId)").inserted {
                    parsed.append(.track(song))
                }
            }
        }

        return SearchPage(rows: parsed, continuation: continuationToken(in: response))
    }

    public static func parseSearchSuggestions(_ response: [String: Any]) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        for renderer in collectObjects(in: response, named: "searchSuggestionRenderer") {
            let q = ((renderer["navigationEndpoint"] as? [String: Any])?["searchEndpoint"] as? [String: Any])?["query"] as? String
                ?? runsText(renderer["suggestion"])
            let trimmed = q.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && seen.insert(trimmed).inserted {
                out.append(trimmed)
            }
        }
        return out
    }

    // MARK: - Home & Explore

    public static func parseHome(_ response: [String: Any]) -> [HomeShelf] {
        let tabs = ((response["contents"] as? [String: Any])?["singleColumnBrowseResultsRenderer"] as? [String: Any])?["tabs"] as? [[String: Any]]
        let sections = (((tabs?.first?["tabRenderer"] as? [String: Any])?["content"] as? [String: Any])?["sectionListRenderer"] as? [String: Any])?["contents"] as? [[String: Any]] ?? []
        return sections.compactMap { section in
            if let carousel = section["musicCarouselShelfRenderer"] as? [String: Any] {
                return parseCarouselShelf(carousel)
            }
            if let plain = section["musicShelfRenderer"] as? [String: Any] {
                return parsePlainShelf(plain)
            }
            return nil
        }
    }

    public static func parseHomeContinuation(_ root: Any) -> [HomeShelf] {
        var shelves: [HomeShelf] = []
        func walk(_ node: Any) {
            if let dict = node as? [String: Any] {
                if let carousel = dict["musicCarouselShelfRenderer"] as? [String: Any],
                   let shelf = parseCarouselShelf(carousel) {
                    shelves.append(shelf)
                }
                if let plain = dict["musicShelfRenderer"] as? [String: Any],
                   let shelf = parsePlainShelf(plain) {
                    shelves.append(shelf)
                }
                for value in dict.values { walk(value) }
            } else if let arr = node as? [Any] {
                for item in arr { walk(item) }
            }
        }
        walk(root)
        return shelves
    }

    public static func parseMoodAndGenres(_ response: [String: Any]) -> [MoodGenreSection] {
        let tabs = ((response["contents"] as? [String: Any])?["singleColumnBrowseResultsRenderer"] as? [String: Any])?["tabs"] as? [[String: Any]]
        let sections = (((tabs?.first?["tabRenderer"] as? [String: Any])?["content"] as? [String: Any])?["sectionListRenderer"] as? [String: Any])?["contents"] as? [[String: Any]] ?? []
        var parsed: [MoodGenreSection] = []
        for section in sections {
            guard let grid = section["gridRenderer"] as? [String: Any] else { continue }
            let title = runsText((grid["header"] as? [String: Any])?["gridHeaderRenderer"].flatMap { ($0 as? [String: Any])?["title"] })
            let rawItems = grid["items"] as? [[String: Any]] ?? []
            let items: [MoodGenre] = rawItems.compactMap { item in
                guard let btn = item["musicNavigationButtonRenderer"] as? [String: Any] else { return nil }
                let endpoint = ((btn["clickCommand"] as? [String: Any])?["browseEndpoint"] as? [String: Any])
                    ?? ((btn["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any])
                guard let ep = endpoint, let browseId = ep["browseId"] as? String else { return nil }
                let label = runsText(btn["buttonText"])
                guard !label.isEmpty else { return nil }
                let stripe = (btn["solid"] as? [String: Any])?["leftStripeColor"] as? Int64
                    ?? ((btn["solid"] as? [String: Any])?["leftStripeColor"] as? NSNumber)?.int64Value
                return MoodGenre(title: label, browseId: browseId, params: ep["params"] as? String, stripeColor: stripe)
            }
            if !title.isEmpty && !items.isEmpty {
                parsed.append(MoodGenreSection(title: title, items: items))
            }
        }
        return parsed.filter { $0.title.caseInsensitiveCompare("For you") != .orderedSame }
    }

    // MARK: - Artist, Album, Playlist, Library

    public static func parseArtistPage(_ response: [String: Any]) -> ArtistPage {
        let tabs = ((response["contents"] as? [String: Any])?["singleColumnBrowseResultsRenderer"] as? [String: Any])?["tabs"] as? [[String: Any]]
        let sections = (((tabs?.first?["tabRenderer"] as? [String: Any])?["content"] as? [String: Any])?["sectionListRenderer"] as? [String: Any])?["contents"] as? [[String: Any]] ?? []

        let header = response["header"] as? [String: Any]
        let artistName = artistHeaderName(header)
        var songs: [Song] = []
        var moreSongsBrowseId: String?
        var shelves: [HomeShelf] = []

        for section in sections {
            if let shelf = section["musicShelfRenderer"] as? [String: Any] {
                let rows = shelf["contents"] as? [[String: Any]] ?? []
                for row in rows {
                    if let r = row["musicResponsiveListItemRenderer"] as? [String: Any],
                       let song = parseResponsiveListItem(r, fallbackArtist: artistName) {
                        songs.append(song)
                    }
                }
                if moreSongsBrowseId == nil {
                    let runs = (shelf["title"] as? [String: Any])?["runs"] as? [[String: Any]]
                    moreSongsBrowseId = ((runs?.first?["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any])?["browseId"] as? String
                }
            }
            if let carousel = section["musicCarouselShelfRenderer"] as? [String: Any],
               let parsed = parseCarouselShelf(carousel) {
                shelves.append(parsed)
            }
        }

        return ArtistPage(
            songs: songs,
            moreSongsBrowseId: moreSongsBrowseId,
            shelves: shelves,
            thumbnailUrl: artistThumbnail(header),
            name: artistName,
            description: parseDescription(response),
            subscriberCountText: subscriberCount(header),
            monthlyListenerCount: monthlyListeners(header),
            subscription: subscriptionState(header),
            radio: headerWatchTarget(header, button: "startRadioButton"),
            shuffle: headerWatchTarget(header, button: "playButton")
        )
    }

    public static func parseBrowseDetailPage(_ response: [String: Any]) -> BrowseDetailPage {
        let header = parseBrowseHeader(response)
        let fallbackArtist = header?.subtitle.components(separatedBy: " • ").first?.trimmingCharacters(in: .whitespaces)
        let songs = collectSongsDeep(in: response, fallbackArtist: fallbackArtist)
        return BrowseDetailPage(
            header: header,
            songs: songs,
            description: parseDescription(response),
            albumPlaylistId: parseAlbumPlaylistId(response),
            continuation: continuationToken(in: response)
        )
    }

    public static func parseTwoRowItemsDeep(_ root: Any) -> [ShelfItem] {
        collectObjects(in: root, named: "musicTwoRowItemRenderer").compactMap { parseTwoRowItem($0) }
    }

    public static func collectSongsDeep(in root: Any, fallbackArtist: String? = nil) -> [Song] {
        var ordered: [Song] = []
        var seen = Set<String>()
        for renderer in collectObjects(in: root, named: "musicResponsiveListItemRenderer") {
            if let song = parseResponsiveListItem(renderer, fallbackArtist: fallbackArtist),
               seen.insert(song.videoId).inserted {
                ordered.append(song)
            }
        }
        return ordered
    }

    public static func parseWatchQueue(_ root: Any, preferAudio: Bool = true) -> [Song] {
        var replacements: [String: [String: Any]] = [:]
        var dropped = Set<String>()
        if preferAudio {
            for wrapper in collectObjects(in: root, named: "playlistPanelVideoWrapperRenderer") {
                var halves: [[String: Any]] = []
                if let primary = (wrapper["primaryRenderer"] as? [String: Any])?["playlistPanelVideoRenderer"] as? [String: Any] {
                    halves.append(primary)
                }
                for c in wrapper["counterpart"] as? [[String: Any]] ?? [] {
                    if let cr = (c["counterpartRenderer"] as? [String: Any])?["playlistPanelVideoRenderer"] as? [String: Any] {
                        halves.append(cr)
                    }
                }
                guard let primary = halves.first, let primaryId = primary["videoId"] as? String else { continue }
                if let audio = halves.first(where: { musicVideoType($0) == "MUSIC_VIDEO_TYPE_ATV" }) {
                    replacements[primaryId] = audio
                    for h in halves {
                        if let hid = h["videoId"] as? String, hid != primaryId {
                            dropped.insert(hid)
                        }
                    }
                }
            }
        }

        var songs: [Song] = []
        var seen = Set<String>()
        for renderer in collectObjects(in: root, named: "playlistPanelVideoRenderer") {
            guard let id = renderer["videoId"] as? String, !dropped.contains(id) else { continue }
            let chosen = replacements[id] ?? renderer
            if let song = parsePanelSong(chosen), seen.insert(song.videoId).inserted {
                songs.append(song)
            }
        }
        return songs
    }

    // MARK: - Account & Lyrics

    public static func parseAccount(_ response: Any) -> Account? {
        guard let header = collectObjects(in: response, named: "activeAccountHeaderRenderer").first else { return nil }
        let name = runsText(header["accountName"])
        guard !name.isEmpty else { return nil }
        let email = [
            runsText(header["email"]),
            (header["email"] as? [String: Any])?["simpleText"] as? String ?? "",
            runsText(header["channelHandle"])
        ].first { !$0.isEmpty } ?? ""
        let thumb = bestThumbnail((header["accountPhoto"] as? [String: Any])?["thumbnails"] as? [[String: Any]])
        return Account(name: name, email: email, thumbnailUrl: thumb)
    }

    public static func parseTimedLyrics(_ page: [String: Any]) -> [LyricLine]? {
        guard let data = findArray(in: page, named: "timedLyricsData") as? [[String: Any]] else { return nil }
        let lines: [LyricLine] = data.compactMap { line in
            guard let text = (line["lyricLine"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty,
                  let cue = line["cueRange"] as? [String: Any],
                  let startStr = cue["startTimeMilliseconds"] as? String,
                  let start = Int64(startStr) else { return nil }
            let end = (cue["endTimeMilliseconds"] as? String).flatMap(Int64.init)
            return LyricLine(timeMs: start, text: text, sungUntilMs: end)
        }.sorted { $0.timeMs < $1.timeMs }
        return lines.isEmpty ? nil : lines
    }

    public static func parsePlainLyrics(_ page: [String: Any]) -> [LyricLine]? {
        guard let shelf = collectObjects(in: page, named: "musicDescriptionShelfRenderer").first else { return nil }
        let text = youtubeStrings(in: shelf["description"]).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { LyricLine(timeMs: 0, text: $0) }
        return lines.isEmpty ? nil : lines
    }

    public static func parseTranscriptLyrics(_ response: [String: Any]) -> [LyricLine]? {
        let cues = collectObjects(in: response, named: "transcriptCueRenderer")
        let lines: [LyricLine] = cues.compactMap { cue in
            guard let start = (cue["startOffsetMs"] as? NSNumber)?.int64Value ?? (cue["startOffsetMs"] as? String).flatMap(Int64.init) else {
                return nil
            }
            let text = youtubeStrings(in: cue["cue"]).joined()
                .trimmingCharacters(in: CharacterSet(charactersIn: " \n♪"))
            guard !text.isEmpty else { return nil }
            return LyricLine(timeMs: start, text: text)
        }.sorted { $0.timeMs < $1.timeMs }
        return lines.isEmpty ? nil : lines
    }

    // MARK: - Helpers & Low-level Renderers

    public static func continuationToken(in root: Any) -> String? {
        if let dict = root as? [String: Any] {
            if let next = dict["nextContinuationData"] as? [String: Any],
               let tok = next["continuation"] as? String {
                return tok
            }
            if let cont = dict["continuationEndpoint"] as? [String: Any],
               let cmd = cont["continuationCommand"] as? [String: Any],
               let tok = cmd["token"] as? String {
                return tok
            }
            for v in dict.values {
                if let tok = continuationToken(in: v) { return tok }
            }
        } else if let arr = root as? [Any] {
            for item in arr {
                if let tok = continuationToken(in: item) { return tok }
            }
        }
        return nil
    }

    public static func collectObjects(in root: Any, named name: String) -> [[String: Any]] {
        var out: [[String: Any]] = []
        func walk(_ node: Any) {
            if let dict = node as? [String: Any] {
                if let target = dict[name] as? [String: Any] {
                    out.append(target)
                }
                for v in dict.values { walk(v) }
            } else if let arr = node as? [Any] {
                for item in arr { walk(item) }
            }
        }
        walk(root)
        return out
    }

    public static func youtubeStrings(in node: Any?) -> [String] {
        guard let node = node else { return [] }
        if let str = node as? String { return [str] }
        if let arr = node as? [Any] { return arr.flatMap { youtubeStrings(in: $0) } }
        if let dict = node as? [String: Any] {
            if let t = dict["text"] as? String { return [t] }
            if let st = dict["simpleText"] as? String { return [st] }
            return dict.values.flatMap { youtubeStrings(in: $0) }
        }
        return []
    }

    private static func findArray(in node: Any, named name: String) -> [Any]? {
        if let dict = node as? [String: Any] {
            if let arr = dict[name] as? [Any] { return arr }
            for v in dict.values {
                if let found = findArray(in: v, named: name) { return found }
            }
        } else if let arr = node as? [Any] {
            for item in arr {
                if let found = findArray(in: item, named: name) { return found }
            }
        }
        return nil
    }

    private static func parseCarouselShelf(_ carousel: [String: Any]) -> HomeShelf? {
        let header = (carousel["header"] as? [String: Any])?["musicCarouselShelfBasicHeaderRenderer"] as? [String: Any]
        let title = runsText(header?["title"])
        let strapline = runsText(header?["strapline"])
        let contents = carousel["contents"] as? [[String: Any]] ?? []
        let parsed: [ShelfItem] = contents.compactMap { item in
            if let twoRow = item["musicTwoRowItemRenderer"] as? [String: Any] {
                return parseTwoRowItem(twoRow)
            }
            if let resp = item["musicResponsiveListItemRenderer"] as? [String: Any] {
                if let song = parseResponsiveListItem(resp) {
                    return ShelfItem(title: song.title, subtitle: song.artist, thumbnailUrl: song.thumbnailUrl, videoId: song.videoId, browseId: nil, isVideo: song.isVideo)
                }
                return parseArtistRow(resp)
            }
            return nil
        }
        guard !parsed.isEmpty else { return nil }
        let shelfTitle = title.isEmpty ? "For you" : title
        let fromList = contents.first?["musicResponsiveListItemRenderer"] != nil
        let moreEp = ((header?["moreContentButton"] as? [String: Any])?["buttonRenderer"] as? [String: Any])?["navigationEndpoint"] as? [String: Any]
        let browseEp = moreEp?["browseEndpoint"] as? [String: Any]
        return HomeShelf(
            title: shelfTitle,
            items: parsed,
            subtitle: strapline,
            moreBrowseId: browseEp?["browseId"] as? String,
            moreParams: browseEp?["params"] as? String,
            layout: HomeShelf.layoutFor(title: shelfTitle, items: parsed, fromList: fromList)
        )
    }

    private static func parsePlainShelf(_ shelf: [String: Any]) -> HomeShelf? {
        let title = runsText(shelf["title"])
        let contents = shelf["contents"] as? [[String: Any]] ?? []
        let items = contents.compactMap { parseResponsiveListItem($0["musicResponsiveListItemRenderer"] as? [String: Any]) }
            .map { ShelfItem(title: $0.title, subtitle: $0.artist, thumbnailUrl: $0.thumbnailUrl, videoId: $0.videoId, browseId: nil, isVideo: $0.isVideo) }
        guard !items.isEmpty else { return nil }
        let shelfTitle = title.isEmpty ? "For you" : title
        return HomeShelf(title: shelfTitle, items: items, layout: HomeShelf.layoutFor(title: shelfTitle, items: items, fromList: true))
    }

    private static func parseTwoRowItem(_ renderer: [String: Any]) -> ShelfItem? {
        let title = runsText(renderer["title"])
        guard !title.isEmpty else { return nil }
        let subtitle = runsText(renderer["subtitle"])
        let thumbnails = (((renderer["thumbnailRenderer"] as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any])?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
        let nav = renderer["navigationEndpoint"] as? [String: Any]
        let videoId = (nav?["watchEndpoint"] as? [String: Any])?["videoId"] as? String
        let browseEp = nav?["browseEndpoint"] as? [String: Any]
        let browseId = browseEp?["browseId"] as? String
        let params = browseEp?["params"] as? String
        guard videoId != nil || browseId != nil else { return nil }
        let isVideo = (videoId != nil && browseId == nil && isWidescreen(thumbnails))
        return ShelfItem(
            title: title,
            subtitle: subtitle,
            thumbnailUrl: bestThumbnail(thumbnails),
            videoId: videoId,
            browseId: browseId,
            params: params,
            isVideo: isVideo
        )
    }

    private static func parseArtistRow(_ renderer: [String: Any]) -> ShelfItem? {
        guard let browseEp = (renderer["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any],
              let browseId = browseEp["browseId"] as? String else { return nil }
        let columns = renderer["flexColumns"] as? [[String: Any]] ?? []
        let title = runsText((columns.first?["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"])
        guard !title.isEmpty else { return nil }
        let subtitle = columns.count > 1 ? runsText((columns[1]["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"]) : ""
        let thumb = bestThumbnail((((renderer["thumbnail"] as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any])?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]])
        return ShelfItem(title: title, subtitle: subtitle, thumbnailUrl: thumb, videoId: nil, browseId: browseId)
    }

    private static func parseBrowseItem(_ renderer: [String: Any]) -> BrowseItem? {
        guard let endpoint = (renderer["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any],
              let browseId = endpoint["browseId"] as? String else { return nil }
        let pageType = ((endpoint["browseEndpointContextSupportedConfigs"] as? [String: Any])?["browseEndpointContextMusicConfig"] as? [String: Any])?["pageType"] as? String ?? ""
        let columns = renderer["flexColumns"] as? [[String: Any]] ?? []
        let title = runsText((columns.first?["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"])
        guard !title.isEmpty else { return nil }
        let subtitle = columns.count > 1 ? runsText((columns[1]["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"]) : ""
        if matches(videoWordRegex, in: title) || matches(videoWordRegex, in: subtitle) { return nil }
        let thumb = bestThumbnail((((renderer["thumbnail"] as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any])?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]])
        let type: BrowseType
        if pageType.contains("ALBUM") { type = .album }
        else if pageType.contains("ARTIST") { type = .artist }
        else if pageType.contains("PLAYLIST") { type = .playlist }
        else { type = .other }
        return BrowseItem(browseId: browseId, title: title, subtitle: subtitle, thumbnailUrl: thumb, type: type)
    }

    private static func parseResponsiveListItem(_ renderer: [String: Any]?, fallbackArtist: String? = nil) -> Song? {
        guard let renderer = renderer else { return nil }
        let overlayWatch = ((((renderer["overlay"] as? [String: Any])?["musicItemThumbnailOverlayRenderer"] as? [String: Any])?["content"] as? [String: Any])?["musicPlayButtonRenderer"] as? [String: Any])?["playNavigationEndpoint"] as? [String: Any]
        guard let videoId = (renderer["playlistItemData"] as? [String: Any])?["videoId"] as? String
            ?? (overlayWatch?["watchEndpoint"] as? [String: Any])?["videoId"] as? String else {
            return nil
        }

        let columns = renderer["flexColumns"] as? [[String: Any]] ?? []
        let title = runsText((columns.first?["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"])
        guard !title.isEmpty else { return nil }

        let subRuns = ((columns.count > 1 ? columns[1]["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any] : nil)?["text"] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
        let subtitle = subRuns.compactMap { $0["text"] as? String }.joined()
        let parts = subtitle.components(separatedBy: " • ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }

        var duration = parts.last(where: { matches(durationRegex, in: $0) })
        if duration == nil {
            let fixed = renderer["fixedColumns"] as? [[String: Any]] ?? []
            for col in fixed {
                let text = runsText((col["musicResponsiveListItemFixedColumnRenderer"] as? [String: Any])?["text"])
                if matches(durationRegex, in: text) {
                    duration = text
                    break
                }
            }
        }

        let rowType = parts.first(where: { typeWords.contains($0.lowercased()) })?.lowercased()
        let plainArtist = parts.first(where: { !matches(durationRegex, in: $0) && !typeWords.contains($0.lowercased()) && !matches(tallyRegex, in: $0) })

        let allRuns = columns.flatMap { (($0["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"] as? [String: Any])?["runs"] as? [[String: Any]] ?? [] }
        let credits = extractCredits(from: allRuns)

        let thumbnails = (((renderer["thumbnail"] as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any])?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
        let isExplicit = !collectObjects(in: renderer, named: "musicInlineBadgeRenderer").isEmpty
        let setVideoId = (renderer["playlistItemData"] as? [String: Any])?["playlistSetVideoId"] as? String

        return Song(
            videoId: videoId,
            title: title,
            artist: credits.artistName ?? plainArtist ?? fallbackArtist ?? "Unknown artist",
            thumbnailUrl: bestThumbnail(thumbnails),
            durationText: duration,
            artistId: credits.artistId,
            artists: credits.artists,
            albumId: credits.albumId,
            albumName: credits.albumName,
            isVideo: rowType == "video" || (rowType != "episode" && isWidescreen(thumbnails)),
            setVideoId: setVideoId,
            isExplicit: isExplicit
        )
    }

    private static func parseCardShelfSong(_ card: [String: Any]) -> Song? {
        let onTap = card["onTap"] as? [String: Any]
        guard let videoId = (onTap?["watchEndpoint"] as? [String: Any])?["videoId"] as? String else { return nil }
        let title = runsText(card["title"])
        guard !title.isEmpty else { return nil }
        let subRuns = (card["subtitle"] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
        let credits = extractCredits(from: subRuns)
        let parts = subRuns.compactMap { $0["text"] as? String }.joined().components(separatedBy: " • ")
        let duration = parts.last(where: { matches(durationRegex, in: $0.trimmingCharacters(in: .whitespaces)) })?.trimmingCharacters(in: .whitespaces)
        let thumbs = ((card["thumbnail"] as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any])?["thumbnail"] as? [String: Any]
        let thumbArr = thumbs?["thumbnails"] as? [[String: Any]]
        return Song(
            videoId: videoId,
            title: title,
            artist: credits.artistName ?? parts.first(where: { !typeWords.contains($0.lowercased()) }) ?? "Unknown artist",
            thumbnailUrl: bestThumbnail(thumbArr),
            durationText: duration,
            artistId: credits.artistId,
            artists: credits.artists,
            albumId: credits.albumId,
            albumName: credits.albumName,
            isVideo: isWidescreen(thumbArr)
        )
    }

    private static func parseCardShelfBrowse(_ card: [String: Any]) -> BrowseItem? {
        guard let browseEp = (card["onTap"] as? [String: Any])?["browseEndpoint"] as? [String: Any],
              let browseId = browseEp["browseId"] as? String else { return nil }
        let title = runsText(card["title"])
        guard !title.isEmpty else { return nil }
        let subtitle = runsText(card["subtitle"])
        let pageType = ((browseEp["browseEndpointContextSupportedConfigs"] as? [String: Any])?["browseEndpointContextMusicConfig"] as? [String: Any])?["pageType"] as? String ?? ""
        let thumbs = (((card["thumbnail"] as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any])?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
        let type: BrowseType
        if pageType.contains("ARTIST") { type = .artist }
        else if pageType.contains("ALBUM") { type = .album }
        else if pageType.contains("PLAYLIST") { type = .playlist }
        else { type = .other }
        return BrowseItem(browseId: browseId, title: title, subtitle: subtitle, thumbnailUrl: bestThumbnail(thumbs), type: type)
    }

    private static func parsePanelSong(_ renderer: [String: Any]) -> Song? {
        guard let videoId = renderer["videoId"] as? String else { return nil }
        let title = runsText(renderer["title"])
        guard !title.isEmpty else { return nil }
        let bylineRuns = (renderer["longBylineText"] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
        let artistParts = bylineRuns.compactMap { $0["text"] as? String }.prefix(while: { !$0.contains("•") })
        let artist = artistParts.joined().trimmingCharacters(in: .whitespaces)
        let credits = extractCredits(from: bylineRuns)
        let thumbs = (renderer["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
        return Song(
            videoId: videoId,
            title: title,
            artist: artist.isEmpty ? (credits.artistName ?? "Unknown artist") : artist,
            thumbnailUrl: bestThumbnail(thumbs),
            durationText: runsText(renderer["lengthText"]).nilIfEmpty,
            artistId: credits.artistId,
            artists: credits.artists,
            albumId: credits.albumId,
            albumName: credits.albumName,
            isVideo: bylineRuns.contains { ($0["text"] as? String)?.localizedCaseInsensitiveContains("views") == true }
        )
    }

    private static func parseBrowseHeader(_ root: Any) -> BrowseHeader? {
        let names = ["musicResponsiveHeaderRenderer", "musicDetailHeaderRenderer", "musicEditablePlaylistDetailHeaderRenderer"]
        var header: [String: Any]?
        for name in names {
            if let found = collectObjects(in: root, named: name).first {
                header = found
                break
            }
        }
        guard let h = header else { return nil }
        let title = runsText(h["title"])
        guard !title.isEmpty else { return nil }
        let creditLines = ["straplineTextOne", "subtitle", "secondSubtitle"]
            .map { runsText(h[$0]) }
            .filter { !$0.isEmpty }
        let thumb = bestThumbnail(((collectObjects(in: h, named: "musicThumbnailRenderer").first?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]))
        return BrowseHeader(title: title, subtitle: creditLines.joined(separator: " • "), thumbnailUrl: thumb)
    }

    private static func parseAlbumPlaylistId(_ root: [String: Any]) -> String? {
        for btn in collectObjects(in: root, named: "musicPlayButtonRenderer") {
            let ep = (btn["playNavigationEndpoint"] as? [String: Any]) ?? (btn["navigationEndpoint"] as? [String: Any])
            if let pid = (ep?["watchPlaylistEndpoint"] as? [String: Any])?["playlistId"] as? String
                ?? (ep?["watchEndpoint"] as? [String: Any])?["playlistId"] as? String {
                return pid
            }
        }
        return nil
    }

    private static func parseDescription(_ root: Any) -> String? {
        if let shelf = collectObjects(in: root, named: "musicDescriptionShelfRenderer").first {
            let text = runsText(shelf["description"])
            if !text.isEmpty { return text }
        }
        return nil
    }

    private static func artistHeaderName(_ header: [String: Any]?) -> String? {
        guard let h = header else { return nil }
        let renderer = (h["musicImmersiveHeaderRenderer"] as? [String: Any]) ?? (h["musicVisualHeaderRenderer"] as? [String: Any])
        return runsText(renderer?["title"]).nilIfEmpty
    }

    private static func artistThumbnail(_ header: [String: Any]?) -> String? {
        guard let h = header else { return nil }
        let thumbs = (collectObjects(in: h, named: "musicThumbnailRenderer").first?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
        return bestThumbnail(thumbs)
    }

    private static func subscriberCount(_ header: [String: Any]?) -> String? {
        let imm = header?["musicImmersiveHeaderRenderer"] as? [String: Any]
        let b2 = (imm?["subscriptionButton2"] as? [String: Any])?["subscribeButtonRenderer"] as? [String: Any]
        let b1 = (imm?["subscriptionButton"] as? [String: Any])?["subscribeButtonRenderer"] as? [String: Any]
        return runsText(b2?["subscriberCountWithSubscribeText"]).nilIfEmpty
            ?? runsText(b1?["longSubscriberCountText"]).nilIfEmpty
            ?? runsText(b1?["shortSubscriberCountText"]).nilIfEmpty
    }

    private static func monthlyListeners(_ header: [String: Any]?) -> String? {
        let imm = header?["musicImmersiveHeaderRenderer"] as? [String: Any]
        return runsText(imm?["monthlyListenerCount"]).nilIfEmpty
    }

    private static func subscriptionState(_ header: [String: Any]?) -> SubscriptionState? {
        let imm = header?["musicImmersiveHeaderRenderer"] as? [String: Any]
        let buttons = [
            (imm?["subscriptionButton2"] as? [String: Any])?["subscribeButtonRenderer"] as? [String: Any],
            (imm?["subscriptionButton"] as? [String: Any])?["subscribeButtonRenderer"] as? [String: Any]
        ].compactMap { $0 }
        for btn in buttons {
            guard let subscribed = btn["subscribed"] as? Bool,
                  let channelId = btn["channelId"] as? String else { continue }
            return SubscriptionState(channelId: channelId, subscribed: subscribed)
        }
        return nil
    }

    private static func headerWatchTarget(_ header: [String: Any]?, button: String) -> WatchTarget? {
        let imm = header?["musicImmersiveHeaderRenderer"] as? [String: Any]
        guard let ep = (((imm?[button] as? [String: Any])?["buttonRenderer"] as? [String: Any])?["navigationEndpoint"] as? [String: Any])?["watchEndpoint"] as? [String: Any],
              let pid = ep["playlistId"] as? String else { return nil }
        return WatchTarget(
            playlistId: pid,
            videoId: ep["videoId"] as? String,
            params: (ep["params"] as? String)?.removingPercentEncoding
        )
    }

    private static func extractCredits(from runs: [[String: Any]]) -> (artistName: String?, artistId: String?, artists: [ArtistRef], albumId: String?, albumName: String?) {
        var artists: [ArtistRef] = []
        var albumId: String?
        var albumName: String?
        for run in runs {
            guard let text = run["text"] as? String, !text.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            let browseEp = (run["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any]
            guard let bid = browseEp?["browseId"] as? String else { continue }
            let pageType = ((browseEp?["browseEndpointContextSupportedConfigs"] as? [String: Any])?["browseEndpointContextMusicConfig"] as? [String: Any])?["pageType"] as? String ?? ""
            if pageType.contains("ALBUM") {
                if albumId == nil { albumId = bid; albumName = text }
            } else if pageType.contains("ARTIST") || bid.hasPrefix("UC") {
                if !artists.contains(where: { $0.browseId == bid }) {
                    artists.append(ArtistRef(name: text, browseId: bid))
                }
            }
        }
        let artistName = artists.isEmpty ? nil : artists.map { $0.name }.joined(separator: ", ")
        return (artistName, artists.first?.browseId, artists, albumId, albumName)
    }

    private static func musicVideoType(_ renderer: [String: Any]) -> String? {
        ((((renderer["navigationEndpoint"] as? [String: Any])?["watchEndpoint"] as? [String: Any])?["watchEndpointMusicSupportedConfigs"] as? [String: Any])?["watchEndpointMusicConfig"] as? [String: Any])?["musicVideoType"] as? String
    }

    private static func runsText(_ node: Any?) -> String {
        guard let dict = node as? [String: Any] else { return "" }
        if let simple = dict["simpleText"] as? String { return simple }
        if let runs = dict["runs"] as? [[String: Any]] {
            return runs.compactMap { $0["text"] as? String }.joined()
        }
        return ""
    }

    private static func bestThumbnail(_ thumbs: [[String: Any]]?) -> String? {
        guard let thumbs = thumbs, !thumbs.isEmpty else { return nil }
        return thumbs.max { a, b in
            let wa = (a["width"] as? Int) ?? 0
            let wb = (b["width"] as? Int) ?? 0
            return wa < wb
        }?["url"] as? String
    }

    private static func isWidescreen(_ thumbs: [[String: Any]]?) -> Bool {
        guard let last = thumbs?.last,
              let w = last["width"] as? Int,
              let h = last["height"] as? Int, h > 0 else { return false }
        return Double(w) / Double(h) > 1.35
    }

    private static func matches(_ regex: NSRegularExpression, in str: String) -> Bool {
        let r = NSRange(str.startIndex..<str.endIndex, in: str)
        return regex.firstMatch(in: str, range: r) != nil
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
