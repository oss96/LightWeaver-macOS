import LightWeaverCore
import SwiftUI

/// A card for one item in any of the design's shapes, drawn as `NativeMediaCard`. The caller
/// may supply the artwork view, for example one that loads with authentication.
public struct MediaCard<Artwork: View>: View {
    private let model: MediaCardModel
    private let artworkStyle: MediaCardArtworkStyle
    private let actions: MediaCardActions
    private let identifiers: MediaCardAccessibilityIdentifiers
    private let artworkContent: Artwork

    public init(
        model: MediaCardModel,
        artworkStyle: MediaCardArtworkStyle,
        actions: MediaCardActions,
        identifiers: MediaCardAccessibilityIdentifiers,
        @ViewBuilder artwork: () -> Artwork
    ) {
        self.model = model
        self.artworkStyle = artworkStyle
        self.actions = actions
        self.identifiers = identifiers
        artworkContent = artwork()
    }

    public var body: some View {
        NativeMediaCard(
            model: model,
            style: artworkStyle,
            actions: actions,
            identifiers: identifiers
        ) {
            artworkContent
        }
    }
}

/// The item's artwork, or the shape's placeholder glyph while it loads or is missing.
public struct MediaCardDefaultArtwork: View {
    private let url: URL?
    private let style: MediaCardArtworkStyle

    public init(url: URL?, style: MediaCardArtworkStyle) {
        self.url = url
        self.style = style
    }

    public var body: some View {
        NativeCardArtwork(url: url, style: style)
    }
}

public extension MediaCard where Artwork == MediaCardDefaultArtwork {
    init(
        model: MediaCardModel,
        artworkStyle: MediaCardArtworkStyle,
        actions: MediaCardActions,
        identifiers: MediaCardAccessibilityIdentifiers
    ) {
        self.init(
            model: model,
            artworkStyle: artworkStyle,
            actions: actions,
            identifiers: identifiers
        ) {
            MediaCardDefaultArtwork(url: model.artworkURL, style: artworkStyle)
        }
    }
}
