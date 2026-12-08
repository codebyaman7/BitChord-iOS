import SwiftUI
import BitChordCore

public struct BrowseDetailView: View {
    public let browseId: String
    public let title: String
    public let params: String?
    public let initialSubtitle: String?
    public let initialThumb: String?
    public let onNavigate: (NavigationTarget) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var paletteLoader = ArtworkPaletteLoader()
    @State private var detail: BrowseDetailPage?
    @State private var isLoading = true
    @State private var errorMessage: String?

    public init(
        browseId: String,
        title: String,
        params: String?,
        initialSubtitle: String?,
        initialThumb: String?,
        onNavigate: @escaping (NavigationTarget) -> Void
    ) {
        self.browseId = browseId
        self.title = title
        self.params = params
        self.initialSubtitle = initialSubtitle
        self.initialThumb = initialThumb
        self.onNavigate = onNavigate
    }

    private var headerThumb: String? {
        detail?.header?.thumbnailUrl ?? initialThumb
    }

    private var headerTitle: String {
        detail?.header?.title ?? title
    }

    private var headerSubtitle: String {
        detail?.header?.subtitle ?? initialSubtitle ?? ""
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                headerSection

                if isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 160)
                } else if let err = errorMessage {
                    Text(err).font(.subheadline).foregroundColor(.secondary).padding()
                } else if let songs = detail?.songs {
                    ForEach(songs.indices, id: \.self) { idx in
                        let song = songs[idx]
                        SongRowView(
                            song: song,
                            indexNumber: browseId.hasPrefix("MPREb_") ? (idx + 1) : nil,
                            onTap: {
                                AudioEngine.shared.playContext(
                                    songs,
                                    startAt: idx,
                                    source: QueueSource(title: headerTitle, type: .browse, id: browseId)
                                )
                            },
                            onNavigate: onNavigate
                        )
                        .padding(.horizontal, 16)
                    }

                    if let desc = detail?.description, !desc.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("About")
                                .font(.headline)
                            Text(desc)
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                    }
                }
            }
            .padding(.bottom, 100)
        }
        .background(
            Group {
                if let pal = paletteLoader.palette {
                    LinearGradient(
                        colors: [Color(rgba: pal.wash), Color(rgba: pal.background)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .ignoresSafeArea()
                }
            }
        )
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await loadDetail()
        }
    }

    private var headerSection: some View {
        VStack(spacing: 14) {
            ArtworkImage(urlString: headerThumb, targetPx: ArtworkSize.headerPx, cornerRadius: 16)
                .frame(width: 230, height: 230)
                .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
                .padding(.top, 12)

            VStack(spacing: 4) {
                Text(headerTitle)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                if !headerSubtitle.isEmpty {
                    Text(headerSubtitle)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 20)

            if let songs = detail?.songs, !songs.isEmpty {
                HStack(spacing: 12) {
                    Button {
                        AudioEngine.shared.playContext(
                            songs,
                            startAt: 0,
                            source: QueueSource(title: headerTitle, type: .browse, id: browseId)
                        )
                    } label: {
                        Label("Play", systemImage: "play.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(BitChordTheme.accentRed, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundColor(.white)
                    }

                    Button {
                        AudioEngine.shared.shuffleEnabled = true
                        AudioEngine.shared.playContext(
                            songs,
                            startAt: Int.random(in: 0..<songs.count),
                            source: QueueSource(title: headerTitle, type: .browse, id: browseId)
                        )
                    } label: {
                        Label("Shuffle", systemImage: "shuffle")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color(UIColor.secondarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundColor(.primary)
                    }
                }
                .padding(.horizontal, 20)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func loadDetail() async {
        isLoading = true
        do {
            let loaded = try await YtMusicRepository.shared.browseDetail(browseId: browseId, params: params)
            detail = loaded
            paletteLoader.load(urlString: loaded.header?.thumbnailUrl ?? initialThumb, dark: colorScheme == .dark)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

public struct ArtistDetailView: View {
    public let browseId: String
    public let name: String
    public let onNavigate: (NavigationTarget) -> Void

    @State private var artistPage: ArtistPage?
    @State private var isLoading = true
    @State private var errorMessage: String?

    public init(browseId: String, name: String, onNavigate: @escaping (NavigationTarget) -> Void) {
        self.browseId = browseId
        self.name = name
        self.onNavigate = onNavigate
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                VStack(spacing: 14) {
                    ArtworkImage(urlString: artistPage?.thumbnailUrl, targetPx: ArtworkSize.headerPx, cornerRadius: 0)
                        .frame(maxWidth: .infinity)
                        .frame(height: 340)
                        .clipped()
                        .mask(
                            LinearGradient(
                                stops: [
                                    .init(color: .white, location: 0.0),
                                    .init(color: .white, location: 0.55),
                                    .init(color: .clear, location: 1.0)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(alignment: .bottom) {
                            VStack(spacing: 6) {
                                Text(artistPage?.name ?? name)
                                    .font(.system(size: 32, weight: .heavy, design: .rounded))
                                    .foregroundColor(.white)
                                    .multilineTextAlignment(.center)
                                if let stats = artistPage?.monthlyListenerCount ?? artistPage?.subscriberCountText {
                                    Text(stats)
                                        .font(.subheadline)
                                        .foregroundColor(.white.opacity(0.75))
                                }
                            }
                            .padding(.bottom, 12)
                        }

                    // BitChord Artist Action Row (Shuffle circle + Large White Play circle + Star circle)
                    HStack(spacing: 22) {
                        if let shuffleTarget = artistPage?.shuffle {
                            Button {
                                startWatchTarget(shuffleTarget)
                            } label: {
                                Image(systemName: "shuffle")
                                    .font(.title3.weight(.semibold))
                                    .foregroundColor(.white)
                                    .frame(width: 48, height: 48)
                                    .background(.ultraThinMaterial, in: Circle())
                            }
                        }

                        Button {
                            if let songs = artistPage?.songs, !songs.isEmpty {
                                AudioEngine.shared.playContext(songs, startAt: 0, source: QueueSource(title: artistPage?.name ?? name, type: .browse, id: browseId))
                            } else if let radioTarget = artistPage?.radio {
                                startWatchTarget(radioTarget)
                            }
                        } label: {
                            Image(systemName: "play.fill")
                                .font(.title2)
                                .foregroundColor(.black)
                                .frame(width: 64, height: 64)
                                .background(Color.white, in: Circle())
                                .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
                        }

                        if let radioTarget = artistPage?.radio {
                            Button {
                                startWatchTarget(radioTarget)
                            } label: {
                                Image(systemName: "dot.radiowaves.left.and.right")
                                    .font(.title3.weight(.semibold))
                                    .foregroundColor(.white)
                                    .frame(width: 48, height: 48)
                                    .background(.ultraThinMaterial, in: Circle())
                            }
                        }
                    }
                    .padding(.bottom, 8)
                }
                .frame(maxWidth: .infinity)

                if isLoading {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 160)
                } else if let err = errorMessage {
                    Text(err).font(.subheadline).foregroundColor(.secondary).padding()
                } else if let page = artistPage {
                    if !page.songs.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Top Songs")
                                .font(.title3.bold())
                                .padding(.horizontal, 16)
                            ForEach(page.songs.indices, id: \.self) { idx in
                                SongRowView(song: page.songs[idx], onTap: {
                                    AudioEngine.shared.playContext(page.songs, startAt: idx, source: QueueSource(title: page.name ?? name, type: .browse, id: browseId))
                                }, onNavigate: onNavigate)
                                .padding(.horizontal, 16)
                            }
                        }
                    }

                    ForEach(page.shelves) { shelf in
                        ShelfSectionView(shelf: shelf, onItemTap: { item in
                            if let vid = item.videoId {
                                let song = Song(videoId: vid, title: item.title, artist: item.subtitle, thumbnailUrl: item.thumbnailUrl, isVideo: item.isVideo)
                                AudioEngine.shared.playSong(song, source: QueueSource(title: page.name ?? name, type: .browse, id: browseId))
                            } else if let bid = item.browseId {
                                onNavigate(.browse(browseId: bid, title: item.title, params: item.params, subtitle: item.subtitle, thumbnailUrl: item.thumbnailUrl))
                            }
                        }, onMoreTap: { moreId, moreParams, moreTitle in
                            onNavigate(.browse(browseId: moreId, title: moreTitle, params: moreParams, subtitle: nil, thumbnailUrl: nil))
                        })
                    }

                    if let desc = page.description, !desc.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("About")
                                .font(.headline)
                            Text(desc)
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                        .padding(.horizontal, 16)
                    }
                }
            }
            .padding(.bottom, 100)
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            isLoading = true
            do {
                artistPage = try await YtMusicRepository.shared.artistPage(browseId: browseId)
            } catch {
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }

    private func startWatchTarget(_ target: WatchTarget) {
        Task {
            if let songs = try? await YtMusicRepository.shared.watchPlaylist(target: target), !songs.isEmpty {
                AudioEngine.shared.playContext(songs, startAt: 0, source: QueueSource(title: artistPage?.name ?? name, type: .browse, id: browseId))
            }
        }
    }
}
