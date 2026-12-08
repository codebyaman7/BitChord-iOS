import SwiftUI
import BitChordCore

@main
public struct BitChordApp: App {
    @StateObject private var appState = AppState.shared
    @StateObject private var audio = AudioEngine.shared

    public init() {
        UITabBar.appearance().isHidden = true
    }

    public var body: some Scene {
        WindowGroup {
            RootShellView()
                .environmentObject(appState)
                .environmentObject(audio)
                .preferredColorScheme(.dark)
                .tint(BitChordTheme.accentRed)
                .fullScreenCover(isPresented: $appState.isNowPlayingPresented) {
                    NowPlayingView()
                }
                .sheet(isPresented: $appState.isSettingsPresented) {
                    SettingsView()
                        .preferredColorScheme(.dark)
                }
                .sheet(isPresented: $appState.isSignInPresented) {
                    YouTubeSignInView()
                        .preferredColorScheme(.dark)
                }
        }
    }
}

private struct RootShellView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var audio: AudioEngine

    var body: some View {
        ZStack(alignment: .bottom) {
            BitChordTheme.oledBlack.ignoresSafeArea()

            TabView(selection: $appState.selectedTab) {
                HomeView()
                    .tag(AppTab.home)
                    .toolbar(.hidden, for: .tabBar)

                ExploreView()
                    .tag(AppTab.explore)
                    .toolbar(.hidden, for: .tabBar)

                SearchView()
                    .tag(AppTab.search)
                    .toolbar(.hidden, for: .tabBar)

                LibraryView()
                    .tag(AppTab.library)
                    .toolbar(.hidden, for: .tabBar)
            }

            // Bottom gradient fade + Floating MiniPlayer + BitChord Floating Glass Pill Nav Bar
            VStack(spacing: 10) {
                if audio.currentSong != nil {
                    MiniPlayerBar()
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                floatingBottomBar
            }
            .padding(.bottom, 8)
            .background(
                LinearGradient(
                    colors: [Color.black.opacity(0), Color.black.opacity(0.82), Color.black],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
            )
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: audio.currentSong != nil)
    }

    private var floatingBottomBar: some View {
        HStack(spacing: 4) {
            ForEach(AppTab.allCases) { tab in
                let selected = appState.selectedTab == tab
                Button {
                    appState.selectedTab = tab
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 17, weight: selected ? .semibold : .regular))
                        Text(tab.rawValue)
                            .font(.system(size: 10, weight: selected ? .semibold : .medium))
                    }
                    .foregroundColor(selected ? .white : .white.opacity(0.55))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        selected ? Color.white.opacity(0.14) : Color.clear,
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .stroke(Color.white.opacity(0.14), lineWidth: 0.6)
        )
        .shadow(color: .black.opacity(0.45), radius: 16, y: 8)
        .padding(.horizontal, 16)
    }
}
