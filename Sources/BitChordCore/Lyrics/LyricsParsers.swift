import Foundation

public struct TimedRun: Sendable {
    public let startMs: Int64
    public let endMs: Int64
    public let text: String

    public init(startMs: Int64, endMs: Int64, text: String) {
        self.startMs = startMs
        self.endMs = endMs
        self.text = text
    }
}

public enum LyricsParsers {
    private static let instrumentalMinGapMs: Int64 = 5000

    public static func parseProviderBody(_ raw: String) -> [LyricLine]? {
        guard let unwrapped = unwrap(raw) else { return nil }
        let content = unescapeTtml(unwrapped)
        let lines: [LyricLine]
        if content.range(of: #"<tt(?:\s|>)"#, options: [.regularExpression, .caseInsensitive]) != nil ||
            content.lowercased().contains("http://www.w3.org/ns/ttml") {
            lines = parseTTML(content)
        } else if content.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") {
            lines = []
        } else {
            let enhanced = parseEnhancedLRC(content)
            if !enhanced.isEmpty {
                lines = enhanced
            } else {
                let lrc = parseLRC(content)
                lines = lrc.isEmpty ? parsePlain(content) : lrc
            }
        }
        return lines.contains(where: { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }) ? lines : nil
    }

    // MARK: - Apple TTML Parser (Safe XMLParser, XXE-disabled)

    public static func parseTTML(_ ttml: String) -> [LyricLine] {
        guard let data = ttml.data(using: .utf8) else { return [] }
        let delegate = TTMLParserDelegate()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = false
        parser.delegate = delegate
        guard parser.parse() else { return [] }

        let sorted = delegate.lines.sorted { $0.0.timeMs < $1.0.timeMs }
        let alignments = computeAlignments(agents: sorted.map { $0.1 }, agentTypes: delegate.agentTypes)
        let aligned = sorted.enumerated().map { idx, pair -> LyricLine in
            let l = pair.0
            return LyricLine(
                timeMs: l.timeMs,
                text: l.text,
                words: l.words,
                alignment: alignments[idx],
                sungUntilMs: l.sungUntilMs,
                backgroundText: l.backgroundText,
                backgroundWords: l.backgroundWords,
                isInstrumental: l.isInstrumental
            )
        }
        return insertingInstrumentalGaps(aligned)
    }

    // MARK: - Enhanced LRC Parser

    private static let enhancedLineRegex = try! NSRegularExpression(pattern: #"^\[(\d{1,3}):(\d{2})[.:](\d{2,3})](.*)$"#)
    private static let enhancedWordRegex = try! NSRegularExpression(pattern: #"<(\d{1,3}):(\d{2})[.:](\d{2,3})>([^<]*)"#)

    public static func parseEnhancedLRC(_ lrc: String) -> [LyricLine] {
        struct Row {
            let timeMs: Int64
            let runs: [(Int64, String)]
            let plain: String
        }

        var rows: [Row] = []
        for rawLine in lrc.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
            guard let match = enhancedLineRegex.firstMatch(in: trimmed, range: nsRange),
                  let mR = Range(match.range(at: 1), in: trimmed),
                  let sR = Range(match.range(at: 2), in: trimmed),
                  let fR = Range(match.range(at: 3), in: trimmed),
                  let bodyR = Range(match.range(at: 4), in: trimmed) else {
                continue
            }
            let timeMs = stampMs(String(trimmed[mR]), String(trimmed[sR]), String(trimmed[fR]))
            let body = String(trimmed[bodyR])
            let bodyNS = NSRange(body.startIndex..<body.endIndex, in: body)
            let wordMatches = enhancedWordRegex.matches(in: body, range: bodyNS)
            let runs: [(Int64, String)] = wordMatches.compactMap { wm in
                guard let wmR = Range(wm.range(at: 1), in: body),
                      let wsR = Range(wm.range(at: 2), in: body),
                      let wfR = Range(wm.range(at: 3), in: body),
                      let wtR = Range(wm.range(at: 4), in: body) else { return nil }
                let wMs = stampMs(String(body[wmR]), String(body[wsR]), String(body[wfR]))
                return (wMs, decodeHtmlEntities(String(body[wtR])))
            }
            rows.append(Row(timeMs: timeMs, runs: runs, plain: body.trimmingCharacters(in: .whitespaces)))
        }

        rows.sort { $0.timeMs < $1.timeMs }
        guard rows.contains(where: { !$0.runs.isEmpty }) else { return [] }

        var output: [LyricLine] = []
        for idx in rows.indices {
            let row = rows[idx]
            if row.runs.isEmpty {
                let txt = decodeHtmlEntities(row.plain)
                if !txt.isEmpty {
                    output.append(LyricLine(timeMs: row.timeMs, text: txt))
                }
                continue
            }
            let lineEnd: Int64 = (idx + 1 < rows.count) ? rows[idx + 1].timeMs : (row.runs.last!.0 + 800)
            var timedRuns: [TimedRun] = []
            for i in row.runs.indices {
                let start = row.runs[i].0
                let end = (i + 1 < row.runs.count) ? row.runs[i + 1].0 : lineEnd
                timedRuns.append(TimedRun(startMs: start, endMs: max(start, end), text: row.runs[i].1))
            }
            let words = wordsFromRuns(timedRuns)
            if words.isEmpty { continue }
            output.append(LyricLine(
                timeMs: min(row.timeMs, words[0].startMs),
                text: words.map { $0.text }.joined(separator: " "),
                words: words
            ))
        }
        return insertingInstrumentalGaps(output)
    }

    // MARK: - Standard LRC Parser

    private static let lrcStampRegex = try! NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{2})[.:](\d{2,3})]"#)
    private static let inlineWordStampRegex = try! NSRegularExpression(pattern: #"<\d{1,3}:\d{2}[.:]\d{2,3}>"#)

    public static func parseLRC(_ lrc: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        for rawLine in lrc.components(separatedBy: .newlines) {
            let nsRange = NSRange(rawLine.startIndex..<rawLine.endIndex, in: rawLine)
            let matches = lrcStampRegex.matches(in: rawLine, range: nsRange)
            guard !matches.isEmpty else { continue }

            // Collect contiguous leading stamps
            var contiguous: [NSTextCheckingResult] = [matches[0]]
            for m in matches.dropFirst() {
                let prevEnd = contiguous.last!.range.location + contiguous.last!.range.length
                let gapRange = NSRange(location: prevEnd, length: m.range.location - prevEnd)
                if let swiftGap = Range(gapRange, in: rawLine),
                   rawLine[swiftGap].trimmingCharacters(in: .whitespaces).isEmpty {
                    contiguous.append(m)
                } else {
                    break
                }
            }

            let lastEnd = contiguous.last!.range.location + contiguous.last!.range.length
            let bodyStart = rawLine.index(rawLine.startIndex, offsetBy: lastEnd)
            let body = String(rawLine[bodyStart...])
            let bodyNS = NSRange(body.startIndex..<body.endIndex, in: body)
            let cleanedText = inlineWordStampRegex.stringByReplacingMatches(in: body, range: bodyNS, withTemplate: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            for m in contiguous {
                guard let mR = Range(m.range(at: 1), in: rawLine),
                      let sR = Range(m.range(at: 2), in: rawLine),
                      let fR = Range(m.range(at: 3), in: rawLine) else { continue }
                let timeMs = stampMs(String(rawLine[mR]), String(rawLine[sR]), String(rawLine[fR]))
                lines.append(LyricLine(timeMs: timeMs, text: cleanedText))
            }
        }

        let sorted = lines.sorted { $0.timeMs < $1.timeMs }
        // Drop empty spacer lines unless they act as long instrumental breaks or closing markers
        var filtered: [LyricLine] = []
        for i in sorted.indices {
            let line = sorted[i]
            if line.text.isEmpty {
                if i + 1 < sorted.count && (sorted[i + 1].timeMs - line.timeMs) >= instrumentalMinGapMs {
                    filtered.append(LyricLine(timeMs: line.timeMs, text: "•••", isInstrumental: true))
                }
            } else {
                filtered.append(line)
            }
        }
        return insertingInstrumentalGaps(filtered)
    }

    public static func parsePlain(_ text: String) -> [LyricLine] {
        let lower = text.lowercased()
        if lower.contains("lyrics not found") || lower.contains("lyrics unavailable") {
            return []
        }
        let metaTag = try! NSRegularExpression(pattern: #"^\[[A-Za-z]+:.*\]$"#)
        return text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .filter { line in
                let range = NSRange(line.startIndex..<line.endIndex, in: line)
                return metaTag.firstMatch(in: line, range: range) == nil
            }
            .map { LyricLine(timeMs: 0, text: $0) }
    }

    // MARK: - Shared Helpers

    public static func wordsFromRuns(_ runs: [TimedRun]) -> [LyricWord] {
        var words: [LyricWord] = []
        var bufferText = ""
        var syllables: [LyricSyllable] = []

        func flushWord() {
            let trimmed = bufferText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, let first = syllables.first, let last = syllables.last {
                words.append(LyricWord(
                    startMs: first.startMs,
                    endMs: max(first.startMs, last.endMs),
                    text: trimmed,
                    syllables: syllables
                ))
            }
            bufferText = ""
            syllables = []
        }

        for run in runs {
            if run.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if !bufferText.isEmpty {
                    flushWord()
                }
                continue
            }
            let leadingSpace = run.text.first?.isWhitespace == true
            let trailingSpace = run.text.last?.isWhitespace == true

            if leadingSpace && !bufferText.isEmpty {
                flushWord()
            }

            let cleanToken = run.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanToken.isEmpty {
                bufferText += cleanToken
                syllables.append(LyricSyllable(startMs: run.startMs, endMs: run.endMs, text: cleanToken))
            }

            if trailingSpace {
                flushWord()
            }
        }
        flushWord()
        return words
    }

    public static func insertingInstrumentalGaps(_ lines: [LyricLine]) -> [LyricLine] {
        guard lines.count >= 2 else { return lines }
        var out: [LyricLine] = []
        for i in lines.indices {
            let current = lines[i]
            out.append(current)
            if i + 1 < lines.count {
                let next = lines[i + 1]
                let end = current.sungUntilMs ?? current.words.last?.endMs ?? current.timeMs
                if !current.isInstrumental && !next.isInstrumental && (next.timeMs - end) >= instrumentalMinGapMs {
                    out.append(LyricLine(timeMs: end + 500, text: "•••", isInstrumental: true))
                }
            }
        }
        return out
    }

    private static func stampMs(_ minutes: String, _ seconds: String, _ fraction: String) -> Int64 {
        let m = Int64(minutes) ?? 0
        let s = Int64(seconds) ?? 0
        let f = Int64(fraction) ?? 0
        let fracMs = fraction.count == 3 ? f : f * 10
        return m * 60_000 + s * 1_000 + fracMs
    }

    public static func decodeHtmlEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        return text
            .replacingOccurrences(of: "&#x27;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func unwrap(_ raw: String) -> String? {
        var value = raw.replacingOccurrences(of: "\u{FEFF}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("```") {
            var lines = value.components(separatedBy: .newlines)
            if !lines.isEmpty { lines.removeFirst() }
            if lines.last?.trimmingCharacters(in: .whitespaces) == "```" { lines.removeLast() }
            value = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !value.isEmpty else { return nil }
        if let data = value.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) {
            return extractString(from: json)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return value
    }

    private static func extractString(from json: Any) -> String? {
        if let str = json as? String {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            if (trimmed.hasPrefix("{") || trimmed.hasPrefix("[")),
               let data = trimmed.data(using: .utf8),
               let nested = try? JSONSerialization.jsonObject(with: data) {
                return extractString(from: nested)
            }
            return trimmed
        }
        if let arr = json as? [Any] {
            let joined = arr.compactMap { extractString(from: $0) }.joined(separator: "\n")
            return joined.isEmpty ? nil : joined
        }
        if let dict = json as? [String: Any] {
            if let isErr = dict["isError"] as? Bool, isErr { return nil }
            if let ok = dict["ok"] as? Bool, !ok { return nil }
            let keys = ["ttml", "ttmlContent", "lyrics", "lrc", "content", "text", "plainLyrics", "syncedLyrics", "line", "lines", "lyric", "data", "result", "response"]
            for k in keys {
                if let val = dict[k], let extracted = extractString(from: val), !extracted.isEmpty {
                    return extracted
                }
            }
            if let meta = dict["metadata"] { return extractString(from: meta) }
        }
        return nil
    }

    private static func unescapeTtml(_ value: String) -> String {
        if value.lowercased().contains("&lt;tt") {
            return decodeHtmlEntities(value)
        }
        return value
    }

    private static func computeAlignments(agents: [String?], agentTypes: [String: String]) -> [LyricAlignment] {
        var seenOrder: [String] = []
        for a in agents {
            if let a = a, !seenOrder.contains(a) { seenOrder.append(a) }
        }
        return agents.map { agent in
            guard let agent = agent else { return .leading }
            if let type = agentTypes[agent], type == "other" {
                return .trailing
            }
            if seenOrder.count > 1 && agent == seenOrder.last && agent != seenOrder.first {
                return .trailing
            }
            return .leading
        }
    }
}

// MARK: - TTML XMLParser Delegate

private final class TTMLParserDelegate: NSObject, XMLParserDelegate {
    var agentTypes: [String: String] = [:]
    var lines: [(LyricLine, String?)] = []

    private var inParagraph = false
    private var pBeginMs: Int64 = 0
    private var pEndMs: Int64?
    private var pAgent: String?
    private var pPieces: [TimedRun] = []
    private var bgPieces: [TimedRun] = []

    private var spanStack: [(beginMs: Int64, endMs: Int64, role: String)] = []
    private var currentText = ""

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String]
    ) {
        let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
        if local == "agent" {
            let id = attributeDict["xml:id"] ?? attributeDict["id"] ?? ""
            let type = attributeDict["type"] ?? ""
            if !id.isEmpty && !type.isEmpty { agentTypes[id] = type }
            return
        }
        if local == "p" {
            inParagraph = true
            pBeginMs = parseTime(attributeDict["begin"]) ?? 0
            pEndMs = parseTime(attributeDict["end"])
            pAgent = attributeDict["ttm:agent"] ?? attributeDict["agent"]
            pPieces = []
            bgPieces = []
            spanStack = []
            currentText = ""
            return
        }
        if inParagraph && local == "span" {
            flushText()
            let role = attributeDict["ttm:role"] ?? attributeDict["role"] ?? ""
            let parent = spanStack.last
            let begin = parseTime(attributeDict["begin"]) ?? parent?.beginMs ?? pBeginMs
            let end = parseTime(attributeDict["end"]) ?? parent?.endMs ?? pEndMs ?? begin
            spanStack.append((begin, end, role))
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inParagraph {
            currentText += string
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
        if inParagraph && local == "span" {
            flushText()
            if !spanStack.isEmpty { spanStack.removeLast() }
            return
        }
        if inParagraph && local == "p" {
            flushText()
            inParagraph = false
            let leadWords = LyricsParsers.wordsFromRuns(pPieces)
            let bgWords = LyricsParsers.wordsFromRuns(bgPieces)
            let plainText = leadWords.map { $0.text }.joined(separator: " ")
            if !plainText.isEmpty || !bgWords.isEmpty {
                let startMs = leadWords.first?.startMs ?? bgWords.first?.startMs ?? pBeginMs
                let bgText = bgWords.isEmpty ? nil : bgWords.map { $0.text }.joined(separator: " ")
                let line = LyricLine(
                    timeMs: startMs,
                    text: plainText.isEmpty ? (bgText ?? "") : plainText,
                    words: leadWords,
                    alignment: .leading,
                    sungUntilMs: pEndMs ?? leadWords.last?.endMs,
                    backgroundText: bgText,
                    backgroundWords: bgWords
                )
                lines.append((line, pAgent))
            }
        }
    }

    private func flushText() {
        guard !currentText.isEmpty else { return }
        let text = currentText
        currentText = ""
        let roles = Set(spanStack.map { $0.role })
        if roles.contains("x-translation") || roles.contains("x-roman") { return }
        let active = spanStack.last
        let begin = active?.beginMs ?? pBeginMs
        let end = active?.endMs ?? pEndMs ?? begin
        let run = TimedRun(startMs: begin, endMs: max(begin, end), text: text)
        if roles.contains("x-bg") {
            bgPieces.append(run)
        } else {
            pPieces.append(run)
        }
    }

    private func parseTime(_ raw: String?) -> Int64? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if raw.hasSuffix("s"), let secs = Double(raw.dropLast()) {
            return Int64((secs * 1000.0).rounded())
        }
        let colonParts = raw.split(separator: ":")
        if colonParts.count == 1, let secs = Double(raw) {
            return Int64((secs * 1000.0).rounded())
        }
        if colonParts.count == 2,
           let m = Double(colonParts[0]),
           let s = Double(colonParts[1]) {
            return Int64(((m * 60.0 + s) * 1000.0).rounded())
        }
        if colonParts.count == 3,
           let h = Double(colonParts[0]),
           let m = Double(colonParts[1]),
           let s = Double(colonParts[2]) {
            return Int64(((h * 3600.0 + m * 60.0 + s) * 1000.0).rounded())
        }
        return nil
    }
}
