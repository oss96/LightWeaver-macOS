import Foundation
import ImageIO
import LightWeaverCore

enum ProbeFailure: String, Error {
    case debugBuildRequired
    case isolatedEnvironmentRequired
    case keychainPolicyUnavailable
    case noActiveProfile
    case readOnlyStorage
    case reconnectRejected
    case noPlayableItem
    case detailUnavailable
    case searchMismatch
    case sourceUnavailable
    case sourceNegotiationIncomplete
    case unsafeImageOrigin
    case invalidImage
}

struct ProbeResult: Encodable {
    var passed = false
    var phase = "credentials"
    var failure: String?
    var endpoint: String?
    var counts: [String: Int] = [:]
    var capabilities: [String: Bool] = [:]
    var itemIDs: [String: String] = [:]
}

@main
struct ServerProbe {
    static func main() async {
        var result = ProbeResult()
        do {
            #if DEBUG
            if CommandLine.arguments.contains("--verify-keychain-policy") {
                _ = try NoninteractiveCredentials.suppressInteraction()
                result.phase = "keychainPolicy"
                result.capabilities["legacyKeychainInteractionDisabled"] = true
            } else {
                try await run(result: &result)
            }
            #else
            try await run(result: &result)
            #endif
            result.passed = true
        } catch let error as ProbeFailure {
            result.failure = error.rawValue
        } catch {
            result.failure = DiagnosticErrorSummary.describe(error)
        }
        if let encoded = try? JSONEncoder().encode(result) {
            FileHandle.standardOutput.write(encoded)
            FileHandle.standardOutput.write(Data([10]))
        }
        exit(result.passed ? 0 : 1)
    }

    static func run(result: inout ProbeResult) async throws {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        guard let snapshot = try VerificationCredentialSnapshot.make(
            environment: environment, source: NoninteractiveCredentials()
        ) else { throw ProbeFailure.isolatedEnvironmentRequired }
        guard let data = try snapshot.read(),
              let saved = try JSONDecoder().decode(CredentialProfiles.self, from: data).active
        else { throw ProbeFailure.noActiveProfile }
        guard let endpoint = JellyfinSession.normalize(saved.serverURL),
              var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        else { throw ProbeFailure.reconnectRejected }
        components.user = nil
        components.password = nil
        components.query = nil
        components.fragment = nil
        result.endpoint = components.url?.absoluteString
        let cacheDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("lightweaver-server-probe-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: cacheDirectory) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForRequest = 30
        let service = JellyfinService(
            deviceID: UUID().uuidString,
            deviceName: "LightWeaver Verification",
            metadataCache: MetadataCache(directory: cacheDirectory),
            sessionConfiguration: configuration
        )
        result.phase = "reconnect"
        guard await service.reconnect(saved), let session = await service.session else {
            throw ProbeFailure.reconnectRejected
        }
        result.capabilities["reconnect"] = true
        let unique = try await browseCandidates(service: service, result: &result)
        guard let chosen = unique.first(where: \.isPlayable) else {
            throw ProbeFailure.noPlayableItem
        }
        result.phase = "detail"
        guard let detail = try await service.item(itemID: chosen.id), detail.id == chosen.id else {
            throw ProbeFailure.detailUnavailable
        }
        result.itemIDs["playable"] = safeID(detail.id)
        result.counts["chapters"] = detail.chapters.count
        result.phase = "search"
        let search = try await service.search(term: detail.name, limit: 100)
        guard search.contains(where: { $0.id == detail.id }) else {
            throw ProbeFailure.searchMismatch
        }
        result.counts["searchMatches"] = search.count
        result.phase = "mediaSources"
        let sources = try await service.mediaSources(itemID: detail.id)
        guard let source = sources.first else { throw ProbeFailure.sourceUnavailable }
        result.counts["mediaSources"] = sources.count
        result.counts["audioTracks"] = source.streams.audio.count
        result.counts["subtitleTracks"] = source.streams.subtitles.count
        result.phase = "negotiation"
        let negotiated = try await service.playbackSource(
            for: detail, request: JellyfinPlaybackRequest(mediaSourceID: source.id)
        )
        result.capabilities["sourceNegotiation"] = negotiated.mediaSourceID == source.id
            && negotiated.playSessionID?.isEmpty == false
        guard result.capabilities["sourceNegotiation"] == true else {
            throw ProbeFailure.sourceNegotiationIncomplete
        }
        result.capabilities["negotiatedTranscode"] = negotiated.isTranscode
        try await probeTrickplay(
            service: service, session: session, candidates: unique, result: &result
        )
        result.phase = "complete"
        #else
        throw ProbeFailure.debugBuildRequired
        #endif
    }

    static func browseCandidates(service: JellyfinService, result: inout ProbeResult) async throws
    -> [MediaItem] {
        result.phase = "home"
        let libraries = try await service.libraries()
        let resume = try await service.resumeItems()
        let nextUp = try await service.nextUp()
        let latest = try await service.latest(libraryIDs: libraries.map(\.id))
        let favorites = try await service.favorites()
        result.counts.merge([
            "libraries": libraries.count, "resume": resume.count, "nextUp": nextUp.count,
            "latest": latest.count, "favorites": favorites.count,
        ]) { _, new in new }
        var candidates = resume + nextUp + latest
        result.phase = "library"
        for library in libraries.prefix(2) {
            let first = try await service.items(parentID: library.id, startIndex: 0, limit: 24)
            candidates.append(contentsOf: first.items)
            result.counts["libraryRows", default: 0] += first.items.count
            if first.totalCount > first.items.count {
                let second = try await service.items(
                    parentID: library.id, startIndex: first.items.count, limit: 24
                )
                let firstIDs = Set(first.items.map(\.id))
                result.capabilities["distinctLibraryPage"] = !second.items.isEmpty
                    && second.items.allSatisfy { !firstIDs.contains($0.id) }
                candidates.append(contentsOf: second.items)
            }
        }
        let unique = candidates.reduce(into: [MediaItem]()) { items, candidate in
            if !items.contains(where: { $0.id == candidate.id }) { items.append(candidate) }
        }
        return unique
    }

    static func probeTrickplay(
        service: JellyfinService,
        session: JellyfinSession,
        candidates: [MediaItem],
        result: inout ProbeResult
    ) async throws {
        result.phase = "trickplay"
        var inspected = 0
        for candidate in candidates.filter(\.isPlayable).prefix(12) {
            inspected += 1
            guard let info = try await service.trickplay(itemID: candidate.id) else { continue }
            let url = session.trickplayTileURL(
                itemID: candidate.id,
                width: info.width,
                sheetIndex: 0,
                mediaSourceID: info.mediaSourceID
            )
            let dimensions = try await imageDimensions(url: url, session: session)
            let columns = min(info.tileWidth, info.thumbnailCount)
            let rows = min(info.tileHeight, (info.thumbnailCount - 1) / info.tileWidth + 1)
            guard dimensions.width >= info.width * columns,
                  dimensions.height >= info.height * rows
            else {
                throw ProbeFailure.invalidImage
            }
            result.counts["trickplaySheetWidth"] = dimensions.width
            result.counts["trickplaySheetHeight"] = dimensions.height
            result.counts["trickplayThumbnails"] = info.thumbnailCount
            result.itemIDs["trickplay"] = safeID(candidate.id)
            result.capabilities["trickplayMetadataAndDecodedImage"] = true
            break
        }
        result.counts["trickplayItemsInspected"] = inspected
        result.capabilities["trickplayMetadataAndDecodedImage", default: false] =
            result.capabilities["trickplayMetadataAndDecodedImage"] ?? false
    }

    static func safeID(_ value: String) -> String? {
        value.allSatisfy { $0.isASCII && ($0.isHexDigit || $0 == "-") } ? value : nil
    }

    static func imageDimensions(url: URL, session: JellyfinSession) async throws
    -> (width: Int, height: Int) {
        guard url.scheme == session.serverURL.scheme, url.host == session.serverURL.host,
              url.port == session.serverURL.port else { throw ProbeFailure.unsafeImageOrigin }
        var request = URLRequest(url: url)
        request.setValue(session.authorizationHeader, forHTTPHeaderField: "Authorization")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForRequest = 30
        let client = URLSession(
            configuration: configuration, delegate: NoRedirect(), delegateQueue: nil
        )
        defer { client.invalidateAndCancel() }
        let (data, response) = try await client.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw ProbeFailure.invalidImage }
        return (image.width, image.height)
    }
}

final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
