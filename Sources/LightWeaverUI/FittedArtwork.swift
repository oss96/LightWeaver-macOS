import SwiftUI

/// The pixel width a Jellyfin image is asked for: the drawn width on this display, rounded up
/// to one of a few steps so cards of similar size share a cached image.
enum ArtworkRequestWidth {
    static let steps = [320, 480, 640, 960, 1_280, 1_920, 2_560, 3_840]

    static func step(forPixels pixels: CGFloat) -> Int {
        steps.first { CGFloat($0) >= pixels } ?? steps[steps.count - 1]
    }

    /// The picture `url` asks for, whatever its size: the URL without its `maxWidth`.
    static func picture(_ url: URL) -> String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url.absoluteString
        }
        components.queryItems = components.queryItems?.filter { $0.name != "maxWidth" }
        return components.url?.absoluteString ?? url.absoluteString
    }

    /// `url` with its `maxWidth` set to `pixels`; a URL without one, such as a local file, is
    /// returned as it is.
    static func url(_ url: URL, pixels: Int) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let query = components.queryItems,
              query.contains(where: { $0.name == "maxWidth" })
        else { return url }
        components.queryItems = query.map {
            $0.name == "maxWidth" ? URLQueryItem(name: "maxWidth", value: String(pixels)) : $0
        }
        return components.url ?? url
    }
}

/// Artwork asked for at the size of the frame it fills, so it stays sharp on wide windows
/// and Retina displays. The request only grows, and while a larger size loads the smaller one
/// stays on screen.
struct FittedArtwork<Content: View>: View {
    let url: URL?
    @ViewBuilder let content: (AsyncImagePhase) -> Content

    @Environment(\.displayScale) private var displayScale
    @State private var pixels = 0

    var body: some View {
        Color.clear
            .overlay {
                CachedArtwork(
                    url: requestURL,
                    picture: url.map(ArtworkRequestWidth.picture),
                    content: content
                )
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                guard width > 0 else { return }
                pixels = max(pixels, ArtworkRequestWidth.step(forPixels: width * displayScale))
            }
    }

    private var requestURL: URL? {
        guard let url, pixels > 0 else { return nil }
        return ArtworkRequestWidth.url(url, pixels: pixels)
    }
}
