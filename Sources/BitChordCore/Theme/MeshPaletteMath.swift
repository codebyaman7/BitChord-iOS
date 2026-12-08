import Foundation

public struct RGBAColor: Equatable, Sendable {
    public let r: Double
    public let g: Double
    public let b: Double
    public let a: Double

    public init(r: Double, g: Double, b: Double, a: Double = 1.0) {
        self.r = min(max(r, 0), 1)
        self.g = min(max(g, 0), 1)
        self.b = min(max(b, 0), 1)
        self.a = min(max(a, 0), 1)
    }

    public var luminance: Double {
        func linearize(_ c: Double) -> Double {
            c <= 0.03928 ? (c / 12.92) : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)
    }

    public func blended(with other: RGBAColor, fraction: Double) -> RGBAColor {
        let t = min(max(fraction, 0), 1)
        return RGBAColor(
            r: r + (other.r - r) * t,
            g: g + (other.g - g) * t,
            b: b + (other.b - b) * t,
            a: a + (other.a - a) * t
        )
    }
}

public struct ArtworkTintPalette: Equatable, Sendable {
    public let background: RGBAColor
    public let wash: RGBAColor
    public let elevated: RGBAColor
    public let accent: RGBAColor
    public let onBackground: RGBAColor
    public let onBackgroundVariant: RGBAColor
    public let divider: RGBAColor

    public static func derive(from dominant: RGBAColor, dark: Bool) -> ArtworkTintPalette {
        if dark {
            let bg = dominant.blended(with: RGBAColor(r: 0.04, g: 0.04, b: 0.05), fraction: 0.80)
            let wash = dominant.blended(with: RGBAColor(r: 0.08, g: 0.08, b: 0.10), fraction: 0.65)
            let elevated = RGBAColor(r: 1, g: 1, b: 1, a: 0.12)
            let accent = dominant.luminance < 0.25
                ? dominant.blended(with: RGBAColor(r: 1, g: 1, b: 1), fraction: 0.55)
                : dominant
            return ArtworkTintPalette(
                background: bg,
                wash: wash,
                elevated: elevated,
                accent: accent,
                onBackground: RGBAColor(r: 1, g: 1, b: 1),
                onBackgroundVariant: RGBAColor(r: 1, g: 1, b: 1, a: 0.68),
                divider: RGBAColor(r: 1, g: 1, b: 1, a: 0.14)
            )
        } else {
            let bg = dominant.blended(with: RGBAColor(r: 0.97, g: 0.97, b: 0.98), fraction: 0.85)
            let wash = dominant.blended(with: RGBAColor(r: 0.94, g: 0.94, b: 0.96), fraction: 0.72)
            let elevated = RGBAColor(r: 0, g: 0, b: 0, a: 0.06)
            let accent = dominant.luminance > 0.55
                ? dominant.blended(with: RGBAColor(r: 0, g: 0, b: 0), fraction: 0.45)
                : dominant
            return ArtworkTintPalette(
                background: bg,
                wash: wash,
                elevated: elevated,
                accent: accent,
                onBackground: RGBAColor(r: 0, g: 0, b: 0),
                onBackgroundVariant: RGBAColor(r: 0, g: 0, b: 0, a: 0.60),
                divider: RGBAColor(r: 0, g: 0, b: 0, a: 0.10)
            )
        }
    }
}

/// BitChord's 6x6 artwork mesh color extractor (`ArtworkMeshBackdrop.kt`):
/// Averages an image's pixels into a 6x6 grid, keeps the top row at the seam,
/// and flips & rotates the region below it to preserve cover color proportions
/// without preserving recognizable shapes.
public enum MeshPaletteMath {
    public static let gridSize = 6

    public static func meshGrid(fromRGBABytes bytes: [UInt8], width: Int, height: Int) -> [RGBAColor] {
        guard width > 0, height > 0, bytes.count >= width * height * 4 else {
            return Array(repeating: RGBAColor(r: 0.12, g: 0.12, b: 0.14), count: gridSize * gridSize)
        }

        var cells = [RGBAColor](repeating: RGBAColor(r: 0, g: 0, b: 0), count: gridSize * gridSize)
        for gy in 0..<gridSize {
            let y0 = gy * height / gridSize
            let y1 = max(y0 + 1, (gy + 1) * height / gridSize)
            for gx in 0..<gridSize {
                let x0 = gx * width / gridSize
                let x1 = max(x0 + 1, (gx + 1) * width / gridSize)
                var sr = 0.0, sg = 0.0, sb = 0.0
                var count = 0.0
                for y in y0..<y1 {
                    for x in x0..<x1 {
                        let idx = (y * width + x) * 4
                        sr += Double(bytes[idx]) / 255.0
                        sg += Double(bytes[idx + 1]) / 255.0
                        sb += Double(bytes[idx + 2]) / 255.0
                        count += 1.0
                    }
                }
                let n = max(1.0, count)
                cells[gy * gridSize + gx] = RGBAColor(r: sr / n, g: sg / n, b: sb / n)
            }
        }

        // Keep row 0 at seam; flip & rotate rows 1..5 sideways like BitChord's rotatedBelowSeam
        var transformed = cells
        for gy in 1..<gridSize {
            for gx in 0..<gridSize {
                let srcY = gridSize - 1 - gy
                let srcX = gridSize - 1 - gx
                transformed[gy * gridSize + gx] = cells[srcX * gridSize + srcY]
            }
        }
        return transformed
    }

    public static func dominantColor(from grid: [RGBAColor]) -> RGBAColor {
        guard !grid.isEmpty else { return RGBAColor(r: 0.98, g: 0.18, b: 0.28) }
        var best = grid[0]
        var bestScore = -1.0
        for c in grid {
            let maxC = max(c.r, c.g, c.b)
            let minC = min(c.r, c.g, c.b)
            let saturation = maxC > 0 ? (maxC - minC) / maxC : 0
            let lum = c.luminance
            let score = saturation * 0.7 + (1.0 - abs(lum - 0.45)) * 0.3
            if score > bestScore {
                bestScore = score
                best = c
            }
        }
        return best
    }
}
