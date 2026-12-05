import AppKit
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("See More page")
struct SeeMoreTests {
    private let resume = HomeSectionRoute(id: "continueWatching", title: "Continue Watching")
    private let next = HomeSectionRoute(id: "nextUp", title: "Next Up")

    private func items(_ count: Int) -> [MediaItem] {
        (0..<count).map { index in
            MediaItem(id: "item-\(index)", name: "Item \(index)", type: .movie)
        }
    }

    @Test("Each section uses its row's own card shape")
    func cardShapes() {
        #expect(resume.cardStyle == .landscape)
        #expect(next.cardStyle == .landscape)
        #expect(HomeSectionRoute(id: "season.s1", title: "").cardStyle == .landscape)
        #expect(HomeSectionRoute(id: "recentlyAdded", title: "").cardStyle == .portrait)
        #expect(HomeSectionRoute(id: "similar.m1", title: "").cardStyle == .portrait)
        #expect(HomeSectionRoute(id: "cast.m1", title: "").cardStyle == .person)
        #expect(SectionGridView(section: resume).artworkStyle == .landscape)
    }

    @Test("The count names items, or shows for Next Up, and waits for the first page")
    func countText() {
        #expect(resume.countText(16) == "16 items")
        #expect(resume.countText(1) == "1 item")
        #expect(next.countText(23) == "23 shows")
        #expect(next.countText(1) == "1 show")
        #expect(resume.countText(1_284) == "1,284 items")
        #expect(SectionGridView(section: resume, items: items(3), totalCount: 16).countText
            == "16 items")
        #expect(SectionGridView(section: resume, isLoading: true).countText == nil)
        #expect(SectionGridView(section: resume, items: items(2)).countText == "2 items")
    }

    @Test("Only a Home row offers the Home breadcrumb")
    func breadcrumb() {
        #expect(SectionGridView(section: resume, onOpenHome: {}).showsBreadcrumb)
        #expect(!SectionGridView(section: resume).showsBreadcrumb)
        let similar = HomeSectionRoute(id: "similar.m1", title: "More Like This")
        #expect(!SectionGridView(section: similar, onOpenHome: {}).showsBreadcrumb)
    }

    @Test("Wide cards get 270 pt columns: three at 900 and 960, four at 1440, thirteen at 4K")
    func columns() {
        let minimum = MediaCardArtworkStyle.landscape.sectionMinimumWidth
        #expect(minimum == 270)
        let counts = [900, 960, 1_440, 3_840].map {
            SectionGridMetrics.columnCount(width: CGFloat($0), minimum: minimum)
        }
        #expect(counts == [3, 3, 4, 13])
        for width: CGFloat in [900, 960, 1_440] {
            let count = CGFloat(SectionGridMetrics.columnCount(width: width, minimum: minimum))
            let card = (width - 2 * SectionGridMetrics.gutter
                - (count - 1) * SectionGridMetrics.columnSpacing) / count
            #expect(card >= minimum, "\(width) wide")
        }
        #expect(SectionGridMetrics.columnCount(width: 200, minimum: minimum) == 1)
    }

    @Test("A fourth wide column arrives at exactly 1176 pt, when four 270 pt cards fit")
    func columnThreshold() {
        let counts = [1_175, 1_176, 1_177].map {
            SectionGridMetrics.columnCount(width: CGFloat($0), minimum: 270)
        }
        #expect(counts == [3, 4, 4])
    }

    @Test("A later page that fails keeps the cards and offers a retry under them")
    func laterPageFailure() throws {
        var retries = 0
        let failed = SectionGridView(
            section: resume,
            items: items(4),
            totalCount: 16,
            error: "The server stopped responding.",
            onRetry: { retries += 1 }
        )
        #expect(failed.contentState == .grid)
        let row = try #require(failed.pageError)
        #expect(row.message == "The server stopped responding.")
        row.onRetry?()
        #expect(retries == 1)

        #expect(SectionGridView(section: resume, items: items(4)).pageError == nil)
        #expect(SectionGridView(section: resume, error: "Offline").pageError == nil)
    }

    @Test("The page shows a grid, waits, says it is empty, or says why it failed")
    func contentStates() {
        #expect(SectionGridView(section: next, items: items(1)).contentState == .grid)
        #expect(SectionGridView(section: next, isLoading: true).contentState == .loading)
        #expect(SectionGridView(section: next).contentState == .empty)
        #expect(SectionGridView(section: next, error: "Offline").contentState == .failed)
        #expect(SectionGridView(section: next, items: items(1), error: "Offline").contentState
            == .grid)
    }

    @Test("Every section fits the narrowest and a wide window")
    func layout() {
        let recent = HomeSectionRoute(id: "recentlyAdded", title: "Recently Added")
        for section in [resume, recent] {
            for size in [
                CGSize(width: 900, height: 600),
                CGSize(width: 960, height: 600),
                CGSize(width: 1_440, height: 900),
            ] {
                let controller = NSHostingController(rootView: SectionGridView(
                    section: section, items: items(20), totalCount: 20, onOpenHome: {}
                ))
                let fitted = controller.sizeThatFits(in: size)
                #expect(fitted.width <= size.width, "\(section.id) at \(size.width)")
            }
        }
    }
}
