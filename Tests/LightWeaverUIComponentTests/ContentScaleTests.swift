import AppKit
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("Content scale on wide windows")
struct ContentScaleTests {
    @Test("Content keeps its size up to 1440 pt, grows with the width and stops at half again")
    func factor() {
        let factors = [0, 900, 1_440, 1_800, 2_160, 3_008].map {
            ContentScale.factor(forWidth: CGFloat($0))
        }
        #expect(factors == [1, 1, 1, 1.25, 1.5, 1.5])
    }

    @Test("A 3008 pt window shows wide cards at 444 pt, about six and a half across")
    func homeRowAtSixK() throws {
        let scale = ContentScale.factor(forWidth: 3_008)
        let card = NativeCardRowMetrics.wideWidth * scale
        let pitch = (NativeCardRowMetrics.wideWidth + NativeCardRowMetrics.cardSpacing) * scale
        let across = (3_008 - NativeCardRowMetrics.gutter * scale) / pitch
        #expect(card == 444)
        #expect(across > 6 && across < 7)
    }

    @Test("Grown cards and text render at the scaled size")
    func rowRendersScaled() {
        let row = NativeCardRow(items: [Item(id: 1)], cardWidth: 100, gutter: 0) { _ in
            Color.red.frame(height: 10)
        }
        let plain = NSHostingView(rootView: row)
        let grown = NSHostingView(rootView: row.environment(\.contentScale, 1.5))
        #expect(plain.fittingSize.width == 100)
        #expect(grown.fittingSize.width == 150)

        let text = Text("Continue Watching").scaledFont(size: 17, weight: .semibold)
        let small = NSHostingView(rootView: text).fittingSize.width
        let large = NSHostingView(rootView: text.environment(\.contentScale, 1.5)).fittingSize.width
        #expect(large > small * 1.4)
    }

    @Test("See More columns keep their count when the window and the scale grow together")
    func sectionColumnsScale() {
        let minimum = MediaCardArtworkStyle.landscape.sectionMinimumWidth
        let at1440 = SectionGridMetrics.columnCount(width: 1_440, minimum: minimum)
        let at2160 = SectionGridMetrics.columnCount(width: 2_160, minimum: minimum, scale: 1.5)
        #expect(at1440 == at2160)
    }

    @Test("The details page scales its margins and side panel, and still fits the width")
    func detailsScale() {
        let viewport = CGSize(width: 2_880, height: 1_700)
        let layout = DetailsLayout(viewport: viewport, scale: 1.5)
        #expect(layout.margin == DetailsLayout.margin * 1.5)
        #expect(layout.sideWidth >= DetailsLayout.minSideWidth * 1.5)
        #expect(layout.sideWidth <= DetailsLayout.maxSideWidth * 1.5)
        #expect(2 * layout.margin + layout.playerWidth + layout.gap + layout.sideWidth
            <= viewport.width + 1)
    }

    @Test("Artwork is asked for at its drawn width in pixels, rounded up to a shared step")
    func artworkRequestWidth() throws {
        #expect(ArtworkRequestWidth.step(forPixels: 592) == 640)
        #expect(ArtworkRequestWidth.step(forPixels: 888) == 960)
        #expect(ArtworkRequestWidth.step(forPixels: 9_000) == 3_840)

        let url = try #require(URL(
            string: "http://server/Items/1/Images/Primary?maxWidth=300&quality=90&tag=t"
        ))
        let sized = ArtworkRequestWidth.url(url, pixels: 960)
        let query = URLComponents(url: sized, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(query.first { $0.name == "maxWidth" }?.value == "960")
        #expect(query.first { $0.name == "tag" }?.value == "t")

        let file = URL(fileURLWithPath: "/tmp/poster.jpg")
        #expect(ArtworkRequestWidth.url(file, pixels: 960) == file)
    }

    private struct Item: Identifiable {
        let id: Int
    }
}
