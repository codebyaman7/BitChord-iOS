import SwiftUI
import WebKit
import BitChordCore

public struct YouTubeSignInView: View {
    @ObservedObject private var appState = AppState.shared
    @Environment(\.dismiss) private var dismiss
    @State private var statusText = "Sign in with Google on YouTube Music, then tap Done."

    public init() {}

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Text(statusText)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 6)
                    .padding(.horizontal)
                YouTubeAuthWebView { cookieHeader in
                    appState.cookieString = cookieHeader
                    dismiss()
                }
            }
            .navigationTitle("YouTube Music Sign In")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        extractCookies { header in
                            if let header = header {
                                appState.cookieString = header
                            }
                            dismiss()
                        }
                    }
                }
            }
        }
    }

    private func extractCookies(completion: @escaping (String?) -> Void) {
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
            let ytCookies = cookies.filter {
                $0.domain.contains("youtube.com") || $0.domain.contains("google.com")
            }
            let header = ytCookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
            let hasAuth = ytCookies.contains {
                $0.name == "SAPISID" || $0.name == "__Secure-3PAPISID" || $0.name == "__Secure-1PAPISID"
            }
            completion(hasAuth ? header : nil)
        }
    }
}

private struct YouTubeAuthWebView: UIViewRepresentable {
    let onSignedIn: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onSignedIn: onSignedIn)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        if let url = URL(string: "https://accounts.google.com/ServiceLogin?service=youtube&continue=https://music.youtube.com/") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onSignedIn: (String) -> Void
        private var finished = false

        init(onSignedIn: @escaping (String) -> Void) {
            self.onSignedIn = onSignedIn
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !finished,
                  let host = webView.url?.host,
                  host.contains("music.youtube.com") else { return }
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                let ytCookies = cookies.filter {
                    $0.domain.contains("youtube.com") || $0.domain.contains("google.com")
                }
                let hasAuth = ytCookies.contains {
                    $0.name == "SAPISID" || $0.name == "__Secure-3PAPISID" || $0.name == "__Secure-1PAPISID"
                }
                if hasAuth {
                    self?.finished = true
                    let header = ytCookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
                    DispatchQueue.main.async {
                        self?.onSignedIn(header)
                    }
                }
            }
        }
    }
}
