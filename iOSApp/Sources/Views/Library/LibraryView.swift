import SwiftUI
import BitChordCore

public struct LibraryView: View {
    @ObservedObject private var appState = AppState.shared
    @ObservedObject private var downloads = DownloadManager.shared

    @State private var likedSongs: [Song] = []
    @State private var historySongs: [Song] = []
    @State private var playlists: [ShelfItem] = []
    @State private var albums: [ShelfItem] = []
    @State private var isLoading = false
    @State private var path: [NavigationTarget] = []

    public init() {}

    public var body: some View {
        NavigationStack(path: $path) {
            List {
                accountSection

                Section("Offline Library") {
                    NavigationLink {
                        DownloadedSongsView()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.title2)
                                .foregroundColor(BitChordTheme.accentRed)
                                .frame(width: 36, height: 36)
                            VStack(alignment: .leading) {
                                Text("Downloads")
                                    .font(.body.weight(.medium))
                                Text("\(downloads.downloadedSongs.count) tracks saved offline")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }

                if appState.cookieString != nil {
                    Section("YouTube Music") {
                        NavigationLink {
                            SongCollectionView(title: "Liked Music", songs: likedSongs, sourceType: .browse)
                        } label: {
                            Label("Liked Music (\(likedSongs.count))", systemImage: "heart.fill")
                        }

                        NavigationLink {
                            SongCollectionView(title: "Listening History", songs: historySongs, sourceType: .history)
                        } label: {
                            Label("History (\(historySongs.count))", systemImage: "clock.fill")
                        }
                    }

                    if !playlists.isEmpty {
                        Section("Playlists") {
                            ForEach(playlists) { item in
                                shelfRow(item)
                            }
                        }
                    }

                    if !albums.isEmpty {
                        Section("Albums") {
                            ForEach(albums) { item in
                                shelfRow(item)
                            }
                        }
                    }
                }

                Spacer().frame(height: 85).listRowSeparator(.hidden)
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        appState.isSettingsPresented = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .refreshable { await loadLibrary() }
            .navigationDestination(for: NavigationTarget.self) { target in
                switch target {
                case .browse(let id, let title, let params, let subtitle, let thumb):
                    BrowseDetailView(browseId: id, title: title, params: params, initialSubtitle: subtitle, initialThumb: thumb, onNavigate: { path.append($0) })
                case .artist(let id, let name):
                    ArtistDetailView(browseId: id, name: name, onNavigate: { path.append($0) })
                }
            }
        }
        .task(id: appState.cookieString) {
            await loadLibrary()
        }
    }

    private var accountSection: some View {
        Section {
            if let account = appState.account {
                HStack(spacing: 12) {
                    ArtworkImage(urlString: account.thumbnailUrl, targetPx: 128, cornerRadius: 24, isCircle: true)
                        .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account.name).font(.headline)
                        if !account.email.isEmpty {
                            Text(account.email).font(.caption).foregroundColor(.secondary)
                        }
                    }
                    Spacer()
                    Button("Sign Out") { appState.signOut() }
                        .font(.caption.weight(.semibold))
                        .foregroundColor(BitChordTheme.accentRed)
                }
            } else {
                Button {
                    appState.isSignInPresented = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "person.crop.circle.badge.plus")
                            .font(.title2)
                            .foregroundColor(BitChordTheme.accentRed)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Sign in with Google")
                                .font(.body.weight(.semibold))
                                .foregroundColor(.primary)
                            Text("Sync your YouTube Music playlists, likes, and personalized Home.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func shelfRow(_ item: ShelfItem) -> some View {
        Button {
            if let id = item.browseId {
                path.append(.browse(browseId: id, title: item.title, params: item.params, subtitle: item.subtitle, thumbnailUrl: item.thumbnailUrl))
            }
        } label: {
            HStack(spacing: 12) {
                ArtworkImage(urlString: item.thumbnailUrl, targetPx: ArtworkSize.rowPx, cornerRadius: 8)
                    .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.body.weight(.medium)).foregroundColor(.primary).lineLimit(1)
                    if !item.subtitle.isEmpty {
                        Text(item.subtitle).font(.caption).foregroundColor(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundColor(.secondary)
            }
        }
    }

    private func loadLibrary() async {
        guard appState.cookieString != nil, !isLoading else { return }
        isLoading = true
        async let liked = (try? await YtMusicRepository.shared.libraryLikedSongs()) ?? []
        async let hist = (try? await YtMusicRepository.shared.history()) ?? []
        async let pls = (try? await YtMusicRepository.shared.libraryPlaylists()) ?? []
        async let albs = (try? await YtMusicRepository.shared.libraryAlbums()) ?? []
        likedSongs = await liked
        historySongs = await hist
        playlists = await pls
        albums = await albs
        isLoading = false
    }
}

public struct DownloadedSongsView: View {
    @ObservedObject private var downloads = DownloadManager.shared

    public init() {}

    public var body: some View {
        List {
            if downloads.downloadedSongs.isEmpty {
                Text("No offline tracks downloaded yet. Tap ••• on any song to download it.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 24)
            } else {
                ForEach(downloads.downloadedSongs.indices, id: \.self) { idx in
                    let song = downloads.downloadedSongs[idx]
                    SongRowView(song: song, onTap: {
                        AudioEngine.shared.playContext(downloads.downloadedSongs, startAt: idx, source: QueueSource(title: "Downloads", type: .browse))
                    })
                }
            }
            Spacer().frame(height: 85).listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .navigationTitle("Downloads")
    }
}

public struct SongCollectionView: View {
    public let title: String
    public let songs: [Song]
    public let sourceType: PlaybackSourceType

    public init(title: String, songs: [Song], sourceType: PlaybackSourceType) {
        self.title = title
        self.songs = songs
        self.sourceType = sourceType
    }

    public var body: some View {
        List {
            if !songs.isEmpty {
                HStack(spacing: 12) {
                    Button {
                        AudioEngine.shared.playContext(songs, startAt: 0, source: QueueSource(title: title, type: sourceType))
                    } label: {
                        Label("Play", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(BitChordTheme.accentRed)

                    Button {
                        AudioEngine.shared.shuffleEnabled = true
                        AudioEngine.shared.playContext(songs, startAt: Int.random(in: 0..<songs.count), source: QueueSource(title: title, type: sourceType))
                    } label: {
                        Label("Shuffle", systemImage: "shuffle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                .listRowSeparator(.hidden)
            }

            ForEach(songs.indices, id: \.self) { idx in
                let song = songs[idx]
                SongRowView(song: song, onTap: {
                    AudioEngine.shared.playContext(songs, startAt: idx, source: QueueSource(title: title, type: sourceType))
                })
            }
            Spacer().frame(height: 85).listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .navigationTitle(title)
    }
}
