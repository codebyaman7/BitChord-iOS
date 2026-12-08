import Foundation

public actor YtMusicRepository {
    public static let shared = YtMusicRepository()

    private let client: InnerTubeClient

    public init(client: InnerTubeClient = .shared) {
        self.client = client
    }

    public func home() async throws -> HomeFeed {
        let json = try await client.browse(browseId: "FEmusic_home")
        return HomeFeed(
            shelves: InnerTubeParser.parseHome(json),
            continuation: InnerTubeParser.continuationToken(in: json)
        )
    }

    public func homeSupplements() async -> [HomeShelf] {
        var collected: [HomeShelf] = []
        await withTaskGroup(of: [HomeShelf].self) { group in
            for browseId in ["FEmusic_new_releases", "FEmusic_explore"] {
                group.addTask {
                    guard let json = try? await self.client.browse(browseId: browseId) else { return [] }
                    return InnerTubeParser.parseHome(json)
                }
            }
            for await shelves in group {
                collected.append(contentsOf: shelves)
            }
        }
        return collected
    }

    public func moreHome(continuation: String) async throws -> HomeFeed {
        let json = try await client.browseContinuation(token: continuation)
        return HomeFeed(
            shelves: InnerTubeParser.parseHomeContinuation(json),
            continuation: InnerTubeParser.continuationToken(in: json)
        )
    }

    public func moodsAndGenres() async throws -> [MoodGenreSection] {
        let json = try await client.browse(browseId: "FEmusic_moods_and_genres")
        return InnerTubeParser.parseMoodAndGenres(json)
    }

    public func explore() async throws -> (shelves: [HomeShelf], moods: [MoodGenreSection]) {
        async let exploreJson = client.browse(browseId: "FEmusic_explore")
        async let moodsJson = client.browse(browseId: "FEmusic_moods_and_genres")
        let e = try await exploreJson
        let m = (try? await moodsJson).map { InnerTubeParser.parseMoodAndGenres($0) } ?? []
        return (InnerTubeParser.parseHome(e), m)
    }

    public func search(query: String, filter: SearchFilter) async throws -> InnerTubeParser.SearchPage {
        let isSigned = await client.isSignedIn
        let anonymous = !(filter.requiresAuth && isSigned)
        let json = try await client.search(query: query, params: filter.params, anonymous: anonymous)
        return InnerTubeParser.parseSearchPage(json, includeVideos: filter == .videos)
    }

    public func searchContinuation(token: String, includeVideos: Bool = false) async throws -> InnerTubeParser.SearchPage {
        let json = try await client.searchContinuation(token: token)
        return InnerTubeParser.parseSearchPage(json, includeVideos: includeVideos)
    }

    public func searchSuggestions(input: String) async -> [String] {
        guard let json = try? await client.searchSuggestions(input: input) else { return [] }
        return InnerTubeParser.parseSearchSuggestions(json)
    }

    public func browseDetail(browseId: String, params: String? = nil) async throws -> BrowseDetailPage {
        let json = try await client.browse(browseId: browseId, params: params)
        var page = InnerTubeParser.parseBrowseDetailPage(json)
        // If album header points to a fuller playlist listing, fetch it when track list is short
        if browseId.hasPrefix("MPREb_"), let playlistId = page.albumPlaylistId, page.songs.isEmpty {
            if let nextJson = try? await client.nextPlaylist(playlistId: playlistId) {
                let songs = InnerTubeParser.parseWatchQueue(nextJson, preferAudio: true)
                page = BrowseDetailPage(
                    header: page.header,
                    songs: songs,
                    description: page.description,
                    albumPlaylistId: playlistId,
                    continuation: page.continuation
                )
            }
        }
        return page
    }

    public func artistPage(browseId: String) async throws -> ArtistPage {
        let json = try await client.browse(browseId: browseId)
        return InnerTubeParser.parseArtistPage(json)
    }

    public func radioQueue(seedVideoId: String) async throws -> [Song] {
        let json = try await client.next(videoId: seedVideoId)
        return InnerTubeParser.parseWatchQueue(json, preferAudio: true)
    }

    public func watchPlaylist(target: WatchTarget) async throws -> [Song] {
        let json = try await client.nextPlaylist(playlistId: target.playlistId, videoId: target.videoId, params: target.params)
        return InnerTubeParser.parseWatchQueue(json, preferAudio: true)
    }

    public func libraryLikedSongs() async throws -> [Song] {
        let json = try await client.browse(browseId: "FEmusic_liked_videos")
        return InnerTubeParser.collectSongsDeep(in: json)
    }

    public func libraryPlaylists() async throws -> [ShelfItem] {
        let json = try await client.browse(browseId: "FEmusic_liked_playlists")
        return InnerTubeParser.parseTwoRowItemsDeep(json)
    }

    public func libraryAlbums() async throws -> [ShelfItem] {
        let json = try await client.browse(browseId: "FEmusic_liked_albums")
        return InnerTubeParser.parseTwoRowItemsDeep(json)
    }

    public func libraryArtists() async throws -> [ShelfItem] {
        let json = try await client.browse(browseId: "FEmusic_library_corpus_track_artists")
        return InnerTubeParser.parseTwoRowItemsDeep(json)
    }

    public func history() async throws -> [Song] {
        let json = try await client.browse(browseId: "FEmusic_history")
        return InnerTubeParser.collectSongsDeep(in: json)
    }

    public func currentAccount() async -> Account? {
        guard await client.isSignedIn, let json = try? await client.accountMenu() else { return nil }
        return InnerTubeParser.parseAccount(json)
    }
}
