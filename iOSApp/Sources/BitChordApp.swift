import SwiftUI
import BitChordCore

@main
public struct BitChordApp: App {
    @StateObject private var appState = AppState.shared
    @StateObject private var audio = AudioEngine.shared

    public init() {}

    public var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(appState)
                .environmentObject(audio)
                .tint(BitChordTheme.accentRed)
                .sheet(isPresented: $appState.isNowPlayingPresented) {
                    NowPlayingView()
                }
                .sheet(isPresented: $appState.isSettingsPresented) {
                    SettingsView()
                }
                .sheet(isPresented: $appState.isSignInPresented) {
                    YouTubeSignInView()
                }
        }
    }
}

private struct RootTabView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var audio: AudioEngine

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $appState.selectedTab) {
                HomeView()
                    .tabItem {
                        Label(AppTab.home.rawValue, systemImage: AppTab.home.systemImage)
                    }
                    .tag(AppTab.home)

                ExploreView()
                    .tabItem {
                        Label(AppTab.explore.rawValue, systemImage: AppTab.explore.systemImage)
                    }
                    .tag(AppTab.explore)

                SearchView()
                    .tabItem {
                        Label(AppTab.search.rawValue, systemImage: AppTab.search.systemImage)
                    }
                    .tag(AppTab.search)

                LibraryView()
                    .tabItem {
                        Label(AppTab.library.rawValue, systemImage: AppTab.library.systemImage)
                    }
                    .tag(AppTab.library)
            }

            if audio.currentSong != nil {
                MiniPlayerBar()
                    .padding(.bottom, 56)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: audio.currentSong != nil)
    }
}
