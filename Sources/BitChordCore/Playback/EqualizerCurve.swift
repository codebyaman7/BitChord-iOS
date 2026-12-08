import Foundation

public enum EqFilterKind: Sendable {
    case bell
    case lowShelf
    case highShelf
}

public struct EqFilterSlot: Sendable {
    public let kind: EqFilterKind
    public let frequencyHz: Float

    public init(kind: EqFilterKind, frequencyHz: Float) {
        self.kind = kind
        self.frequencyHz = frequencyHz
    }
}

/// 10-slot Equalizer architecture (7 manual bands + 3 Tone Pad tilt/contour slots) from `EqualizerCurve.kt`.
public enum EqLayout {
    public static let manualBandsHz: [Float] = [60, 150, 400, 1000, 2500, 6000, 14000]
    public static let manualQ: Float = 1.0
    public static let manualRangeDb: Float = 12.0
    public static let toneSteps: Int = 5
    public static let toneDbPerStep: Float = 1.2

    public static let slots: [EqFilterSlot] = [
        EqFilterSlot(kind: .lowShelf, frequencyHz: 60),
        EqFilterSlot(kind: .bell, frequencyHz: 150),
        EqFilterSlot(kind: .bell, frequencyHz: 400),
        EqFilterSlot(kind: .bell, frequencyHz: 1000),
        EqFilterSlot(kind: .bell, frequencyHz: 2500),
        EqFilterSlot(kind: .bell, frequencyHz: 6000),
        EqFilterSlot(kind: .highShelf, frequencyHz: 14000),
        EqFilterSlot(kind: .lowShelf, frequencyHz: 250),
        EqFilterSlot(kind: .bell, frequencyHz: 1000),
        EqFilterSlot(kind: .highShelf, frequencyHz: 4000),
    ]
}

public struct EqCurve: Equatable, Sendable {
    public let gainsDb: [Float]
    public let qs: [Float]
    public let preampDb: Float

    public static let flat = EqCurve.of(
        gainsDb: Array(repeating: 0, count: 10),
        qs: Array(repeating: 0.707, count: 10)
    )

    public static func of(gainsDb: [Float], qs: [Float]) -> EqCurve {
        EqCurve(gainsDb: gainsDb, qs: qs, preampDb: preampFor(gainsDb: gainsDb, qs: qs))
    }

    public static func manual(_ bandsDb: [Float]) -> EqCurve {
        var gains = Array(repeating: Float(0), count: 10)
        var qs = Array(repeating: Float(0.707), count: 10)
        for band in 0..<7 {
            let val = band < bandsDb.count ? bandsDb[band] : 0
            gains[band] = min(max(val, -EqLayout.manualRangeDb), EqLayout.manualRangeDb)
            qs[band] = EqLayout.manualQ
        }
        return .of(gainsDb: gains, qs: qs)
    }

    public static func tone(x: Int, y: Int, focused: Bool) -> EqCurve {
        var gains = Array(repeating: Float(0), count: 10)
        var qs = Array(repeating: Float(0.707), count: 10)
        let steps = EqLayout.toneSteps
        let tilt = Float(min(max(x, -steps), steps)) * EqLayout.toneDbPerStep
        let contour = Float(min(max(y, -steps), steps)) * EqLayout.toneDbPerStep

        gains[7] = -tilt
        gains[9] = tilt
        gains[8] = contour

        let shelfQ: Float = focused ? 0.9 : 0.5
        let bellQ: Float = focused ? 2.2 : 0.7
        qs[7] = shelfQ
        qs[9] = shelfQ
        qs[8] = bellQ
        return .of(gainsDb: gains, qs: qs)
    }

    private static func preampFor(gainsDb: [Float], qs: [Float]) -> Float {
        let points = 96
        var peak: Float = 0
        for p in 0..<points {
            let fraction = Double(p) / Double(points - 1)
            let hz = Float(20.0 * pow(1000.0, fraction))
            var sum: Float = 0
            for idx in 0..<min(EqLayout.slots.count, gainsDb.count) {
                sum += sectionGainDb(slot: EqLayout.slots[idx], gainDb: gainsDb[idx], q: qs[idx], hz: hz)
            }
            if sum > peak { peak = sum }
        }
        return -peak * 0.5
    }

    public static func sectionGainDb(slot: EqFilterSlot, gainDb: Float, q: Float, hz: Float) -> Float {
        if abs(gainDb) < 0.01 { return 0 }
        let a = pow(10.0, Double(gainDb) / 40.0)
        let a2 = a * a
        let x = Double(hz / slot.frequencyHz)
        let x2 = x * x
        let qq = Double(q * q)

        let magnitude: Double
        switch slot.kind {
        case .bell:
            let flat = (1.0 - x2) * (1.0 - x2)
            magnitude = sqrt((flat + x2 * a2 / qq) / (flat + x2 / (a2 * qq)))
        case .lowShelf:
            let common = x2 * a / qq
            magnitude = a * sqrt(((a - x2) * (a - x2) + common) / ((1.0 - a * x2) * (1.0 - a * x2) + common))
        case .highShelf:
            let common = x2 * a / qq
            magnitude = a * sqrt(((1.0 - a * x2) * (1.0 - a * x2) + common) / ((a - x2) * (a - x2) + common))
        }
        return Float(20.0 * log10(magnitude))
    }
}

public enum EqualizerPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case flat = "Flat"
    case acoustic = "Acoustic"
    case bassBoost = "Bass Boost"
    case bassCut = "Bass Cut"
    case vocal = "Vocal"
    case trebleBoost = "Treble Boost"
    case trebleCut = "Treble Cut"
    case loudness = "Loudness"
    case spokenWord = "Spoken Word"
    case electronic = "Electronic"
    case rock = "Rock"
    case hipHop = "Hip-Hop"
    case jazz = "Jazz"
    case classical = "Classical"
    case smallSpeakers = "Small Speakers"
    case lateNight = "Late Night"
    case custom = "Custom"

    public var id: String { rawValue }

    public var bandsDb: [Float] {
        switch self {
        case .flat: return [0, 0, 0, 0, 0, 0, 0]
        case .acoustic: return [3, 1.5, 0, 1.5, 2.5, 2, 1]
        case .bassBoost: return [6, 4, 1.5, 0, 0, 0, 0]
        case .bassCut: return [-6, -4, -1.5, 0, 0, 0, 0]
        case .vocal: return [-3, -1.5, 1, 3.5, 3, 1, -1]
        case .trebleBoost: return [0, 0, 0, 0, 1.5, 3.5, 5]
        case .trebleCut: return [0, 0, 0, 0, -1.5, -3.5, -5]
        case .loudness: return [6, 3.5, 0, -1.5, -1, 2, 5]
        case .spokenWord: return [-5, -2.5, 1.5, 4, 3.5, 1.5, -2]
        case .electronic: return [5, 3, -1, 0, 1, 3, 4]
        case .rock: return [4, 2.5, -1, -1.5, 1, 3, 3.5]
        case .hipHop: return [6, 4, 0.5, -1, 0.5, 2, 2.5]
        case .jazz: return [3, 1.5, 0, 1, 1.5, 2, 2.5]
        case .classical: return [3, 2, 0, 0, 1, 2.5, 3]
        case .smallSpeakers: return [5, 4, 2, 0.5, 0, -1, -2]
        case .lateNight: return [3, 1, 0, 1.5, 1, -1, -3]
        case .custom: return [0, 0, 0, 0, 0, 0, 0]
        }
    }

    public static func matching(_ bands: [Float]) -> EqualizerPreset {
        for preset in allCases where preset != .custom {
            let ref = preset.bandsDb
            if ref.count == bands.count && zip(ref, bands).allSatisfy({ abs($0 - $1) < 0.05 }) {
                return preset
            }
        }
        return .custom
    }
}
