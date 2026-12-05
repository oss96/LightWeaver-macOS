import AppKit
import ImageIO
import LightWeaverCore

@MainActor
final class TrickplaySheetLoader {
    private let playback: JellyfinPlaybackSource
    private let sidecars: JellyfinPlaybackSidecars
    private let context: ArtworkContext
    private let images = NSCache<NSNumber, NSImage>()

    init(
        playback: JellyfinPlaybackSource,
        sidecars: JellyfinPlaybackSidecars,
        cache: ImageCache = .shared
    ) {
        self.playback = playback
        self.sidecars = sidecars
        context = ArtworkContext(session: playback.session, cache: cache)
        images.countLimit = 2
        images.totalCostLimit = 16 * 1024 * 1024
    }

    func image(sheetIndex: Int) async -> CGImage? {
        guard !Task.isCancelled else { return nil }
        if let cached = images.object(forKey: NSNumber(value: sheetIndex)) {
            return cached.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        guard
            let url = sidecars.trickplaySheetURL(
                itemID: playback.itemID,
                session: playback.session,
                index: sheetIndex
            )
        else { return nil }
        do {
            let data = try await context.data(for: url)
            try Task.checkCancellation()
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
            else { return nil }
            let decoded = NSImage(cgImage: image, size: .zero)
            images.setObject(
                decoded,
                forKey: NSNumber(value: sheetIndex),
                cost: image.bytesPerRow * image.height
            )
            return image
        } catch {
            return nil
        }
    }
}
