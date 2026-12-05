import Foundation

/// An established server session: which server to reach, the token every request carries,
/// and the user it acts as.
///
/// Immutable and `Sendable`, so every URL handed to mpv, to the image cache or to an
/// external player is a pure function of the session rather than a read of live service
/// state. `JellyfinService` owns the mutable "is there a session at all" question; nothing
/// downstream of it needs to.
public struct JellyfinSession: Equatable, Sendable {
    /// Base URL, already normalized: scheme present, no trailing slash.
    public let serverURL: URL
    public let accessToken: String
    /// Jellyfin user id. The server returns ids as 32 unhyphenated hex characters and the
    /// SDK models them as strings, so they are carried verbatim and never reformatted.
    public let userID: String

    public init(serverURL: URL, accessToken: String, userID: String) {
        self.serverURL = serverURL
        self.accessToken = accessToken
        self.userID = userID
    }

    /// The header mpv authenticates stream requests with, which is what keeps the token out
    /// of the URLs that reach `mpv.log` and the diagnostic bundle.
    public var authorizationHeader: String {
        "MediaBrowser Token=\"\(accessToken)\""
    }

    /// Accepts what a user types — `192.168.1.10:8096`, a trailing slash, stray whitespace —
    /// and returns the base URL the rest of the layer assumes.
    ///
    /// Missing schemes become `http`, not `https`: these servers are overwhelmingly
    /// LAN-direct and plain HTTP, so guessing TLS turns a working address into a handshake
    /// error the user cannot act on.
    public static func normalize(_ raw: String) -> URL? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        guard !trimmed.isEmpty else { return nil }
        // Only the scheme is lowercased. A typed `HTTPS://` is a valid URL that every
        // request honours, but code downstream string-compares the scheme — the SDK picks
        // `wss` over `ws` that way — and would quietly take the wrong branch.
        if let separator = trimmed.range(of: "://") {
            let scheme = trimmed[trimmed.startIndex..<separator.lowerBound].lowercased()
            trimmed.replaceSubrange(trimmed.startIndex..<separator.lowerBound, with: scheme)
        }
        if !trimmed.hasPrefix("http://"), !trimmed.hasPrefix("https://") {
            trimmed = "http://" + trimmed
        }
        guard let url = URL(string: trimmed), url.host?.isEmpty == false else { return nil }
        return url
    }

    // MARK: - Stream URLs

    /// Direct-play stream URL. mpv authenticates it with ``authorizationHeader``.
    public func streamURL(itemID: String, mediaSourceID: String? = nil) -> URL {
        var query = [URLQueryItem(name: "static", value: "true")]
        if let mediaSourceID {
            query.append(URLQueryItem(name: "MediaSourceId", value: mediaSourceID))
        }
        return appending("Videos/\(itemID)/stream", query)
    }

    /// Self-authenticating stream URL for use *outside* the app ("Copy stream URL"):
    /// external players cannot send our auth header, so the token rides in the query.
    /// Treat the result as a credential, because it is one.
    public func shareableStreamURL(itemID: String) -> URL {
        streamURL(itemID: itemID)
            .appending(queryItems: [URLQueryItem(name: "ApiKey", value: accessToken)])
    }

    /// Download URL: the plain static stream for original quality, or the server
    /// transcoder's h264/aac output when a `maxWidth` tier was picked.
    public func downloadURL(
        itemID: String,
        mediaSourceID: String? = nil,
        maxWidth: Int? = nil,
        videoBitRate: Int? = nil,
        container: String? = nil
    ) -> URL {
        var path = "Videos/\(itemID)/stream"
        if maxWidth != nil, let container, !container.isEmpty {
            path += ".\(container)"
        }

        var query: [URLQueryItem] = []
        if let maxWidth {
            query.append(URLQueryItem(name: "static", value: "false"))
            query.append(URLQueryItem(name: "videoCodec", value: "h264"))
            query.append(URLQueryItem(name: "audioCodec", value: "aac"))
            query.append(URLQueryItem(name: "maxWidth", value: String(maxWidth)))
            if let videoBitRate {
                query.append(URLQueryItem(name: "videoBitRate", value: String(videoBitRate)))
            }
        } else {
            query.append(URLQueryItem(name: "static", value: "true"))
        }
        if let mediaSourceID, !mediaSourceID.isEmpty {
            query.append(URLQueryItem(name: "mediaSourceId", value: mediaSourceID))
        }
        return appending(path, query)
    }

    // MARK: - Image URLs

    public func primaryImageURL(itemID: String, tag: String?, maxWidth: Int = 300) -> URL {
        appending(
            "Items/\(itemID)/Images/Primary",
            imageQuery(maxWidth: maxWidth, quality: 90, tag: tag)
        )
    }

    public func backdropImageURL(itemID: String, tag: String?, maxWidth: Int = 1280) -> URL {
        appending(
            "Items/\(itemID)/Images/Backdrop",
            imageQuery(maxWidth: maxWidth, quality: 80, tag: tag)
        )
    }

    /// Tile-sheet JPEG for a trickplay bucket. Fetched through the image cache, which sends
    /// ``authorizationHeader``.
    public func trickplayTileURL(
        itemID: String,
        width: Int,
        sheetIndex: Int,
        mediaSourceID: String
    ) -> URL {
        appending(
            "Videos/\(itemID)/Trickplay/\(width)/\(sheetIndex).jpg",
            [URLQueryItem(name: "mediaSourceId", value: mediaSourceID)]
        )
    }

    // MARK: - Server-relative paths

    /// Resolves a path the server handed us (a subtitle `DeliveryUrl`, a `TranscodingUrl`)
    /// against the server URL. An already-absolute URL is returned unchanged — that is what
    /// the server sends for externally hosted subtitle files.
    public func resolve(path: String) -> URL? {
        if let absolute = URL(string: path), absolute.scheme != nil {
            return absolute
        }
        guard !path.isEmpty else { return nil }
        let separator = path.hasPrefix("/") ? "" : "/"
        return URL(string: serverURL.absoluteString + separator + path)
    }

    // MARK: - Composition

    private func appending(_ path: String, _ query: [URLQueryItem]) -> URL {
        let base = serverURL.appending(path: path, directoryHint: .notDirectory)
        return query.isEmpty ? base : base.appending(queryItems: query)
    }

    private func imageQuery(maxWidth: Int, quality: Int, tag: String?) -> [URLQueryItem] {
        var query = [
            URLQueryItem(name: "maxWidth", value: String(maxWidth)),
            URLQueryItem(name: "quality", value: String(quality)),
        ]
        if let tag {
            query.append(URLQueryItem(name: "tag", value: tag))
        }
        return query
    }
}
