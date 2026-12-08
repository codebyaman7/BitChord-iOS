import Foundation
import SwiftUI
import BitChordCore

public enum AppTab: String, CaseIterable, Identifiable {
    case home = "Home"
    case explore = "Explore"
    case search = "Search"
    case library = "Library"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .home: return "house.fill"
        case .explore: return "square.grid.2x2.fill"
        case .search: return "magnifyingglass"
        case .library: return "music.note.list"
        }
    }
}

public enum NavigationTarget: Hashable, Identifiable {
    case browse(browseId: String, title: String, params: String?, subtitle: String?, thumbnailUrl: String?)
    case artist(browseId: String, name: String)

    public var id: String {
        switch self {
        case .browse(let id, _, let p, _, _): return "browse:\(id):\(p ?? "")"
        case .artist(let id, _): return "artist:\(id)"
        }
    }
}

@MainActor
public final class AppState: ObservableObject {
    public static let shared = AppState()

    @Published public var selectedTab: AppTab = .home
    @Published public var isNowPlayingPresented: Bool = false
    @Published public var isSignInPresented: Bool = false
    @Published public var isSettingsPresented: Bool = false

    // Account & Cookies
    @Published public var cookieString: String? {
        didSet {
            UserDefaults.standard.set(cookieString, forKey: "bc_cookie")
            syncClientSession()
        }
    }
    @Published public var account: Account?
    @Published public var likedVideoIds: Set<String> = []
    @Published public var searchHistory: [String] = []

    // Settings
    @Published public var wifiQuality: AudioQualityTier = .maximum {
        didSet { UserDefaults.standard.set(wifiQuality.rawValue, forKey: "bc_wifi_quality") }
    }
    @Published public var cellularQuality: AudioQualityTier = .high {
        didSet { UserDefaults.standard.set(cellularQuality.rawValue, forKey: "bc_cell_quality") }
    }
    @Published public var crossfadeSeconds: Double = 0 {
        didSet {
            UserDefaults.standard.set(crossfadeSeconds, forKey: "bc_crossfade")
            AudioEngine.shared.crossfadeSeconds = crossfadeSeconds
        }
    }
    @Published public var preferSyllableSync: Bool = true {
        didSet { UserDefaults.standard.set(preferSyllableSync, forKey: "bc_syllable_sync") }
    }
    @Published public var enabledLyricsSources: Set<LyricsSource> = Set(LyricsSource.offered)
    @Published public var lyricsSourceOrder: [LyricsSource] = LyricsSource.offered
    @Published public var eqPreset: EqualizerPreset = .flat
    @Published public var eqManualBands: [Float] = EqualizerPreset.flat.bandsDb
    @Published public var eqUseTonePad: Bool = false
    @Published public var eqToneX: Int = 0
    @Published public var eqToneY: Int = 0
    @Published public var eqToneFocused: Bool = false
    @Published public var reduceMotion: Bool = false

    private init() {
        let d = UserDefaults.standard
        cookieString = d.string(forKey: "bc_cookie")
        if let w = d.string(forKey: "bc_wifi_quality"), let q = AudioQualityTier(rawValue: w) {
            wifiQuality = q
        }
        if let c = d.string(forKey: "bc_cell_quality"), let q = AudioQualityTier(rawValue: c) {
            cellularQuality = q
        }
        crossfadeSeconds = d.double(forKey: "bc_crossfade")
        if d.object(forKey: "bc_syllable_sync") != nil {
            preferSyllableSync = d.bool(forKey: "bc_syllable_sync")
        }
        searchHistory = d.stringArray(forKey: "bc_search_history") ?? []
        AudioEngine.shared.crossfadeSeconds = crossfadeSeconds
        AudioEngine.shared.setMaxKbpsProvider { [weak self] in
            self?.wifiQuality.maxKbps ?? Int.max
        }
        syncClientSession()
    }

    public func syncClientSession() {
        Task {
            await InnerTubeClient.shared.setSession(cookie: cookieString)
            if cookieString != nil {
                account = await YtMusicRepository.shared.currentAccount()
            } else {
                account = nil
            }
        }
    }

    public func signOut() {
        cookieString = nil
        account = nil
        likedVideoIds.removeAll()
    }

    public func addSearchHistory(_ query: String) {
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        searchHistory.removeAll { $0.caseInsensitiveCompare(clean) == .orderedSame }
        searchHistory.insert(clean, at: 0)
        if searchHistory.count > 20 { searchHistory = Array(searchHistory.prefix(20)) }
        UserDefaults.standard.set(searchHistory, forKey: "bc_search_history")
    }

    public func clearSearchHistory() {
        searchHistory.removeAll()
        UserDefaults.standard.removeObject(forKey: "bc_search_history")
    }

    public func toggleLike(song: Song) {
        let currentlyLiked = likedVideoIds.contains(song.videoId)
        if currentlyLiked {
            likedVideoIds.remove(song.videoId)
        } else {
            likedVideoIds.insert(song.videoId)
        }
        Task {
            try? await InnerTubeClient.shared.rate(
                videoId: song.videoId,
                status: currentlyLiked ? .indifferent : .like
            )
        }
    }

    public var activeEqCurve: EqCurve {
        if eqUseTonePad {
            return EqCurve.tone(x: eqToneX, y: eqToneY, focused: eqToneFocused)
        } else {
            return EqCurve.manual(eqManualBands)
        }
    }
}
