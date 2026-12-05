import AppKit
import Foundation
import ImageIO
import LightWeaverCore
import Observation
import SwiftUI

public struct ArtworkContext: Sendable {
    public let session: JellyfinSession?
    public let cache: ImageCache

    public init(session: JellyfinSession? = nil, cache: ImageCache = .shared) {
        self.session = session
        self.cache = cache
    }

    func authorization(for url: URL) -> String? {
        guard let session,
              url.scheme == session.serverURL.scheme,
              url.host == session.serverURL.host,
              url.port == session.serverURL.port
        else { return nil }
        let basePath = session.serverURL.path.trimmingCharacters(
            in: CharacterSet(charactersIn: "/")
        )
        guard basePath.isEmpty || url.path.hasPrefix("/\(basePath)/") else { return nil }
        return session.authorizationHeader
    }

    var scope: String? {
        session.map {
            [$0.serverURL.absoluteString, $0.userID]
                .map { "\($0.utf8.count):\($0)" }.joined()
        }
    }

    func requestKey(for url: URL) -> String {
        ImageCache.requestKey(for: url, authorization: authorization(for: url), scope: scope)
    }

    func data(for url: URL) async throws -> Data {
        if url.isFileURL {
            return try Data(contentsOf: url)
        }
        return try await cache.image(for: url, authorization: authorization(for: url), scope: scope)
    }
}

private struct ArtworkContextKey: EnvironmentKey {
    static let defaultValue = ArtworkContext()
}

extension EnvironmentValues {
    public var artworkContext: ArtworkContext {
        get { self[ArtworkContextKey.self] }
        set { self[ArtworkContextKey.self] = newValue }
    }
}

@MainActor
@Observable
final class CachedArtworkModel {
    private(set) var phase = AsyncImagePhase.empty
    private(set) var requestKey: String?
    private var generation = 0
    private var shown: (picture: String, image: Image)?

    /// What to draw for the request `key`: its own image once loaded, otherwise the last image
    /// shown of the same `picture` at another size, otherwise the request's own phase.
    func displayedPhase(key: String?, picture: String?) -> AsyncImagePhase {
        if requestKey == key, case .success = phase { return phase }
        if let picture, let shown, shown.picture == picture { return .success(shown.image) }
        return requestKey == key ? phase : .empty
    }

    func load(url: URL?, picture: String? = nil, context: ArtworkContext) async {
        generation += 1
        let current = generation
        requestKey = url.map { context.requestKey(for: $0) }
        phase = .empty
        guard let url else { return }
        do {
            let data = try await context.data(for: url)
            try Task.checkCancellation()
            guard let bitmap = await Self.decode(data) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            try Task.checkCancellation()
            guard current == generation else { return }
            let image = Image(nsImage: NSImage(cgImage: bitmap, size: .zero))
            phase = .success(image)
            if let picture { shown = (picture, image) }
        } catch {
            guard current == generation, !Task.isCancelled, !(error is CancellationError) else {
                return
            }
            phase = .failure(error)
        }
    }
}

extension CachedArtworkModel {
    /// Decodes the image bytes into a bitmap on a background thread, so the first draw of
    /// an artwork never decodes on the main thread while the window animates.
    @concurrent
    nonisolated static func decode(_ data: Data) async -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        return CGImageSourceCreateImageAtIndex(source, 0, options)
    }
}

public struct CachedArtwork<Content: View>: View {
    private let url: URL?
    private let picture: String?
    private let content: (AsyncImagePhase) -> Content
    @Environment(\.artworkContext) private var context
    @State private var model = CachedArtworkModel()

    public init(url: URL?, @ViewBuilder content: @escaping (AsyncImagePhase) -> Content) {
        self.init(url: url, picture: nil, content: content)
    }

    /// `picture` names the image whatever size `url` asks for: while a new size loads, or if
    /// it fails, the size already shown stays on screen.
    init(
        url: URL?, picture: String?, @ViewBuilder content: @escaping (AsyncImagePhase) -> Content
    ) {
        self.url = url
        self.picture = picture
        self.content = content
    }

    public var body: some View {
        let key = url.map { context.requestKey(for: $0) }
        content(model.displayedPhase(key: key, picture: picture))
            .task(id: key) { await model.load(url: url, picture: picture, context: context) }
    }
}
