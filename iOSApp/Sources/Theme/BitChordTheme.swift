import SwiftUI
import BitChordCore

public enum BitChordTheme {
    public static let accentRed = Color(red: 0.98, green: 0.176, blue: 0.282) // #FA2D48
    public static let darkSurface = Color(red: 0.05, green: 0.05, blue: 0.06)
    public static let darkElevated = Color(red: 0.11, green: 0.11, blue: 0.12)
    public static let secondaryLabel = Color(red: 0.557, green: 0.557, blue: 0.576)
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
    func bitChordGlassCard(cornerRadius: CGFloat = 16) -> some View {
        self
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: 0.5)
            )
    }
}
