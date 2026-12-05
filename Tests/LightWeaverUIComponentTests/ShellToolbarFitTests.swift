import AppKit
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("Window bar fits the window")
struct ShellToolbarFitTests {
    private struct Bar {
        let items: [CGRect]
        let search: CGRect
        let hiddenItems: Int
    }

    /// Lays the real shell out in an offscreen titled window and reads where AppKit put each
    /// toolbar item, with every action present: Downloads, Queue, SyncPlay and Settings. With
    /// `resizedFrom`, the window first lays out at that width and is then resized.
    private func bar(width: CGFloat, resizedFrom start: CGFloat? = nil) throws -> Bar {
        let navigation = ApplicationNavigationModel()
        let shell = ApplicationShell(
            navigation: navigation,
            onOpenQueue: {},
            queueCount: 3,
            syncPlay: SyncPlayModel(),
            onCreateSyncPlay: {},
            userName: "Mara Kim"
        ) { _ in Color.clear }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: shell)
        defer { window.close() }
        if let start {
            window.setContentSize(NSSize(width: start, height: 700))
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        }
        window.setContentSize(NSSize(width: width, height: 700))
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))

        let toolbar = try #require(window.toolbar)
        let visible = Set((toolbar.visibleItems ?? []).map(\.itemIdentifier))
        let views = toolbar.items.compactMap { item -> NSView? in
            visible.contains(item.itemIdentifier) ? item.view : nil
        }
        let frameView = try #require(window.contentView?.superview)
        let all = descendants(of: frameView)
        let field = try #require(all.first { ($0 as? NSTextField)?.isEditable == true })
        return Bar(
            items: views.map { $0.convert($0.bounds, to: nil) },
            search: Self.searchCapsule(around: field),
            hiddenItems: toolbar.items.filter { $0.view != nil }.count - views.count
        )
    }

    /// The search field's capsule: the text field's frame grown by the capsule's padding, the
    /// magnifier on the leading side and the advanced-search button on the trailing side.
    private static func searchCapsule(around field: NSView) -> CGRect {
        let frame = field.convert(field.bounds, to: nil)
        return CGRect(x: frame.minX - 32, y: frame.minY, width: frame.width + 32 + 36, height: 36)
    }

    private func descendants(of view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap(descendants)
    }

    @Test("At 900 points every bar item shows, apart and inside the window past the traffic lights")
    func everythingFitsAtTheMinimumWidth() throws {
        let bar = try bar(width: 900)
        let sorted = bar.items.sorted { $0.minX < $1.minX }

        #expect(sorted.count == 4)
        #expect(bar.hiddenItems == 0)
        #expect((sorted.first?.minX ?? 0) >= 76)
        #expect((sorted.last?.maxX ?? .infinity) <= 900)
        for (left, right) in zip(sorted, sorted.dropFirst()) {
            #expect(left.maxX <= right.minX, "\(left) overlaps \(right)")
        }
        #expect(bar.search.width >= 200)
        #expect(bar.search.minX >= (sorted.first?.maxX ?? .infinity))
        #expect(bar.search.maxX <= (sorted.dropFirst(2).first?.minX ?? 0))
    }

    @Test("At 3008 points the leading items stay left, search is centred, actions sit right")
    func wideWindowKeepsEveryItemInPlace() throws {
        let width: CGFloat = 3_008
        let bar = try bar(width: width)
        let sorted = bar.items.sorted { $0.minX < $1.minX }

        #expect(sorted.count == 4)
        #expect(bar.hiddenItems == 0)
        #expect((sorted.first?.minX ?? 0) >= 76)
        #expect((sorted.first?.maxX ?? .infinity) < 600)
        #expect(abs(bar.search.midX - width / 2) < 12)
        #expect((sorted.last?.maxX ?? 0) > width - 40)
    }

    @Test("Growing the window from 2014 to 3008 points lays the bar out as a fresh window does")
    func resizingKeepsItemSizes() throws {
        let resized = try bar(width: 3_008, resizedFrom: 2_014)
        let fresh = try bar(width: 3_008)
        let resizedWidths = resized.items.sorted { $0.minX < $1.minX }.map(\.width)
        let freshWidths = fresh.items.sorted { $0.minX < $1.minX }.map(\.width)

        #expect(resizedWidths == freshWidths)
        #expect(abs(resized.search.midX - fresh.search.midX) < 1)
        #expect(resized.hiddenItems == 0)
    }

    @Test("At 1440 points the search field reaches its 560 point maximum")
    func searchFieldIsWidestInAWideWindow() throws {
        let bar = try bar(width: 1_440)

        #expect(bar.hiddenItems == 0)
        #expect(abs(bar.search.width - 560) < 8)
    }
}
