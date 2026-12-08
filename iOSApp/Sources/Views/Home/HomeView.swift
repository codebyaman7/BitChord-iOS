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
                    if isLoading && shelves.isEmpty {
                        ProgressView("Loading YouTube Music…")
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
                .padding(.top, 8)
                .padding(.bottom, 100)
            }
            .navigationTitle("Home")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 14) {
                        Button {
                            appState.isSettingsPresented = true
                        } label: {
                            if let thumb = appState.account?.thumbnailUrl {
                                ArtworkImage(urlString: thumb, targetPx: 96, cornerRadius: 14, isCircle: true)
                                    .frame(width: 28, height: 28)
                            } else {
                                Image(systemName: "gearshape.fill")
                                    .foregroundColor(.primary)
                            }
                        }
                    }
                }
            }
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
