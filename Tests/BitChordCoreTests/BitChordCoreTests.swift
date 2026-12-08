import XCTest
@testable import BitChordCore

final class BitChordCoreTests: XCTestCase {
    func testArtworkSizingAndDuration() {
        let googleUrl = "https://lh3.googleusercontent.com/abc=w120-h120-l90-rj"
        XCTAssertEqual(
            ArtworkURL.sized(googleUrl, px: ArtworkSize.playerPx),
            "https://lh3.googleusercontent.com/abc=w1200-h1200-l90-rj"
        )

        let ytThumb = "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg?sqp=123"
        XCTAssertEqual(
            ArtworkURL.sized(ytThumb, px: ArtworkSize.playerPx),
            "https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg"
        )
        XCTAssertEqual(
            ArtworkURL.youtubeFallback("https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg"),
            "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg"
        )
        XCTAssertEqual(ArtworkURL.durationMillis("3:45"), 225_000)
        XCTAssertEqual(ArtworkURL.durationMillis("1:02:03"), 3_723_000)
    }

    func testQueueTimelineThreeTiersAndJumpOrder() {
        let s1 = Song(videoId: "1", title: "One", artist: "A")
        let s2 = Song(videoId: "2", title: "Two", artist: "A")
        let s3 = Song(videoId: "3", title: "Three", artist: "A")
        let u1 = Song(videoId: "u1", title: "User1", artist: "B")

        let source = QueueSource(title: "Album", type: .browse, id: "MPREb_1")
        let ctx = QueueTimeline.buildContextQueue(
            currentTimeline: [],
            currentIndex: -1,
            newContextSongs: [s1, s2, s3],
            selectedIndex: 1,
            source: source
        )
        XCTAssertEqual(ctx.startIndex, 1)
        XCTAssertEqual(ctx.timeline.map(\.videoId), ["1", "2", "3"])

        let withUser = QueueTimeline.insertingPlayNext(timeline: ctx.timeline, currentIndex: 1, songs: [u1])
        XCTAssertEqual(withUser.map(\.videoId), ["1", "2", "u1", "3"])
        XCTAssertEqual(withUser[2].queueTier, .userQueue)

        // Jump to context track "3" (index 3) skips "u1" (index 2) -> "u1" pins right after target "3"
        let plan = QueueTimeline.computeJumpOrder(timeline: withUser, currentIndex: 1, targetIndex: 3)
        XCTAssertFalse(plan.isPureSeek)
        XCTAssertEqual(plan.newOrderIndices, [0, 1, 3, 2])
        XCTAssertEqual(plan.newTargetIndex, 2)
    }

    func testEqualizerCurvesAndPresets() {
        let flat = EqCurve.flat
        XCTAssertEqual(flat.preampDb, 0, accuracy: 0.001)

        let bass = EqCurve.manual(EqualizerPreset.bassBoost.bandsDb)
        XCTAssertLessThan(bass.preampDb, 0)
        XCTAssertEqual(EqualizerPreset.matching(EqualizerPreset.rock.bandsDb), .rock)

        let tone = EqCurve.tone(x: 5, y: -3, focused: true)
        XCTAssertEqual(tone.gainsDb[7], -6.0, accuracy: 0.01)
        XCTAssertEqual(tone.gainsDb[9], 6.0, accuracy: 0.01)
        XCTAssertEqual(tone.gainsDb[8], -3.6, accuracy: 0.01)
    }

    func testLyricsTTMLAndLrcParsing() {
        let ttml = """
        <tt xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
          <head><metadata><ttm:agent xml:id="v1" type="person"/><ttm:agent xml:id="v2" type="other"/></metadata></head>
          <body><div>
            <p begin="10.000" end="12.500" ttm:agent="v1">
              <span begin="10.000" end="10.500">Hel</span><span begin="10.500" end="11.000">lo </span><span begin="11.000" end="12.000">world</span>
            </p>
            <p begin="13.000" end="14.500" ttm:agent="v2">
              <span begin="13.000" end="14.500">Answer</span>
            </p>
          </div></body>
        </tt>
        """
        let lines = LyricsParsers.parseTTML(ttml)
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines[0].text, "Hello world")
        XCTAssertEqual(lines[0].words.count, 2)
        XCTAssertEqual(lines[0].words[0].syllables.count, 2)
        XCTAssertEqual(lines[0].alignment, .leading)
        XCTAssertEqual(lines[1].alignment, .trailing)

        let lrc = "[00:12.50]First line\n[00:15.00]Second line"
        let lrcLines = LyricsParsers.parseLRC(lrc)
        XCTAssertEqual(lrcLines.count, 2)
        XCTAssertEqual(lrcLines[0].timeMs, 12_500)

        let enhanced = "[00:27.39]<00:27.39>I <00:27.54>been <00:27.74>tryna"
        let enhLines = LyricsParsers.parseEnhancedLRC(enhanced)
        XCTAssertEqual(enhLines.count, 1)
        XCTAssertEqual(enhLines[0].words.map(\.text), ["I", "been", "tryna"])
    }

    func testMeshPaletteMath() {
        var bytes = [UInt8](repeating: 0, count: 12 * 12 * 4)
        for i in stride(from: 0, to: bytes.count, by: 4) {
            bytes[i] = 250
            bytes[i + 1] = 45
            bytes[i + 2] = 72
            bytes[i + 3] = 255
        }
        let grid = MeshPaletteMath.meshGrid(fromRGBABytes: bytes, width: 12, height: 12)
        XCTAssertEqual(grid.count, 36)
        let dominant = MeshPaletteMath.dominantColor(from: grid)
        XCTAssertGreaterThan(dominant.r, 0.9)
        let darkPalette = ArtworkTintPalette.derive(from: dominant, dark: true)
        XCTAssertLessThan(darkPalette.background.luminance, 0.1)
    }
}
