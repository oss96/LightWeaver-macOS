import AppKit
import Foundation
import LightWeaverCore
import MpvCore
import SwiftUI
import Testing

@testable import LightWeaverPlayer
@testable import LightWeaverUI

@Suite("Playback adjustment models", .serialized)
@MainActor
struct PlaybackAdjustmentModelTests {
    private func player(settings: AppSettings = AppSettings()) throws -> MpvPlayerController {
        let client = try MpvClient.create()
        try client.setOptionString(name: "vo", value: "null")
        try client.setOptionString(name: "ao", value: "null")
        try client.initialize()
        return try MpvPlayerController(
            client: client, embeddingMode: .gpuNextMoltenVK, settings: settings
        )
    }

    @Test("Earlier, later and reset reach mpv without floating-point drift")
    func subtitleActions() throws {
        let player = try player()
        defer { player.dispose() }
        try player.setSubtitleDelay(-0.2)
        let model = PlayerOsdModel()
        model.attach(player: player)
        #expect(model.subtitleDelayText == "-0.2 s")
        model.adjustSubtitleDelay(by: 0.1)
        let earlier = try #require(player.client.getPropertyDouble(name: "sub-delay"))
        #expect(abs(earlier + 0.1) < 0.0001)
        model.adjustSubtitleDelay(by: 0.1)
        #expect(model.subtitleDelayText == "+0.0 s")
        for _ in 0..<10 { model.adjustSubtitleDelay(by: 0.1) }
        #expect(model.subtitleDelay == 1)
        #expect(player.client.getPropertyDouble(name: "sub-delay") == 1)
        model.resetSubtitleDelay()
        #expect(model.subtitleDelay == 0)
        #expect(player.client.getPropertyDouble(name: "sub-delay") == 0)
        #expect(model.playbackAdjustmentError == nil)
    }

    @Test("Rejected subtitle writes show a safe error and leave the displayed delay confirmed")
    func subtitleFailure() throws {
        let player = try player()
        defer { player.dispose() }
        try player.setSubtitleDelay(0.2)
        let model = PlayerOsdModel()
        model.attach(player: player)
        player.client.terminateDestroy()
        model.adjustSubtitleDelay(by: 0.1)
        #expect(model.subtitleDelay == 0.2)
        #expect(model.playbackAdjustmentError == "Subtitle timing could not be applied. Try again.")
    }

    @Test("Detached and disposed adjustment controls neither notify nor change state")
    func inertControls() throws {
        let model = PlayerOsdModel()
        var selections: [Int] = []
        model.onSelectVideoBuffer = { selections.append($0) }
        model.adjustSubtitleDelay(by: -0.1)
        model.resetSubtitleDelay()
        model.selectVideoBuffer(512)
        #expect(selections.isEmpty)
        let player = try player()
        model.attach(player: player)
        model.selectVideoBuffer(0)
        #expect(selections == [32])
        player.dispose()
        model.selectVideoBuffer(512)
        model.adjustSubtitleDelay(by: 0.1)
        model.resetSubtitleDelay()
        #expect(selections == [32])
        #expect(model.subtitleDelay == 0)
    }

    @Test("Adjustment updates keep overlay controls drawn in SwiftUI and reachable")
    func safeOverlayControls() throws {
        var settings = AppSettings()
        settings.videoBufferMiB = 317
        let player = try player(settings: settings)
        defer { player.dispose() }
        let model = PlayerOsdModel()
        model.attach(player: player)
        let overlay = PlayerOverlayHostingView(rootView: PlayerOverlayRoot(model: model))
        overlay.frame = NSRect(x: 0, y: 0, width: 1000, height: 600)
        model.onInteractiveHeightChange = { overlay.interactiveBottomInset = $0 }
        model.adjustSubtitleDelay(by: 0.1)
        try player.setVideoBufferMiB(512)
        overlay.layoutSubtreeIfNeeded()
        #expect(model.videoBufferMiB == 512)
        #expect(overlay.interactiveBottomInset > 0)
        func descendants(_ view: NSView) -> [NSView] {
            view.subviews + view.subviews.flatMap(descendants)
        }
        let nativeViews = descendants(overlay)
        #expect(!nativeViews.contains {
            $0 is NSSlider || $0 is NSProgressIndicator || $0 is NSTextField
        })
        let identifiers: [AccessibilityIdentifier] = [
            .playerVideoBufferMenu, .playerSubtitleEarlier, .playerSubtitleLater,
            .playerSubtitleDelayReset,
            .settingsVideoBufferPicker, .settingsVideoBufferAdvanced, .settingsVideoBufferMiBField,
        ]
        #expect(Set(identifiers).count == identifiers.count)
    }
}
