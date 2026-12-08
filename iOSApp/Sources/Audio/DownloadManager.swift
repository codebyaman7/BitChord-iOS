import Foundation
import BitChordCore

@MainActor
public final class DownloadManager: ObservableObject {
    public static let shared = DownloadManager()

    @Published public private(set) var downloadedSongs: [Song] = []
    @Published public private(set) var activeDownloads: Set<String> = []
    @Published public private(set) var downloadProgress: [String: Double] = [:]

    private let directory: URL
    private let metadataURL: URL

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.directory = support.appendingPathComponent("BitChord/Downloads", isDirectory: true)
        self.metadataURL = directory.appendingPathComponent("downloads.json")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        loadIndex()
    }

    public func isDownloaded(_ videoId: String) -> Bool {
        localFileURL(for: videoId) != nil
    }

    public func localFileURL(for videoId: String) -> URL? {
        let file = directory.appendingPathComponent("\(videoId).m4a")
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    public func download(_ song: Song) {
        guard !activeDownloads.contains(song.videoId), !isDownloaded(song.videoId) else { return }
        activeDownloads.insert(song.videoId)
        downloadProgress[song.videoId] = 0.05

        Task {
            do {
                let resolved = try await StreamResolver.shared.resolve(videoId: song.videoId, maxKbps: Int.max)
                let targetURL = resolved.downloadURL ?? resolved.url
                var req = URLRequest(url: targetURL, timeoutInterval: 60)
                if resolved.downloadURL != nil {
                    for (k, v) in resolved.headers { req.setValue(v, forHTTPHeaderField: k) }
                }

                let (tempURL, resp) = try await URLSession.shared.download(for: req)
                guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    throw URLError(.badServerResponse)
                }

                let dest = directory.appendingPathComponent("\(song.videoId).m4a")
                if FileManager.default.fileExists(atPath: dest.path) {
                    try FileManager.default.removeItem(at: dest)
                }
                try FileManager.default.moveItem(at: tempURL, to: dest)

                var savedSong = song
                savedSong.localPath = dest.path
                savedSong.downloadFormat = "\(resolved.codec) \(resolved.bitrateKbps ?? 0) kbps"
                if !downloadedSongs.contains(where: { $0.videoId == song.videoId }) {
                    downloadedSongs.insert(savedSong, at: 0)
                }
                saveIndex()
                activeDownloads.remove(song.videoId)
                downloadProgress.removeValue(forKey: song.videoId)
            } catch {
                activeDownloads.remove(song.videoId)
                downloadProgress.removeValue(forKey: song.videoId)
            }
        }
    }

    public func deleteDownload(_ videoId: String) {
        let file = directory.appendingPathComponent("\(videoId).m4a")
        try? FileManager.default.removeItem(at: file)
        downloadedSongs.removeAll { $0.videoId == videoId }
        saveIndex()
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: metadataURL),
              let songs = try? JSONDecoder().decode([Song].self, from: data) else {
            return
        }
        downloadedSongs = songs.filter { isDownloaded($0.videoId) }
    }

    private func saveIndex() {
        if let data = try? JSONEncoder().encode(downloadedSongs) {
            try? data.write(to: metadataURL, options: .atomic)
        }
    }
}
