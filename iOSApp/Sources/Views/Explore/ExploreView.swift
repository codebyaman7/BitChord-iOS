import SwiftUI
import BitChordCore

public struct ExploreView: View {
    @State private var shelves: [HomeShelf] = []
    @State private var moodSections: [MoodGenreSection] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var path: [NavigationTarget] = []

    public init() {}

    public var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 26) {
                    if isLoading && shelves.isEmpty && moodSections.isEmpty {
                        ProgressView("Loading Explore…")
                            .frame(maxWidth: .infinity, minHeight: 280)
                    } else if let err = errorMessage, shelves.isEmpty {
                        VStack(spacing: 12) {
                            Text(err).font(.subheadline).foregroundColor(.secondary)
                            Button("Retry") { Task { await loadExplore() } }
                                .buttonStyle(.borderedProminent)
                                .tint(BitChordTheme.accentRed)
                        }
                        .frame(maxWidth: .infinity, minHeight: 240)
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

                        ForEach(moodSections) { section in
                            VStack(alignment: .leading, spacing: 12) {
                                Text(section.title)
                                    .font(.title3.bold())
                                    .padding(.horizontal, 16)

                                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                                    ForEach(section.items) { mood in
                                        Button {
                                            path.append(.browse(browseId: mood.browseId, title: mood.title, params: mood.params, subtitle: section.title, thumbnailUrl: nil))
                                        } label: {
                                            HStack(spacing: 0) {
                                                RoundedRectangle(cornerRadius: 2)
                                                    .fill(mood.stripeColor.map { Color(argbInt64: $0) } ?? BitChordTheme.accentRed)
                                                    .frame(width: 6)
                                                Text(mood.title)
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundColor(.primary)
                                                    .lineLimit(1)
                                                    .padding(.horizontal, 12)
                                                Spacer()
                                            }
                                            .frame(height: 48)
                                            .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 16)
                            }
                        }
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 150)
            }
            .background(BitChordTheme.oledBlack.ignoresSafeArea())
            .navigationTitle("Explore")
            .refreshable { await loadExplore() }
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
            if shelves.isEmpty && moodSections.isEmpty {
                await loadExplore()
            }
        }
    }

    private func loadExplore() async {
        isLoading = true
        errorMessage = nil
        do {
            let res = try await YtMusicRepository.shared.explore()
            shelves = res.shelves
            moodSections = res.moods
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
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
            AudioEngine.shared.playSong(song, source: QueueSource(title: "Explore", type: .explore))
        } else if let browseId = item.browseId {
            if browseId.hasPrefix("UC") {
                path.append(.artist(browseId: browseId, name: item.title))
            } else {
                path.append(.browse(browseId: browseId, title: item.title, params: item.params, subtitle: item.subtitle, thumbnailUrl: item.thumbnailUrl))
            }
        }
    }
}
