# BitChord for iPhone (iOS Port)

Native Swift & SwiftUI iPhone port of [kushagrasinghx/BitChord](https://github.com/kushagrasinghx/BitChord), structured with modular `BitChordCore` networking/parsing/DSP logic and an iOS 16+ SwiftUI + AVFoundation frontend.

## Implemented Features

- **YouTube Music InnerTube Client (`BitChordCore/InnerTube`)**:
  - Home (`FEmusic_home` + supplements + infinite continuation), Explore (`FEmusic_explore` + Moods & Genres colored grid), Search (live typeahead + All/Songs/Videos/Albums/Artists/Playlists/Library filters + recent history), Album/Playlist/Artist detail pages.
  - Multi-client stream resolution (`IOS`, `ANDROID_VR`, `VISIONOS`, `ANDROID_MUSIC`) selecting `AVPlayer`-compatible AAC/MP4 streams with bitrate ceilings and byte-range probing.
  - Google / YouTube Music sign-in via `WKWebView` with `SAPISIDHASH` request signing for Library, Liked Music, History, and Favorites.
- **Audio Engine (`iOSApp/Sources/Audio`)**:
  - Background audio (`AVAudioSession.playback`), Lock Screen & Control Center (`MPNowPlayingInfoCenter`, `MPRemoteCommandCenter`), and AirPlay (`AVRoutePickerView`).
  - Dual-deck `AVPlayer` equal-power crossfade (`0s / 3s / 6s / 9s / 12s`), playback speed (`0.5x–2.0x`), sleep timer (`15/30/45/60m` or stop after current track), and offline track downloads.
  - 3-tier queue engine (`USER_QUEUE`, `CONTEXT`, `AUTOPLAY` with `RDAMVM` station continuation) and shuffle/repeat rules matching BitChord.
- **Word-Synced Lyrics (`BitChordCore/Lyrics` & `SyncedLyricsView`)**:
  - Concurrent multi-provider race across `lrc.red`, `BiniLyrics` (ISRC identification), `BetterLyrics`, `BetterLyrics Portato`, `LyricsPlus`, `Unison`, `YouTube Music`, `YouTube Transcript`, `LRCLIB`, `KuGou`, and lazy `Genius` fallback.
  - Apple TTML syllable-level highlighting, duet alignment, background vocals (`x-bg`), Enhanced LRC, standard LRC, tap-to-seek, and manual provider picker.
- **Design & Equalizer**:
  - 6×6 `ArtworkMeshBackdrop` derived from cover art pixels + dynamic `ArtworkTintPalette` on release pages.
  - Stats for Nerds telemetry sheet, 7-Band Manual EQ + 2D Tone Pad + 16 presets.

## Building an `.ipa` or Running in Xcode

### Option 1: GitHub Actions (No local Xcode needed)
Push this directory to a GitHub repository and run the **Build BitChord iOS IPA** workflow (`.github/workflows/build-ipa.yml`). It runs `swift test`, generates `BitChord.xcodeproj` via XcodeGen, builds an unsigned Release archive on `macos-15`, and outputs `BitChord-iOS-unsigned.ipa` as a downloadable artifact (compatible with AltStore, SideStore, TrollStore, or re-signing).

### Option 2: Locally with Xcode
1. Install Xcode and XcodeGen (`brew install xcodegen`).
2. Run `xcodegen generate` in `BitChord-iOS/`.
3. Open `BitChord.xcodeproj`, select your signing team and iPhone target, and press Run (`⌘R`).
