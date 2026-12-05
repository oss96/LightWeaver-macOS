import AppKit
import Foundation
import LightWeaverCore
import SwiftUI
import Testing
import os

@testable import LightWeaverUI

private final class ArtworkProtocol: URLProtocol, @unchecked Sendable {
    static let requests = OSAllocatedUnfairLock(initialState: [URLRequest]())
    static let png =
        Data(
            base64Encoded:
                "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lE"
                + "QVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII="
        ) ?? Data()

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requests.withLock { $0.append(request) }
        let delay = request.url?.path == "/slow.jpg" ? 0.04 : 0
        DispatchQueue.global().asyncAfter(deadline: .now() + delay) { [self] in
            guard let url = request.url,
                  let response = HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: nil
                  )
            else { return }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(
                self,
                didLoad: url.path == "/slow.jpg" ? Data("invalid image".utf8) : Self.png
            )
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}

@Suite("Cached production artwork", .serialized)
@MainActor
struct CachedArtworkTests {
    private func cache(directory: URL) -> (ImageCache, URLSession) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ArtworkProtocol.self]
        ArtworkProtocol.requests.withLock { $0 = [] }
        let session = URLSession(configuration: configuration)
        return (ImageCache(directory: directory, session: session), session)
    }

    @Test("Artwork sends current server credentials and withholds them from other origins")
    func authorization() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let (cache, transport) = cache(directory: directory)
        defer { transport.invalidateAndCancel() }
        let server = try #require(URL(string: "https://fixture.invalid/jellyfin"))
        let session = JellyfinSession(serverURL: server, accessToken: "dummy", userID: "viewer")
        let context = ArtworkContext(session: session, cache: cache)
        let model = CachedArtworkModel()
        let artwork = try #require(
            URL(string: "https://fixture.invalid/jellyfin/Items/film/Images/Primary")
        )
        await model.load(url: artwork, context: context)
        guard case .success = model.phase else {
            Issue.record("Protected artwork did not decode")
            return
        }
        #expect(
            ArtworkProtocol.requests.withLock {
                $0.first?.value(forHTTPHeaderField: "Authorization")
            }
            == session.authorizationHeader
        )
        let foreign = try #require(URL(string: "https://other.invalid/poster.jpg"))
        await model.load(url: foreign, context: context)
        #expect(
            ArtworkProtocol.requests.withLock {
                $0.last?.value(forHTTPHeaderField: "Authorization")
            }
            == nil
        )
        #expect(
            context.authorization(
                for: try #require(URL(string: "https://fixture.invalid/other/poster.jpg"))
            ) == nil
        )
    }

    @Test("A late response cannot replace newer artwork and cancellation leaves no result")
    func staleAndCancelledLoads() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let (cache, transport) = cache(directory: directory)
        defer { transport.invalidateAndCancel() }
        let context = ArtworkContext(cache: cache)
        let model = CachedArtworkModel()
        let slow = try #require(URL(string: "https://fixture.invalid/slow.jpg"))
        let fast = try #require(URL(string: "https://fixture.invalid/fast.jpg"))
        let old = Task { await model.load(url: slow, context: context) }
        for _ in 0..<100 {
            if ArtworkProtocol.requests.withLock({ !$0.isEmpty }) { break }
            try await Task.sleep(for: .milliseconds(1))
        }
        await model.load(url: fast, context: context)
        await old.value
        #expect(model.requestKey == context.requestKey(for: fast))
        guard case .success = model.phase else {
            Issue.record("Newer artwork was replaced")
            return
        }
        let cancelledModel = CachedArtworkModel()
        let cancelled = Task { await cancelledModel.load(url: slow, context: context) }
        cancelled.cancel()
        await cancelled.value
        guard case .empty = cancelledModel.phase else {
            Issue.record("Cancelled artwork published a result")
            return
        }
    }

    @Test("Trickplay uses authorized shared disk caching across player loaders")
    func trickplayPersistence() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let (cache, transport) = cache(directory: directory)
        defer { transport.invalidateAndCancel() }
        let session = JellyfinSession(
            serverURL: try #require(URL(string: "https://fixture.invalid")),
            accessToken: "dummy",
            userID: "viewer"
        )
        let playback = JellyfinPlaybackSource(
            itemID: "film",
            streamURL: session.streamURL(itemID: "film"),
            session: session
        )
        let sidecars = JellyfinPlaybackSidecars(
            trickplay: TrickplayInfo(
                mediaSourceID: "compact",
                width: 320,
                height: 180,
                tileWidth: 1,
                tileHeight: 1,
                thumbnailCount: 1,
                intervalMs: 3000
            )
        )
        let first = TrickplaySheetLoader(playback: playback, sidecars: sidecars, cache: cache)
        #expect(await first.image(sheetIndex: 0) != nil)
        #expect(
            ArtworkProtocol.requests.withLock {
                $0.first?.value(forHTTPHeaderField: "Authorization")
            }
            == session.authorizationHeader
        )
        #expect(
            ArtworkProtocol.requests.withLock { $0.first?.url?.query } == "mediaSourceId=compact"
        )
        let freshCache = ImageCache(directory: directory, session: transport)
        let second = TrickplaySheetLoader(playback: playback, sidecars: sidecars, cache: freshCache)
        #expect(await second.image(sheetIndex: 0) != nil)
        #expect(ArtworkProtocol.requests.withLock { $0.count } == 1)
    }

    @Test("A larger size of the same picture keeps the shown image while loading or failing")
    func upgradeKeepsShownImage() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let (cache, transport) = cache(directory: directory)
        defer { transport.invalidateAndCancel() }
        let context = ArtworkContext(cache: cache)
        let model = CachedArtworkModel()
        let small = try #require(URL(string: "https://fixture.invalid/poster.jpg?maxWidth=320"))
        let large = try #require(URL(string: "https://fixture.invalid/slow.jpg?maxWidth=640"))
        let largeKey = context.requestKey(for: large)

        await model.load(url: small, picture: "poster", context: context)
        let loading = model.displayedPhase(key: largeKey, picture: "poster")
        await model.load(url: large, picture: "poster", context: context)
        let failed = model.displayedPhase(key: largeKey, picture: "poster")
        let otherPicture = model.displayedPhase(key: largeKey, picture: "another")

        guard case .success = loading, case .success = failed else {
            Issue.record("The shown size was dropped while a larger one loaded or failed")
            return
        }
        guard case .failure = otherPicture else {
            Issue.record("Another picture borrowed this picture's image")
            return
        }
    }

    @Test("Fitted artwork asks once, for the frame it fills rather than its placeholder")
    func fittedArtworkMeasuresItsFrame() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let (cache, transport) = cache(directory: directory)
        defer { transport.invalidateAndCancel() }
        let url = try #require(URL(string: "https://fixture.invalid/still.jpg?maxWidth=480"))
        let view = NSHostingView(
            rootView: NativeCardArtwork(url: url, style: .landscape)
                .frame(width: 900, height: 506)
                .environment(\.artworkContext, ArtworkContext(cache: cache))
                .environment(\.displayScale, 1)
        )
        view.frame = NSRect(x: 0, y: 0, width: 900, height: 506)
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))

        let widths = ArtworkProtocol.requests.withLock { requests in
            requests.compactMap { request in
                request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?
                    .queryItems?.first { $0.name == "maxWidth" }?.value
            }
        }
        #expect(widths == ["960"])
    }
}
