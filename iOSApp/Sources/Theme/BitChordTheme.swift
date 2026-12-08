import SwiftUI
import BitChordCore

public enum BitChordTheme {
    public static let accentRed = Color(red: 0.98, green: 0.176, blue: 0.282) // #FA2D48
    public static let oledBlack = Color.black
    public static let darkSurface = Color(red: 0.055, green: 0.055, blue: 0.065)
    public static let darkElevated = Color(red: 0.11, green: 0.11, blue: 0.125)
    public static let secondaryLabel = Color(red: 0.58, green: 0.58, blue: 0.62)
}

/// BitChord's 3-wave chord mark from `ic_logo.xml` (730x484 viewport).
public struct BitChordLogoMark: Shape {
    public init() {}

    public func path(in rect: CGRect) -> Path {
        let sx = rect.width / 730.0
        let sy = rect.height / 484.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy)
        }
        var p = Path()

        // Bottom wave
        p.move(to: pt(6.74, 316.94))
        p.addCurve(to: pt(72.40, 300.17), control1: pt(20.20, 294.16), control2: pt(49.70, 286.65))
        p.addCurve(to: pt(667.82, 359.44), control1: pt(237.60, 398.28), control2: pt(510.12, 407.30))
        p.addCurve(to: pt(727.60, 391.38), control1: pt(693.15, 351.76), control2: pt(719.93, 366.06))
        p.addCurve(to: pt(695.65, 451.18), control1: pt(735.28, 416.72), control2: pt(720.99, 443.48))
        p.addCurve(to: pt(23.51, 382.62), control1: pt(514.62, 506.13), control2: pt(213.67, 495.51))
        p.addCurve(to: pt(6.74, 316.94), control1: pt(0.68, 369.10), control2: pt(-6.79, 339.69))
        p.closeSubpath()

        // Middle wave
        p.move(to: pt(77.81, 154.87))
        p.addCurve(to: pt(132.77, 141.68), control1: pt(89.38, 136.05), control2: pt(113.98, 130.11))
        p.addCurve(to: pt(643.46, 201.43), control1: pt(270.53, 226.37), control2: pt(480.52, 250.89))
        p.addCurve(to: pt(693.32, 228.05), control1: pt(664.59, 195.05), control2: pt(686.91, 206.96))
        p.addCurve(to: pt(666.68, 277.89), control1: pt(699.69, 249.18), control2: pt(687.77, 271.46))
        p.addCurve(to: pt(90.97, 209.79), control1: pt(480.56, 334.36), control2: pt(249.17, 307.00))
        p.addCurve(to: pt(77.81, 154.87), control1: pt(72.18, 198.22), control2: pt(66.25, 173.63))
        p.closeSubpath()

        // Top wave
        p.move(to: pt(140.54, 15.30))
        p.addCurve(to: pt(184.48, 4.71), control1: pt(149.72, 0.25), control2: pt(169.43, -4.53))
        p.addCurve(to: pt(634.68, 54.10), control1: pt(304.81, 78.21), control2: pt(456.29, 94.86))
        p.addCurve(to: pt(672.93, 78.15), control1: pt(651.87, 50.18), control2: pt(669.01, 60.96))
        p.addCurve(to: pt(648.90, 116.40), control1: pt(676.86, 95.35), control2: pt(666.13, 112.48))
        p.addCurve(to: pt(151.13, 59.24), control1: pt(453.68, 161.02), control2: pt(286.22, 141.80))
        p.addCurve(to: pt(140.54, 15.30), control1: pt(136.07, 50.00), control2: pt(131.30, 30.36))
        p.closeSubpath()

        return p
    }
}

public extension Color {
    init(rgba: RGBAColor) {
        self.init(.sRGB, red: rgba.r, green: rgba.g, blue: rgba.b, opacity: rgba.a)
    }

    init(argbInt64: Int64) {
        let a = Double((argbInt64 >> 24) & 0xFF) / 255.0
        let r = Double((argbInt64 >> 16) & 0xFF) / 255.0
        let g = Double((argbInt64 >> 8) & 0xFF) / 255.0
        let b = Double(argbInt64 & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a == 0 ? 1.0 : a)
    }
}

public extension View {
    func bitChordGlassCard(cornerRadius: CGFloat = 18) -> some View {
        self
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.white.opacity(0.14), lineWidth: 0.6)
            )
    }
}
