import AppKit
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("Details page layout")
struct DetailsLayoutTests {
    private static let widths: [CGFloat] = [900, 1_240, 1_440]

    private let movie = MediaItem(
        id: "movie",
        name: "Fixture Film 0000",
        type: .movie,
        productionYear: 2026,
        runtimeTicks: 45 * 10_000_000,
        overview: String(
            repeating: "Locally generated verification media with two named editions. ", count: 4
        ),
        resumePositionTicks: 5 * 10_000_000
    )

    private func source(_ id: String, _ label: String) -> MediaSourceChoice {
        MediaSourceChoice(
            id: id,
            label: label,
            streams: MediaSourceStreams(
                sourceID: id, video: [], audio: [], subtitles: [], summary: []
            ),
            info: [
                MediaInfoField(label: "Video", value: "H264 · 1280x720 · 15 fps · SDR · 8 bit"),
                MediaInfoField(label: "Audio", value: "AAC · 1 ch · (eng) · 128 kbps · Default"),
            ]
        )
    }

    private var panel: MediaItemInfoPanel {
        let sources = [
            source("full", "Full Edition · 720p · 1280x720 · H264 · SDR · AAC 1.0 · 22.7 MB"),
            source("cut", "Director's Cut · 1080p · 1920x1080 · HEVC · HDR10 · EAC3 5.1 · 4.1 GB"),
        ]
        return MediaItemInfoPanel(
            item: movie,
            mediaInfo: sources[0].info,
            isWatched: false,
            isFavorite: true,
            sources: sources,
            selectedSourceID: "full",
            onToggleWatched: {},
            onToggleFavorite: {},
            onDownload: {}
        )
    }

    @Test("The player and the side panel fit inside the margins at every width")
    func columnsFit() {
        for width in Self.widths {
            let layout = DetailsLayout(viewport: CGSize(width: width, height: 900))
            let used = 2 * DetailsLayout.margin + layout.playerWidth + DetailsLayout.gap
                + layout.sideWidth
            #expect(used <= width, "\(width) pt uses \(used) pt")
        }
    }

    @Test("At the 900 pt minimum the page draws its panel in the column sized for 900 pt")
    func pageFitsNarrowWindow() throws {
        let window = CGSize(width: 900, height: 700)
        let layout = DetailsLayout(viewport: window)
        let columnStart = DetailsLayout.margin + layout.playerWidth + DetailsLayout.gap
        let page = CombinedPlayerItemView(item: movie, similarItems: [movie])
            .frame(width: window.width, height: window.height)
        let text = try textColumns(in: page, size: window)
            .filter { $0 > DetailsLayout.margin + layout.playerWidth }
        let lastText = try #require(text.max())
        #expect(lastText <= columnStart + layout.sideWidth + 1)
        #expect(try #require(text.min()) >= columnStart)
    }

    @Test("A long version label and overview stay inside the side panel's width")
    func panelKeepsItsWidth() {
        for width in Self.widths {
            let layout = DetailsLayout(viewport: CGSize(width: width, height: 900))
            let size = NSHostingController(rootView: panel).sizeThatFits(
                in: CGSize(width: layout.sideWidth, height: layout.playerHeight)
            )
            #expect(size.width <= layout.sideWidth + 0.5, "\(width) pt: \(size.width) pt")
        }
    }

    @Test("Inside the page's scroll view the panel draws only in its own column")
    func panelDrawsInItsColumn() throws {
        let layout = DetailsLayout(viewport: CGSize(width: 1_440, height: 900))
        let columnStart = DetailsLayout.margin + layout.playerWidth + DetailsLayout.gap
        let page = ScrollView(.vertical) {
            HStack(alignment: .top, spacing: DetailsLayout.gap) {
                Color.black.frame(width: layout.playerWidth, height: layout.playerHeight)
                panel.frame(width: layout.sideWidth, height: layout.playerHeight)
            }
            .padding(DetailsLayout.margin)
            .frame(maxWidth: .infinity)
        }
        let text = try textColumns(in: page, size: CGSize(width: 1_440, height: 900))
        #expect(try #require(text.min()) >= columnStart - 1)
        #expect(try #require(text.max()) <= columnStart + layout.sideWidth + 1)
    }

    /// Columns of near-white text pixels in `root`, drawn in a window of `size`: a page with
    /// glass only renders inside a window.
    private func textColumns(in root: some View, size: CGSize) throws -> [CGFloat] {
        let view = NSHostingView(rootView: root)
        view.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = view
        defer { window.close() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
        var columns: [CGFloat] = []
        for row in stride(from: 0, to: bitmap.pixelsHigh, by: 4) {
            for column in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
                guard let color = bitmap.colorAt(x: column, y: row)?.usingColorSpace(.sRGB)
                else { continue }
                if color.redComponent > 0.85, color.greenComponent > 0.85,
                   color.blueComponent > 0.85 {
                    columns.append(CGFloat(column) / scale)
                }
            }
        }
        return columns
    }
}
