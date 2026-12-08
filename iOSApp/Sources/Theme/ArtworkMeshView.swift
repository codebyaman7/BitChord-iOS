import SwiftUI
import BitChordCore
#if canImport(UIKit)
import UIKit
#endif

@MainActor
public final class ArtworkPaletteLoader: ObservableObject {
    @Published public private(set) var meshImage: UIImage?
    @Published public private(set) var palette: ArtworkTintPalette?

    private static var cache: [String: (UIImage, ArtworkTintPalette)] = [:]
    private var lastURL: String?

    public init() {}

    public func load(urlString: String?, dark: Bool) {
        guard let urlString = urlString, !urlString.isEmpty else {
            meshImage = nil
            palette = nil
            return
        }
        if urlString == lastURL && meshImage != nil { return }
        lastURL = urlString

        if let cached = Self.cache["\(urlString)|\(dark)"] {
            meshImage = cached.0
            palette = cached.1
            return
        }

        guard let sized = ArtworkURL.sized(urlString, px: ArtworkSize.cardPx),
              let url = URL(string: sized) else { return }

        Task.detached(priority: .utility) {
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data),
                  let cgImage = image.cgImage else { return }

            let sampleSize = 48
            var rgba = [UInt8](repeating: 0, count: sampleSize * sampleSize * 4)
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            guard let ctx = CGContext(
                data: &rgba,
                width: sampleSize,
                height: sampleSize,
                bitsPerComponent: 8,
                bytesPerRow: sampleSize * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }

            ctx.interpolationQuality = .medium
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleSize, height: sampleSize))

            let grid = MeshPaletteMath.meshGrid(fromRGBABytes: rgba, width: sampleSize, height: sampleSize)
            let dominant = MeshPaletteMath.dominantColor(from: grid)
            let derived = ArtworkTintPalette.derive(from: dominant, dark: dark)

            var meshBytes = [UInt8](repeating: 255, count: MeshPaletteMath.gridSize * MeshPaletteMath.gridSize * 4)
            for (idx, cell) in grid.enumerated() {
                meshBytes[idx * 4] = UInt8(min(max(cell.r * 255.0, 0), 255))
                meshBytes[idx * 4 + 1] = UInt8(min(max(cell.g * 255.0, 0), 255))
                meshBytes[idx * 4 + 2] = UInt8(min(max(cell.b * 255.0, 0), 255))
                meshBytes[idx * 4 + 3] = 255
            }
            guard let meshCtx = CGContext(
                data: &meshBytes,
                width: MeshPaletteMath.gridSize,
                height: MeshPaletteMath.gridSize,
                bitsPerComponent: 8,
                bytesPerRow: MeshPaletteMath.gridSize * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ),
                  let outCG = meshCtx.makeImage() else { return }

            let meshUI = UIImage(cgImage: outCG)
            await MainActor.run {
                Self.cache["\(urlString)|\(dark)"] = (meshUI, derived)
                if self.lastURL == urlString {
                    self.meshImage = meshUI
                    self.palette = derived
                }
            }
        }
    }
}

public struct ArtworkMeshBackdrop: View {
    public let artworkUrl: String?
    public let isPlaying: Bool
    public let reduceMotion: Bool

    @StateObject private var loader = ArtworkPaletteLoader()
    @State private var drift = false

    public init(artworkUrl: String?, isPlaying: Bool, reduceMotion: Bool = false) {
        self.artworkUrl = artworkUrl
        self.isPlaying = isPlaying
        self.reduceMotion = reduceMotion
    }

    public var body: some View {
        ZStack {
            Color.black

            if let mesh = loader.meshImage {
                GeometryReader { geo in
                    Image(uiImage: mesh)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(
                            width: geo.size.width * 1.35,
                            height: geo.size.height * 1.35
                        )
                        .scaleEffect(drift && isPlaying && !reduceMotion ? 1.12 : 1.0)
                        .rotationEffect(.degrees(drift && isPlaying && !reduceMotion ? 8 : -4))
                        .offset(
                            x: drift && isPlaying && !reduceMotion ? -geo.size.width * 0.08 : -geo.size.width * 0.14,
                            y: drift && isPlaying && !reduceMotion ? -geo.size.height * 0.06 : -geo.size.height * 0.12
                        )
                        .blur(radius: 36)
                        .animation(
                            isPlaying && !reduceMotion
                                ? .easeInOut(duration: 14).repeatForever(autoreverses: true)
                                : .easeOut(duration: 0.6),
                            value: drift
                        )
                }
                .transition(.opacity.animation(.easeInOut(duration: 0.6)))
            }

            // Subtle dark scrim so white typography always retains high contrast
            LinearGradient(
                colors: [
                    Color.black.opacity(0.28),
                    Color.black.opacity(0.18),
                    Color.black.opacity(0.45)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
        .onAppear {
            loader.load(urlString: artworkUrl, dark: true)
            drift = true
        }
        .onChange(of: artworkUrl) { newVal in
            loader.load(urlString: newVal, dark: true)
        }
    }
}
