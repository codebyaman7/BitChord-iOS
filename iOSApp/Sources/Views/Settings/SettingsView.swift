import SwiftUI
import BitChordCore

public struct SettingsView: View {
    @ObservedObject private var appState = AppState.shared
    @ObservedObject private var audio = AudioEngine.shared
    @Environment(\.dismiss) private var dismiss

    public init() {}

    public var body: some View {
        NavigationStack {
            List {
                Section("Account") {
                    if let acc = appState.account {
                        HStack(spacing: 12) {
                            ArtworkImage(urlString: acc.thumbnailUrl, targetPx: 96, cornerRadius: 20, isCircle: true)
                                .frame(width: 40, height: 40)
                            VStack(alignment: .leading) {
                                Text(acc.name).font(.headline)
                                if !acc.email.isEmpty {
                                    Text(acc.email).font(.caption).foregroundColor(.secondary)
                                }
                            }
                            Spacer()
                            Button("Sign Out", role: .destructive) {
                                appState.signOut()
                            }
                        }
                    } else {
                        Button("Sign in with Google / YouTube Music") {
                            appState.isSignInPresented = true
                        }
                        .foregroundColor(BitChordTheme.accentRed)
                    }
                }

                Section("Audio Quality") {
                    Picker("Wi-Fi Quality", selection: $appState.wifiQuality) {
                        ForEach(AudioQualityTier.allCases) { tier in
                            Text(tier.rawValue).tag(tier)
                        }
                    }
                    Picker("Cellular Quality", selection: $appState.cellularQuality) {
                        ForEach(AudioQualityTier.allCases) { tier in
                            Text(tier.rawValue).tag(tier)
                        }
                    }
                    Button("Clear Stream URL Cache") {
                        Task { await StreamResolver.shared.forgetCachedStreams() }
                    }
                }

                Section("Playback") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Crossfade")
                            Spacer()
                            Text(appState.crossfadeSeconds == 0 ? "Off" : "\(Int(appState.crossfadeSeconds))s")
                                .foregroundColor(.secondary)
                        }
                        Slider(value: $appState.crossfadeSeconds, in: 0...12, step: 3)
                            .tint(BitChordTheme.accentRed)
                    }

                    NavigationLink {
                        EqualizerView()
                    } label: {
                        HStack {
                            Text("Equalizer")
                            Spacer()
                            Text(appState.eqUseTonePad ? "Tone Pad" : appState.eqPreset.rawValue)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                Section("Lyrics") {
                    Toggle("Prefer Word-Synced Lyrics", isOn: $appState.preferSyllableSync)
                        .tint(BitChordTheme.accentRed)

                    NavigationLink("Lyrics Providers & Order") {
                        LyricsProvidersSettingsView()
                    }

                    Button("Clear Lyrics Cache") {
                        Task { await LyricsRepository.shared.clearCache() }
                    }
                }

                Section("Appearance") {
                    Toggle("Reduce Motion", isOn: $appState.reduceMotion)
                        .tint(BitChordTheme.accentRed)
                }

                Section("About BitChord iOS") {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text("1.10.1 (iOS Port)").foregroundColor(.secondary)
                    }
                    Link("BitChord on GitHub", destination: URL(string: "https://github.com/kushagrasinghx/BitChord")!)
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

public struct LyricsProvidersSettingsView: View {
    @ObservedObject private var appState = AppState.shared

    public init() {}

    public var body: some View {
        List {
            Section(footer: Text("Enabled sources are queried in parallel and selected by priority order.")) {
                ForEach(appState.lyricsSourceOrder) { src in
                    Toggle(isOn: Binding(
                        get: { appState.enabledLyricsSources.contains(src) },
                        set: { enabled in
                            if enabled {
                                appState.enabledLyricsSources.insert(src)
                            } else {
                                appState.enabledLyricsSources.remove(src)
                            }
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(src.label).font(.body.weight(.medium))
                                if src.wordSynced {
                                    Text("SYLLABLE")
                                        .font(.system(size: 9, weight: .bold))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(BitChordTheme.accentRed.opacity(0.18), in: Capsule())
                                        .foregroundColor(BitChordTheme.accentRed)
                                }
                            }
                            Text(src.detail)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .tint(BitChordTheme.accentRed)
                }
                .onMove { src, dst in
                    appState.lyricsSourceOrder.move(fromOffsets: src, toOffset: dst)
                }
            }
        }
        .navigationTitle("Lyrics Sources")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                EditButton()
            }
        }
    }
}
