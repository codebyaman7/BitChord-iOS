import SwiftUI
import BitChordCore

public struct HomeView: View {
    @ObservedObject private var appState = AppState.shared
    @State private var shelves: [HomeShelf] = []
    @State private var continuation: String?
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String?
    @State private var path: [NavigationTarget] = []

    public init() {}

    public var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 26) {
                    bitChordHeader

                    if appState.cookieString == nil {
                        signInBanner
                    }

                    if isLoading && shelves.isEmpty {
                        ProgressView("Loading BitChord…")
                            .frame(maxWidth: .infinity, minHeight: 280)
                    } else if let err = errorMessage, shelves.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "wifi.exclamationmark")
                                .font(.largeTitle)
                                .foregroundColor(.secondary)
                            Text(err)
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                            Button("Retry") {
                                Task { await loadHome(force: true) }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(BitChordTheme.accentRed)
                        }
                        .padding()
                        .frame(maxWidth: .infinity, minHeight: 280)
                    } else {
                        ForEach(shelves) { shelf in
                            ShelfSectionView(
                                shelf: shelf,
                                onItemTap: handleItemTap,
                                onMoreTap: { browseId, params, title in
                                    path.append(.browse(browseId: browseId, title: title, params: params, subtitle: nil, thumbnailUrl: nil))
                                }
                            )
                        }

                        if continuation != nil {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .padding()
                                .onAppear {
                                    Task { await loadMore() }
                                }
                        }
                    }
                }
                .padding(.top, 6)
                .padding(.bottom, 150)
            }
            .background(BitChordTheme.oledBlack.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .refreshable {
                await loadHome(force: true)
            }
            .navigationDestination(for: NavigationTarget.self) { target in
                switch target {
                case .browse(let id, let title, let params, let subtitle, let thumb):
                    BrowseDetailView(browseId: id, title: title, params: params, initialSubtitle: subtitle, initialThumb: thumb, onNavigate: { path.append($0) })
                case .artist(let id, let name):
                    ArtistDetailView(browseId: id, name: name, onNavigate: { path.append($0) })
                }
            }
        }
        .task {
            if shelves.isEmpty {
                await loadHome(force: false)
            }
        }
    }

    private var bitChordHeader: some View {
        HStack(spacing: 10) {
            BitChordLogoMark()
                .fill(Color.white)
                .frame(width: 28, height: 19)

            Text("BitChord")
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundColor(.white)

            Spacer()

            Button {
                appState.isSettingsPresented = true
            } label: {
                if let thumb = appState.account?.thumbnailUrl {
                    ArtworkImage(urlString: thumb, targetPx: 96, cornerRadius: 16, isCircle: true)
                        .frame(width: 34, height: 34)
                } else {
                    Image(systemName: "person.crop.circle")
                        .font(.title3)
                        .foregroundColor(.white.opacity(0.85))
                        .frame(width: 36, height: 36)
                        .background(Color.white.opacity(0.10), in: Circle())
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var signInBanner: some View {
        Button {
            appState.isSignInPresented = true
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(BitChordTheme.accentRed.opacity(0.2))
                        .frame(width: 42, height: 42)
                    BitChordLogoMark()
                        .fill(BitChordTheme.accentRed)
                        .frame(width: 22, height: 15)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sign in to YouTube Music")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                    Text("Unlock your mixes, Liked Songs, and playlists")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.65))
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundColor(.white.opacity(0.5))
            }
            .padding(12)
            .bitChordGlassCard(cornerRadius: 16)
            .padding(.horizontal, 16)
        }
        .buttonStyle(.plain)
    }

    private func loadHome(force: Bool) async {
        if isLoading { return }
        isLoading = true
        errorMessage = nil
        do {
            async let primaryTask = YtMusicRepository.shared.home()
            async let supplementsTask = YtMusicRepository.shared.homeSupplements()
            let primary = try await primaryTask
            let supplements = await supplementsTask
            var combined = primary.shelves
            for sup in supplements where !combined.contains(where: { $0.title == sup.title }) {
                combined.append(sup)
            }
            shelves = combined
            continuation = primary.continuation
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func loadMore() async {
        guard !isLoadingMore, let token = continuation else { return }
        isLoadingMore = true
        if let page = try? await YtMusicRepository.shared.moreHome(continuation: token) {
            shelves.append(contentsOf: page.shelves)
            continuation = page.continuation
        } else {
            continuation = nil
        }
        isLoadingMore = false
    }

    private func handleItemTap(_ item: ShelfItem) {
        if let videoId = item.videoId {
            let song = Song(
                videoId: videoId,
                title: item.title,
                artist: item.subtitle,
                thumbnailUrl: item.thumbnailUrl,
                isVideo: item.isVideo
            )
            AudioEngine.shared.playSong(song, source: QueueSource(title: "Home", type: .home))
        } else if let browseId = item.browseId {
            if browseId.hasPrefix("UC") {
                path.append(.artist(browseId: browseId, name: item.title))
            } else {
                path.append(.browse(browseId: browseId, title: item.title, params: item.params, subtitle: item.subtitle, thumbnailUrl: item.thumbnailUrl))
            }
        }
    }
}
