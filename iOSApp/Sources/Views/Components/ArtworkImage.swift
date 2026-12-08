import SwiftUI
import BitChordCore

public struct ArtworkImage: View {
    public let urlString: String?
    public let targetPx: Int
    public let cornerRadius: CGFloat
    public var isCircle: Bool = false

    @State private var useFallback = false

    public init(urlString: String?, targetPx: Int = ArtworkSize.cardPx, cornerRadius: CGFloat = 10, isCircle: Bool = false) {
        self.urlString = urlString
        self.targetPx = targetPx
        self.cornerRadius = cornerRadius
        self.isCircle = isCircle
    }

    private var resolvedURL: URL? {
        guard let raw = ArtworkURL.sized(urlString, px: targetPx) else { return nil }
        if useFallback, let fb = ArtworkURL.youtubeFallback(raw) {
            return URL(string: fb)
        }
        return URL(string: raw)
    }

    public var body: some View {
        Group {
            if let url = resolvedURL {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .failure:
                        if !useFallback, let raw = ArtworkURL.sized(urlString, px: targetPx), ArtworkURL.youtubeFallback(raw) != nil {
                            Color.gray.opacity(0.2)
                                .onAppear { useFallback = true }
                        } else {
                            placeholder
                        }
                    case .empty:
                        placeholder
                    @unknown default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .clipShape(isCircle ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)))
        .onChange(of: urlString) { _ in
            useFallback = false
        }
    }

    private var placeholder: some View {
        ZStack {
            Color(white: 0.16)
            Image(systemName: "music.note")
                .foregroundColor(.white.opacity(0.35))
        }
    }
}

private struct AnyShape: Shape {
    private let _path: (CGRect) -> Path

    init<S: Shape>(_ wrapped: S) {
        _path = { rect in wrapped.path(in: rect) }
    }

    func path(in rect: CGRect) -> Path {
        _path(rect)
    }
}
