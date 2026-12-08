import Foundation

public enum LyricAlignment: String, Codable, Sendable {
    case leading
    case trailing
}

public struct LyricSyllable: Codable, Hashable, Sendable {
    public let startMs: Int64
    public let endMs: Int64
    public let text: String

    public init(startMs: Int64, endMs: Int64, text: String) {
        self.startMs = startMs
        self.endMs = endMs
        self.text = text
    }
}

public struct LyricWord: Codable, Hashable, Sendable {
    public let startMs: Int64
    public let endMs: Int64
    public let text: String
    public let syllables: [LyricSyllable]

    public init(startMs: Int64, endMs: Int64, text: String, syllables: [LyricSyllable] = []) {
        self.startMs = startMs
        self.endMs = endMs
        self.text = text
        self.syllables = syllables
    }
}

public struct LyricLine: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let timeMs: Int64
    public let text: String
    public let words: [LyricWord]
    public let alignment: LyricAlignment
    public let sungUntilMs: Int64?
    public let backgroundText: String?
    public let backgroundWords: [LyricWord]
    public let isInstrumental: Bool

    public var isWordSynced: Bool {
        !words.isEmpty
    }

    public init(
        timeMs: Int64,
        text: String,
        words: [LyricWord] = [],
        alignment: LyricAlignment = .leading,
        sungUntilMs: Int64? = nil,
        backgroundText: String? = nil,
        backgroundWords: [LyricWord] = [],
        isInstrumental: Bool = false,
        id: String? = nil
    ) {
        self.timeMs = timeMs
        self.text = text
        self.words = words
        self.alignment = alignment
        self.sungUntilMs = sungUntilMs
        self.backgroundText = backgroundText
        self.backgroundWords = backgroundWords
        self.isInstrumental = isInstrumental
        self.id = id ?? "\(timeMs)_\(text.hashValue)"
    }
}

public enum LyricsSource: String, Codable, CaseIterable, Identifiable, Sendable {
    case lrcRed = "LRC_RED"
    case biniLyrics = "BINI_LYRICS"
    case betterLyrics = "BETTER_LYRICS"
    case betterLyricsPortato = "BETTER_LYRICS_PORTATO"
    case lyricsPlus = "LYRICS_PLUS"
    case unison = "UNISON"
    case youtubeTranscript = "YOUTUBE_TRANSCRIPT"
    case youtubeMusic = "YOUTUBE_MUSIC"
    case kugou = "KUGOU"
    case lrcLib = "LRCLIB"
    case genius = "GENIUS"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .lrcRed: return "lrc.red"
        case .biniLyrics: return "BiniLyrics"
        case .betterLyrics: return "BetterLyrics"
        case .betterLyricsPortato: return "BetterLyrics Portato"
        case .lyricsPlus: return "LyricsPlus"
        case .unison: return "Unison"
        case .youtubeTranscript: return "YouTube captions"
        case .youtubeMusic: return "YouTube Music"
        case .kugou: return "KuGou"
        case .lrcLib: return "LRCLIB"
        case .genius: return "Genius"
        }
    }

    public var detail: String {
        switch self {
        case .lrcRed: return "Apple timings by recording, syllable by syllable"
        case .biniLyrics: return "The same Apple timings, matched on the recording itself"
        case .betterLyrics: return "Apple Music timings, word by word"
        case .betterLyricsPortato: return "QQ Music karaoke timings through BetterLyrics"
        case .lyricsPlus: return "Syllable by syllable, on community mirrors"
        case .unison: return "Contributed by listeners, so it has what nobody licensed"
        case .youtubeTranscript: return "Timed captions matched to the exact playing video"
        case .youtubeMusic: return "Timed lyrics from the playing video's Lyrics tab"
        case .kugou: return "Whole lines, strong outside the English catalogue"
        case .lrcLib: return "Whole lines only, and always up"
        case .genius: return "Plain text fallback, massive web catalogue"
        }
    }

    public var wordSynced: Bool {
        switch self {
        case .lrcRed, .biniLyrics, .betterLyrics, .betterLyricsPortato, .lyricsPlus, .unison:
            return true
        case .youtubeTranscript, .youtubeMusic, .kugou, .lrcLib, .genius:
            return false
        }
    }

    public static var offered: [LyricsSource] {
        allCases
    }
}

public enum LyricsQueryCleaner {
    private static let creditPatterns: [NSRegularExpression] = {
        let patterns = [
            #"\s*[(\[]\s*(feat|ft|featuring|with)\b[^)\]]*[)\]]"#,
            #"\s+(feat|ft|featuring)\.?\s+.*$"#,
            #"\s*[(\[]\s*(official\s*)?(music\s*)?(video|audio|visuali[sz]er|lyrics?\s*video|lyrics?|m/?v|hd|hq|4k|full\s*song)\s*[)\]]"#,
            #"\s*[(\[]\s*official\s*[)\]]"#
        ]
        return patterns.compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
    }()

    private static let whitespacePattern = try! NSRegularExpression(pattern: #"\s+"#)

    public static func cleanTitle(_ title: String) -> String {
        var name = title
        for regex in creditPatterns {
            let range = NSRange(name.startIndex..<name.endIndex, in: name)
            name = regex.stringByReplacingMatches(in: name, range: range, withTemplate: " ")
        }
        let wsRange = NSRange(name.startIndex..<name.endIndex, in: name)
        name = whitespacePattern.stringByReplacingMatches(in: name, range: wsRange, withTemplate: " ")
        let trimmed = name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ",-–—"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? title.trimmingCharacters(in: .whitespacesAndNewlines) : trimmed
    }

    public static func cleanArtist(_ artist: String) -> String {
        let stripped: String
        if artist.hasSuffix(" - Topic") {
            stripped = String(artist.dropLast(" - Topic".count))
        } else {
            stripped = artist
        }
        let trimmed = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? artist.trimmingCharacters(in: .whitespacesAndNewlines) : trimmed
    }
}
