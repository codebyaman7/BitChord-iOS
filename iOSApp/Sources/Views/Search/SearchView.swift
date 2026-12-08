import SwiftUI
import BitChordCore

public struct SearchView: View {
    @ObservedObject private var appState = AppState.shared
    @State private var query: String = ""
    @State private var filter: SearchFilter = .all
    @State private var suggestions: [String] = []
    @State private var results: [SearchResult] = []
    @State private var continuation: String?
    @State private var isSearching = false
    @State private var hasSubmitted = false
    @State private var errorMessage: String?
    @State private var suggestionTask: Task<Void, Never>?
    @State private var path: [NavigationTarget] = []

    public init() {}

    public var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                filterBar
                contentBody
            }
            .navigationTitle("Search")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Songs, artists, albums, lyrics")
            .onSubmit(of: .search) {
                performSearch(query)
            }
            .onChange(of: query) { newValue in
                if newValue.trimmingCharacters(in: .whitespaces).isEmpty {
                    hasSubmitted = false
                    results = []
                    suggestions = []
                    return
                }
                hasSubmitted = false
                suggestionTask?.cancel()
                suggestionTask = Task {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    if Task.isCancelled { return }
                    suggestions = await YtMusicRepository.shared.searchSuggestions(input: newValue)
                }
            }
            .onChange(of: filter) { _ in
                if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                    performSearch(query)
                }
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
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SearchFilter.allCases) { f in
                    if !f.requiresAuth || appState.cookieString != nil {
                        Button {
                            filter = f
                        } label: {
                            Text(f.rawValue)
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(
                                    filter == f ? BitChordTheme.accentRed : Color(UIColor.secondarySystemFill),
                                    in: Capsule()
                                )
                                .foregroundColor(filter == f ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder
    private var contentBody: some View {
        if isSearching && results.isEmpty {
            ProgressView("Searching…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !hasSubmitted && !query.isEmpty && !suggestions.isEmpty {
            List {
                ForEach(suggestions, id: \.self) { suggestion in
                    Button {
                        query = suggestion
                        performSearch(suggestion)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "magnifyingglass")
                                .foregroundColor(.secondary)
                            Text(suggestion)
                                .foregroundColor(.primary)
                            Spacer()
                        }
                    }
                }
            }
            .listStyle(.plain)
        } else if results.isEmpty && query.isEmpty {
            List {
                if !appState.searchHistory.isEmpty {
                    Section {
                        ForEach(appState.searchHistory, id: \.self) { hist in
                            Button {
                                query = hist
                                performSearch(hist)
                            } label: {
                                HStack {
                                    Image(systemName: "clock.arrow.circlepath")
                                        .foregroundColor(.secondary)
                                    Text(hist)
                                    Spacer()
                                }
                            }
                        }
                    } header: {
                        HStack {
                            Text("Recent Searches")
                            Spacer()
                            Button("Clear") { appState.clearSearchHistory() }
                                .font(.caption)
                                .foregroundColor(BitChordTheme.accentRed)
                        }
                    }
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "music.magnifyingglass")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text("Search YouTube Music")
                            .font(.headline)
                        Text("Find tracks, albums, artists, and playlists.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 60)
                    .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
        } else if let err = errorMessage, results.isEmpty {
            VStack(spacing: 12) {
                Text(err).font(.subheadline).foregroundColor(.secondary)
                Button("Retry") { performSearch(query) }
                    .buttonStyle(.borderedProminent)
                    .tint(BitChordTheme.accentRed)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                ForEach(results) { item in
                    switch item {
                    case .topTrack(let song):
                        Section("Top Result") {
                            SongRowView(song: song, onTap: {
                                AudioEngine.shared.playSong(song, source: QueueSource(title: "Search", type: .search))
                            }, onNavigate: { path.append($0) })
                        }
                    case .track(let song):
                        SongRowView(song: song, onTap: {
                            AudioEngine.shared.playSong(song, source: QueueSource(title: "Search", type: .search))
                        }, onNavigate: { path.append($0) })
                    case .browse(let browse):
                        Button {
                            if browse.type == .artist {
                                path.append(.artist(browseId: browse.browseId, name: browse.title))
                            } else {
                                path.append(.browse(browseId: browse.browseId, title: browse.title, params: nil, subtitle: browse.subtitle, thumbnailUrl: browse.thumbnailUrl))
                            }
                        } label: {
                            HStack(spacing: 12) {
                                ArtworkImage(
                                    urlString: browse.thumbnailUrl,
                                    targetPx: ArtworkSize.rowPx,
                                    cornerRadius: 8,
                                    isCircle: browse.type == .artist
                                )
                                .frame(width: 50, height: 50)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(browse.title)
                                        .font(.body.weight(.medium))
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                    Text(browse.subtitle)
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if continuation != nil {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .onAppear { Task { await loadMore() } }
                }

                Spacer().frame(height: 85).listRowSeparator(.hidden)
            }
            .listStyle(.plain)
        }
    }

    private func performSearch(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        hasSubmitted = true
        isSearching = true
        errorMessage = nil
        appState.addSearchHistory(clean)
        Task {
            do {
                let page = try await YtMusicRepository.shared.search(query: clean, filter: filter)
                results = page.rows
                continuation = page.continuation
            } catch {
                errorMessage = error.localizedDescription
            }
            isSearching = false
        }
    }

    private func loadMore() async {
        guard let token = continuation else { return }
        continuation = nil
        if let next = try? await YtMusicRepository.shared.searchContinuation(token: token, includeVideos: filter == .videos) {
            results.append(contentsOf: next.rows)
            continuation = next.continuation
        }
    }
}
