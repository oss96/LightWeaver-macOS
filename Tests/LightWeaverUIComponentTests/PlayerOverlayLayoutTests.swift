import AppKit
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

@Suite("Player overlay layout", .serialized)
@MainActor
struct PlayerOverlayLayoutTests {
    @Test("A countdown keeps the narrow transport bar at its natural height")
    func countdownPreservesTransportBounds() async throws {
        let model = PlayerOsdModel()
        model.onSelectStreamingQuality = { _ in }
        let episodes = (1...3).map { (index: Int) in
            MediaItem(
                id: "ep_\(index)",
                name: "Episode \(index)",
                type: .episode,
                indexNumber: index
            )
        }
        model.queueModel = PlayerQueueModel(queue: PlayQueue(items: episodes, startIndex: 1))
        var coveredHeight: CGFloat = 0
        var floatingRects: [CGRect] = []
        model.onInteractiveHeightChange = { coveredHeight = $0 }
        model.onInteractiveRectsChange = { floatingRects = $0 }
        let overlay = NSHostingView(rootView: PlayerOverlayRoot(model: model))
        overlay.frame = NSRect(x: 0, y: 0, width: 768, height: 432)
        overlay.layoutSubtreeIfNeeded()
        for _ in 0..<3 { await Task.yield() }
        let normalHeight = coveredHeight
        let normalBottomAlpha = try bottomAlpha(model)
        #expect(normalHeight > 100)
        #expect(normalHeight < 432 / 2)

        model.queueModel.updatePlayback(
            timePos: 36, duration: 45, isPaused: false, isBuffering: false
        )
        #expect(model.queueModel.isUpNextActive)
        overlay.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(250))
        overlay.layoutSubtreeIfNeeded()
        let countdownBottomAlpha = try bottomAlpha(model)
        #expect(abs(Int(countdownBottomAlpha) - Int(normalBottomAlpha)) < 10)
        #expect(abs(coveredHeight - normalHeight) < 1)
        let card = try #require(floatingRects.first)
        #expect(card.maxX > 768 / 2)
        #expect(card.maxY <= 432 - normalHeight)
    }

    private func bottomAlpha(_ model: PlayerOsdModel) throws -> UInt8 {
        let renderer = ImageRenderer(content: PlayerOverlayRoot(model: model)
            .frame(width: 768, height: 432))
        let image = try #require(renderer.cgImage)
        try #require(image.bitsPerPixel == 32)
        try #require(image.alphaInfo == .premultipliedLast)
        let pixelData = try #require(image.dataProvider?.data)
        let data = try #require(CFDataGetBytePtr(pixelData))
        return data[431 * image.bytesPerRow + 384 * 4 + 3]
    }
}
