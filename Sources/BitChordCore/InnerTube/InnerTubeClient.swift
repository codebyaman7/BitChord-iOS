import Foundation
import CommonCrypto

public struct PlayerClientProfile: Sendable, Hashable {
    public let clientName: String
    public let clientId: String
    public let clientVersion: String
    public let userAgent: String
    public let osName: String?
    public let osVersion: String?
    public let deviceMake: String?
    public let deviceModel: String?
    public let platform: String?
    public let origin: String?
    public let supportsCookies: Bool

    public var referer: String? {
        origin.map { "\($0)/" }
    }

    public func mediaHeaders() -> [String: String] {
        var headers = ["User-Agent": userAgent]
        if let origin = origin { headers["Origin"] = origin }
        if let referer = referer { headers["Referer"] = referer }
        return headers
    }

    public static let ios = PlayerClientProfile(
        clientName: "IOS",
        clientId: "5",
        clientVersion: "21.29.1",
        userAgent: "com.google.ios.youtube/21.29.1 (iPhone16,2; U; CPU iOS 18_5 like Mac OS X;)",
        osName: "iOS",
        osVersion: "18.5.22F76",
        deviceMake: "Apple",
        deviceModel: "iPhone16,2",
        platform: "MOBILE",
        origin: nil,
        supportsCookies: false
    )

    public static let androidVR = PlayerClientProfile(
        clientName: "ANDROID_VR",
        clientId: "28",
        clientVersion: "1.65.10",
        userAgent: "com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
        osName: "Android",
        osVersion: "12L",
        deviceMake: "Oculus",
        deviceModel: "Quest 3",
        platform: "MOBILE",
        origin: nil,
        supportsCookies: false
    )

    public static let visionOS = PlayerClientProfile(
        clientName: "VISIONOS",
        clientId: "101",
        clientVersion: "0.1",
        userAgent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
        osName: "VISION_OS",
        osVersion: "2.0",
        deviceMake: "Apple",
        deviceModel: "RealityDevice14,1",
        platform: "MOBILE",
        origin: nil,
        supportsCookies: false
    )

    public static let androidMusic = PlayerClientProfile(
        clientName: "ANDROID_MUSIC",
        clientId: "21",
        clientVersion: "8.39.42",
        userAgent: "com.google.android.apps.youtube.music/8.39.42 (Linux; U; Android 15; en_US; Pixel 9 Pro; Build/AP4A.250205.002) gzip",
        osName: "Android",
        osVersion: "15",
        deviceMake: "Google",
        deviceModel: "Pixel 9 Pro",
        platform: "MOBILE",
        origin: nil,
        supportsCookies: false
    )

    public static let webRemix = PlayerClientProfile(
        clientName: "WEB_REMIX",
        clientId: "67",
        clientVersion: "1.20260707.12.00",
        userAgent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36",
        osName: nil,
        osVersion: nil,
        deviceMake: nil,
        deviceModel: nil,
        platform: "DESKTOP",
        origin: "https://music.youtube.com",
        supportsCookies: true
    )
}

public enum InnerTubeError: Error, LocalizedError {
    case invalidURL
    case httpError(Int, String)
    case invalidJSON
    case apiError(String)
    case notSignedIn

    public var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid InnerTube URL"
        case .httpError(let code, let msg): return "HTTP \(code): \(msg)"
        case .invalidJSON: return "Invalid InnerTube response"
        case .apiError(let msg): return msg
        case .notSignedIn: return "Sign in with YouTube Music to use this feature"
        }
    }
}

/// Native Swift InnerTube client modeled after BitChord's `Innertube.kt`.
public actor InnerTubeClient {
    public static let shared = InnerTubeClient()

    private let musicBase = "https://music.youtube.com/youtubei/v1"
    private let youtubeBase = "https://www.youtube.com/youtubei/v1"
    private let musicOrigin = "https://music.youtube.com"
    private let youtubeOrigin = "https://www.youtube.com"
    private let webUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36"

    private let session: URLSession
    private var cookie: String?
    private var visitorData: String?
    private var visitorIsSessionBound = false
    private var webRemixVersion = "1.20260707.12.00"
    private var dataSyncId: String?
    private var pageId: String?
    private var authUser: String = "0"

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public var isSignedIn: Bool {
        guard let c = cookie, !c.isEmpty else { return false }
        return sapisidFrom(c) != nil
    }

    public func setSession(
        cookie: String?,
        dataSyncId: String? = nil,
        pageId: String? = nil,
        authUser: String? = nil,
        visitorData: String? = nil
    ) {
        if self.cookie != cookie {
            self.cookie = cookie
            self.dataSyncId = dataSyncId
            self.pageId = pageId
            self.authUser = authUser ?? "0"
            if let vd = visitorData, !vd.isEmpty {
                self.visitorData = vd
                self.visitorIsSessionBound = true
            } else {
                self.visitorData = nil
                self.visitorIsSessionBound = false
            }
        } else {
            if let dataSyncId = dataSyncId { self.dataSyncId = dataSyncId }
            if let pageId = pageId { self.pageId = pageId }
            if let authUser = authUser { self.authUser = authUser }
        }
    }

    public func currentLocale() -> (hl: String, gl: String) {
        let locale = Locale.current
        let lang = locale.language.languageCode?.identifier ?? "en"
        let region = locale.region?.identifier ?? "US"
        return (lang, region)
    }

    @discardableResult
    public func ensureVisitorData(refresh: Bool = false) async -> String? {
        if !refresh, let visitorData = visitorData { return visitorData }
        guard let url = URL(string: "https://www.youtube.com/sw.js_data") else { return visitorData }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue(webUserAgent, forHTTPHeaderField: "User-Agent")
        do {
            let (data, _) = try await session.data(for: req)
            guard var text = String(data: data, encoding: .utf8) else { return visitorData }
            if let newlineIdx = text.firstIndex(of: "\n") {
                text = String(text[text.index(after: newlineIdx)...])
            } else if text.count > 5 {
                text = String(text.dropFirst(5))
            }
            if let jsonData = text.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: jsonData),
               let found = findVisitorData(in: json) {
                if refresh || !visitorIsSessionBound {
                    self.visitorData = found
                    self.visitorIsSessionBound = false
                }
            }
        } catch {
            // Keep existing visitorData if any
        }
        return self.visitorData
    }

    private func findVisitorData(in node: Any) -> String? {
        if let str = node as? String {
            if str.hasPrefix("Cg") && str.count >= 40 {
                return str
            }
            return nil
        }
        if let arr = node as? [Any] {
            for item in arr {
                if let found = findVisitorData(in: item) { return found }
            }
        }
        return nil
    }

    // MARK: - High-Level Endpoints

    public func browse(browseId: String, params: String? = nil, language: String? = nil) async throws -> [String: Any] {
        var extras: [String: Any] = ["browseId": browseId]
        if let params = params { extras["params"] = params }
        return try await postMusic(endpoint: "browse", language: language, bodyExtras: extras)
    }

    public func browseContinuation(token: String) async throws -> [String: Any] {
        return try await postMusic(
            endpoint: "browse",
            query: ["ctoken": token, "continuation": token, "type": "next"],
            bodyExtras: ["continuation": token]
        )
    }

    public func browseMobile(browseId: String, params: String? = nil) async throws -> [String: Any] {
        var extras: [String: Any] = ["browseId": browseId]
        if let params = params { extras["params"] = params }
        return try await postMusicAnonymous(
            endpoint: "browse",
            client: .androidMusic,
            bodyExtras: extras
        )
    }

    public func search(query: String, params: String? = nil, anonymous: Bool = true) async throws -> [String: Any] {
        var extras: [String: Any] = ["query": query]
        if let params = params { extras["params"] = params }
        if anonymous {
            return try await postMusicAnonymous(endpoint: "search", bodyExtras: extras)
        } else {
            return try await postMusic(endpoint: "search", bodyExtras: extras)
        }
    }

    public func searchContinuation(token: String) async throws -> [String: Any] {
        return try await postMusic(
            endpoint: "search",
            query: ["ctoken": token, "continuation": token, "type": "next"],
            bodyExtras: ["continuation": token]
        )
    }

    public func searchSuggestions(input: String) async throws -> [String: Any] {
        return try await postMusic(endpoint: "music/get_search_suggestions", bodyExtras: ["input": input])
    }

    public func next(videoId: String) async throws -> [String: Any] {
        return try await postMusic(
            endpoint: "next",
            bodyExtras: [
                "videoId": videoId,
                "playlistId": "RDAMVM\(videoId)",
                "isAudioOnly": true
            ]
        )
    }

    public func nextPlaylist(playlistId: String, videoId: String? = nil, params: String? = nil) async throws -> [String: Any] {
        var extras: [String: Any] = [
            "playlistId": playlistId,
            "isAudioOnly": true
        ]
        if let videoId = videoId { extras["videoId"] = videoId }
        if let params = params { extras["params"] = params }
        return try await postMusic(endpoint: "next", bodyExtras: extras)
    }

    public func transcript(videoId: String) async throws -> [String: Any] {
        let idBytes = Array(videoId.utf8)
        let proto = Data([10, UInt8(idBytes.count)] + idBytes)
        return try await postMusic(endpoint: "get_transcript", bodyExtras: ["params": proto.base64EncodedString()])
    }

    public func accountMenu() async throws -> [String: Any] {
        return try await postMusic(endpoint: "account/account_menu", bodyExtras: [:])
    }

    public func accountsList() async throws -> [String: Any] {
        return try await postMusic(endpoint: "account/accounts_list", bodyExtras: [:])
    }

    public func rate(videoId: String, status: LikeStatus) async throws {
        guard isSignedIn else { throw InnerTubeError.notSignedIn }
        let endpoint: String
        switch status {
        case .like: endpoint = "like/like"
        case .dislike: endpoint = "like/dislike"
        case .indifferent: endpoint = "like/removelike"
        }
        let resp = try await postMusic(endpoint: endpoint, bodyExtras: ["target": ["videoId": videoId]])
        if let err = resp["error"] as? [String: Any], let msg = err["message"] as? String {
            throw InnerTubeError.apiError(msg)
        }
    }

    public func ratePlaylist(playlistId: String, saved: Bool) async throws {
        guard isSignedIn else { throw InnerTubeError.notSignedIn }
        let endpoint = saved ? "like/like" : "like/removelike"
        let resp = try await postMusic(endpoint: endpoint, bodyExtras: ["target": ["playlistId": playlistId]])
        if let err = resp["error"] as? [String: Any], let msg = err["message"] as? String {
            throw InnerTubeError.apiError(msg)
        }
    }

    public func setSubscribed(channelId: String, subscribed: Bool) async throws {
        guard isSignedIn else { throw InnerTubeError.notSignedIn }
        let endpoint = subscribed ? "subscription/subscribe" : "subscription/unsubscribe"
        let resp = try await postMusic(endpoint: endpoint, bodyExtras: ["channelIds": [channelId]])
        if let err = resp["error"] as? [String: Any], let msg = err["message"] as? String {
            throw InnerTubeError.apiError(msg)
        }
    }

    public func player(videoId: String, client: PlayerClientProfile) async throws -> [String: Any] {
        await ensureVisitorData()
        let (hl, gl) = currentLocale()
        let host = client.clientName == "WEB_REMIX" ? musicBase : youtubeBase
        guard var comps = URLComponents(string: "\(host)/player") else { throw InnerTubeError.invalidURL }
        comps.queryItems = [URLQueryItem(name: "prettyPrint", value: "false")]
        guard let url = comps.url else { throw InnerTubeError.invalidURL }

        var req = URLRequest(url: url, timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(client.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(client.clientId, forHTTPHeaderField: "X-YouTube-Client-Name")
        req.setValue(client.clientVersion, forHTTPHeaderField: "X-YouTube-Client-Version")
        if let vd = visitorData { req.setValue(vd, forHTTPHeaderField: "X-Goog-Visitor-Id") }
        if let origin = client.origin {
            req.setValue(origin, forHTTPHeaderField: "Origin")
            req.setValue(origin, forHTTPHeaderField: "X-Origin")
            req.setValue("\(origin)/", forHTTPHeaderField: "Referer")
        }
        if client.supportsCookies, let cookie = cookie, !cookie.isEmpty {
            req.setValue(cookie, forHTTPHeaderField: "Cookie")
            req.setValue(authUser, forHTTPHeaderField: "X-Goog-AuthUser")
            if let pid = pageId { req.setValue(pid, forHTTPHeaderField: "X-Goog-PageId") }
            if let sapisid = sapisidFrom(cookie) {
                req.setValue(sapisidHash(sapisid, origin: client.origin ?? musicOrigin), forHTTPHeaderField: "Authorization")
            }
        }

        var clientObj: [String: Any] = [
            "clientName": client.clientName,
            "clientVersion": client.clientVersion,
            "hl": hl,
            "gl": gl
        ]
        if let vd = visitorData { clientObj["visitorData"] = vd }
        if let osName = client.osName { clientObj["osName"] = osName }
        if let osVersion = client.osVersion { clientObj["osVersion"] = osVersion }
        if let make = client.deviceMake { clientObj["deviceMake"] = make }
        if let model = client.deviceModel { clientObj["deviceModel"] = model }
        if let platform = client.platform { clientObj["platform"] = platform }

        var userObj: [String: Any] = ["lockedSafetyMode": false]
        if client.supportsCookies, let dsid = dataSyncId {
            userObj["onBehalfOfUser"] = dsid
        }

        let payload: [String: Any] = [
            "context": [
                "client": clientObj,
                "user": userObj,
                "request": ["useSsl": true]
            ],
            "videoId": videoId,
            "contentCheckOk": true,
            "racyCheckOk": true,
            "playbackContext": [
                "contentPlaybackContext": [
                    "html5Preference": "HTML5_PREF_WANTS"
                ]
            ]
        ]

        req.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw InnerTubeError.httpError(http.statusCode, "player failed")
        }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw InnerTubeError.invalidJSON
        }
        return obj
    }

    // MARK: - YouTube Lyrics Helpers

    public func fetchYouTubeMusicLyrics(videoId: String) async -> [LyricLine]? {
        guard let nextResp = try? await next(videoId: videoId) else { return nil }
        let tabs = InnerTubeParser.collectObjects(in: nextResp, named: "tabRenderer")
        let lyricsTab = tabs.first { tab in
            InnerTubeParser.youtubeStrings(in: tab).contains { $0.caseInsensitiveCompare("Lyrics") == .orderedSame }
        } ?? (tabs.count > 1 ? tabs[1] : nil)

        guard let tab = lyricsTab,
              let browseEndpoint = InnerTubeParser.collectObjects(in: tab, named: "browseEndpoint").first,
              let browseId = browseEndpoint["browseId"] as? String else {
            return nil
        }
        let params = browseEndpoint["params"] as? String
        if let mobile = try? await browseMobile(browseId: browseId, params: params) {
            if let timed = InnerTubeParser.parseTimedLyrics(mobile), !timed.isEmpty {
                return timed
            }
            if let plain = InnerTubeParser.parsePlainLyrics(mobile), !plain.isEmpty {
                return plain
            }
        }
        if let web = try? await browse(browseId: browseId, params: params),
           let plain = InnerTubeParser.parsePlainLyrics(web), !plain.isEmpty {
            return plain
        }
        return nil
    }

    public func fetchYouTubeTranscriptLyrics(videoId: String) async -> [LyricLine]? {
        guard let resp = try? await transcript(videoId: videoId) else { return nil }
        return InnerTubeParser.parseTranscriptLyrics(resp)
    }

    // MARK: - Core HTTP Request Plumbing

    private func postMusic(
        endpoint: String,
        query: [String: String] = [:],
        language: String? = nil,
        bodyExtras: [String: Any]
    ) async throws -> [String: Any] {
        await ensureVisitorData()
        let (defaultHl, gl) = currentLocale()
        let hl = language ?? defaultHl

        guard var comps = URLComponents(string: "\(musicBase)/\(endpoint)") else {
            throw InnerTubeError.invalidURL
        }
        var items = [
            URLQueryItem(name: "prettyPrint", value: "false"),
            URLQueryItem(name: "hl", value: hl)
        ]
        for (k, v) in query { items.append(URLQueryItem(name: k, value: v)) }
        comps.queryItems = items
        guard let url = comps.url else { throw InnerTubeError.invalidURL }

        var req = URLRequest(url: url, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(webUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(musicOrigin, forHTTPHeaderField: "Origin")
        req.setValue(musicOrigin, forHTTPHeaderField: "X-Origin")
        req.setValue("\(musicOrigin)/", forHTTPHeaderField: "Referer")
        req.setValue(PlayerClientProfile.webRemix.clientId, forHTTPHeaderField: "X-YouTube-Client-Name")
        req.setValue(webRemixVersion, forHTTPHeaderField: "X-YouTube-Client-Version")
        req.setValue("\(hl),en;q=0.9", forHTTPHeaderField: "Accept-Language")
        if let vd = visitorData { req.setValue(vd, forHTTPHeaderField: "X-Goog-Visitor-Id") }

        if let cookie = cookie, !cookie.isEmpty {
            req.setValue(cookie, forHTTPHeaderField: "Cookie")
            req.setValue(authUser, forHTTPHeaderField: "X-Goog-AuthUser")
            if let pid = pageId { req.setValue(pid, forHTTPHeaderField: "X-Goog-PageId") }
            if let sapisid = sapisidFrom(cookie) {
                req.setValue(sapisidHash(sapisid, origin: musicOrigin), forHTTPHeaderField: "Authorization")
            }
        }

        var clientObj: [String: Any] = [
            "clientName": "WEB_REMIX",
            "clientVersion": webRemixVersion,
            "hl": hl,
            "gl": gl
        ]
        if let vd = visitorData { clientObj["visitorData"] = vd }

        var userObj: [String: Any] = ["lockedSafetyMode": false]
        if let dsid = dataSyncId { userObj["onBehalfOfUser"] = dsid }

        var body: [String: Any] = [
            "context": [
                "client": clientObj,
                "user": userObj,
                "request": ["useSsl": true]
            ]
        ]
        for (k, v) in bodyExtras { body[k] = v }

        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw InnerTubeError.httpError(http.statusCode, "\(endpoint) failed")
        }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw InnerTubeError.invalidJSON
        }
        if visitorData == nil,
           let rc = obj["responseContext"] as? [String: Any],
           let vd = rc["visitorData"] as? String {
            self.visitorData = vd
        }
        return obj
    }

    private func postMusicAnonymous(
        endpoint: String,
        client: PlayerClientProfile = .webRemix,
        bodyExtras: [String: Any]
    ) async throws -> [String: Any] {
        await ensureVisitorData()
        let (hl, gl) = currentLocale()
        guard var comps = URLComponents(string: "\(musicBase)/\(endpoint)") else {
            throw InnerTubeError.invalidURL
        }
        comps.queryItems = [
            URLQueryItem(name: "prettyPrint", value: "false"),
            URLQueryItem(name: "hl", value: hl)
        ]
        guard let url = comps.url else { throw InnerTubeError.invalidURL }

        var req = URLRequest(url: url, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(client.userAgent, forHTTPHeaderField: "User-Agent")
        if let origin = client.origin {
            req.setValue(origin, forHTTPHeaderField: "Origin")
            req.setValue(origin, forHTTPHeaderField: "X-Origin")
            req.setValue("\(origin)/", forHTTPHeaderField: "Referer")
        }
        req.setValue(client.clientId, forHTTPHeaderField: "X-YouTube-Client-Name")
        req.setValue(client.clientVersion, forHTTPHeaderField: "X-YouTube-Client-Version")
        if let vd = visitorData { req.setValue(vd, forHTTPHeaderField: "X-Goog-Visitor-Id") }

        var clientObj: [String: Any] = [
            "clientName": client.clientName,
            "clientVersion": client.clientVersion,
            "hl": hl,
            "gl": gl
        ]
        if let vd = visitorData { clientObj["visitorData"] = vd }

        var body: [String: Any] = [
            "context": [
                "client": clientObj,
                "user": ["lockedSafetyMode": false],
                "request": ["useSsl": true]
            ]
        ]
        for (k, v) in bodyExtras { body[k] = v }

        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw InnerTubeError.httpError(http.statusCode, "\(endpoint) failed")
        }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw InnerTubeError.invalidJSON
        }
        return obj
    }

    // MARK: - SAPISIDHASH Signing

    private func sapisidFrom(_ cookieHeader: String) -> String? {
        var jar: [String: String] = [:]
        for part in cookieHeader.split(separator: ";") {
            let kv = part.split(separator: "=", maxSplits: 1)
            guard kv.count == 2 else { continue }
            let k = kv[0].trimmingCharacters(in: .whitespaces)
            let v = kv[1].trimmingCharacters(in: .whitespaces)
            if !k.isEmpty && !v.isEmpty { jar[k] = v }
        }
        for name in ["SAPISID", "__Secure-3PAPISID", "__Secure-1PAPISID"] {
            if let val = jar[name] { return val }
        }
        return nil
    }

    private func sapisidHash(_ sapisid: String, origin: String) -> String {
        let timestamp = Int(Date().timeIntervalSince1970)
        let raw = "\(timestamp) \(sapisid) \(origin)"
        let data = Data(raw.utf8)
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA1_DIGEST_LENGTH))
        data.withUnsafeBytes { bytes in
            _ = CC_SHA1(bytes.baseAddress, CC_LONG(data.count), &digest)
        }
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "SAPISIDHASH \(timestamp)_\(hex)"
    }
}
