import AppKit
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("Library letter rail")
struct LibraryLetterRailTests {
    /// Bounds of the selected rail entry, found by its letter, the only one drawn in full
    /// white.
    private func selectionBounds(active: String, height: CGFloat) throws -> CGRect {
        let renderer = ImageRenderer(content: LibraryLetterRail(
            active: active, isEnabled: true, hasItems: { _ in true }, onJump: { _ in }
        )
        .frame(width: 28, height: height)
        .background(NativeTheme.window))
        let image = try #require(renderer.cgImage)
        try #require(image.bitsPerPixel == 32)
        let data = try #require(CFDataGetBytePtr(try #require(image.dataProvider?.data)))
        var bounds = CGRect.null
        for row in 0..<image.height {
            for column in 0..<image.width {
                let pixel = data + row * image.bytesPerRow + column * 4
                if pixel[0] > 0xD0, pixel[1] > 0xD0, pixel[2] > 0xD0 {
                    bounds = bounds.union(CGRect(x: column, y: row, width: 1, height: 1))
                }
            }
        }
        return try #require(bounds.isNull ? nil : bounds)
    }

    @Test("All, #, A–Z run top to bottom and span the rail's height")
    func verticalRail() throws {
        let height: CGFloat = 760
        let centers = try ["All", "#", "A", "M", "Z"].map {
            try selectionBounds(active: $0, height: height).midY
        }
        #expect(centers == centers.sorted())
        #expect(centers[0] < 20)
        #expect(centers[4] > height - 20)
    }

    @Test("A short rail still reaches Z inside its bounds")
    func compactRail() throws {
        let last = try selectionBounds(active: "Z", height: 440)
        #expect(last.maxY <= 440)
        #expect(last.midY > 400)
    }

    @Test("Below the full height every other letter becomes a dot that keeps its letter")
    func compactEntries() {
        let full = LibraryRailEntry.entries(compact: false)
        let compact = LibraryRailEntry.entries(compact: true)
        #expect(full.map(\.label) == ["All", "#"] + LibraryLetterIndex.letters)
        #expect(compact.count == full.count)
        #expect(compact.map(\.id) == full.map(\.id))
        #expect(compact.prefix(6).map(\.label) == ["All", "#", "A", "•", "C", "•"])
        #expect(compact.first { $0.id == "B" }?.isDot == true)
    }

    @Test("Offsets follow the sort direction, with # before A ascending and after Z descending")
    func offsets() {
        let counts = ["A": 3, "M": 4, "Z": 1]
        let index = LibraryLetterIndex(total: 10, leading: 2, letterCounts: counts)
        #expect(index.counts["#"] == 2)
        #expect(index.offset(of: "#", ascending: true) == 0)
        #expect(index.offset(of: "A", ascending: true) == 2)
        #expect(index.offset(of: "M", ascending: true) == 5)
        #expect(index.offset(of: "Z", ascending: true) == 9)
        #expect(index.offset(of: "Z", ascending: false) == 0)
        #expect(index.offset(of: "M", ascending: false) == 1)
        #expect(index.offset(of: "#", ascending: false) == 8)
        #expect(index.hasItems("M"))
        #expect(!index.hasItems("B"))
    }

    @Test("Names that sort after Z follow Z ascending and lead descending, outside #")
    func trailingNames() {
        let index = LibraryLetterIndex(total: 10, leading: 1, letterCounts: ["A": 3, "M": 4])
        #expect(index.trailing == 2)
        #expect(index.counts["#"] == 1)
        #expect(index.offset(of: "#", ascending: true) == 0)
        #expect(index.offset(of: "A", ascending: true) == 1)
        #expect(index.offset(of: "M", ascending: true) == 4)
        #expect(index.offset(of: "M", ascending: false) == 2)
        #expect(index.offset(of: "A", ascending: false) == 6)
        #expect(index.offset(of: "#", ascending: false) == 9)
    }

    @Test("A name is filed under its first letter, folded, or under #")
    func filing() {
        #expect(LibraryLetterIndex.letter(for: "Arrival") == "A")
        #expect(LibraryLetterIndex.letter(for: "élan") == "E")
        #expect(LibraryLetterIndex.letter(for: "1917") == "#")
        #expect(LibraryLetterIndex.letter(for: "") == "#")
    }
}
