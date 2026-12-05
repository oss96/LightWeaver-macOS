import AppKit
import Foundation
import LightWeaverCore
import LightWeaverPlayer
import LightWeaverUI
import SwiftUI

enum ProbeError: Error {
    case arguments
    case playerUnavailable
    case didNotLoad
    case didNotAdvance
    case seekDidNotSettle
    case normalizerUnavailable
}

struct PlaybackSample: Codable {
    let phase: String
    let position: Double
    let videoPTS: String?
    let audioPTS: String?
    let audioOutput: String?
    let paused: Bool
    let buffering: Bool
    let seeking: String?
    let windowID: Int
    let screenIndex: Int?
    let displayID: UInt32?
    let hdr: Bool
    let layerEDR: Bool
    let headroom: Double?
    let deviceIndex: Int?
}

@MainActor
final class PlaybackProbe {
    let presenter = PlayerPresenter()
    let file: URL
    let mode: String
    let arguments: [String]

    init(arguments: [String]) throws {
        guard let path = arguments.first,
              arguments.count >= 2,
              ["stress", "devices", "displays", "subtitles"].contains(arguments[1]),
              arguments.dropFirst(2).allSatisfy({ ["--normalizer", "--audible"].contains($0) })
        else { throw ProbeError.arguments }
        self.file = URL(fileURLWithPath: path)
        self.mode = arguments[1]
        self.arguments = arguments
    }

    func run() async throws {
        var settings = AppSettings()
        settings.volumeNormalization = arguments.contains("--normalizer")
        let controller = try presenter.prepare(
            url: file,
            title: "LightWeaver playback verification",
            settings: settings,
            deferInlineLoad: true
        )
        guard let model = presenter.osdModel else { throw ProbeError.playerUnavailable }
        controller.window.contentView = NSHostingView(rootView: PlayerSurfaceView(
            item: MediaItem(id: "playback-probe", name: "Verification", type: .movie),
            model: model,
            isPlaying: true,
            hostView: controller.hostView,
            overlayView: controller.overlayView,
            aspectRatio: nil
        ))
        controller.show()
        controller.window.contentView?.layoutSubtreeIfNeeded()
        guard let player = controller.player else { throw ProbeError.playerUnavailable }
        player.setVolume(arguments.contains("--audible") ? 5 : 0)
        player.setMute(!arguments.contains("--audible"))
        NSApp.activate()
        defer { presenter.dismiss() }
        try await observePlayback(controller: controller, player: player)
    }

    private func observePlayback(
        controller: PlayerWindowController, player: MpvPlayerController
    ) async throws {
        for _ in 0..<150 {
            if player.isFileLoaded && player.timePos > 0.1 { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard player.isFileLoaded && player.timePos > 0.1 else { throw ProbeError.didNotLoad }
        if arguments.contains("--normalizer") {
            guard player.client.getPropertyString(name: "af")?.contains("dynaudnorm") == true,
                  player.client.getPropertyString(name: "current-ao") != nil else {
                throw ProbeError.normalizerUnavailable
            }
        }
        sample(phase: "loaded", controller: controller)
        try await exerciseMode(controller: controller, player: player)
        sample(phase: "passed", controller: controller)
    }

    private func exerciseMode(
        controller: PlayerWindowController, player: MpvPlayerController
    ) async throws {
        switch mode {
        case "stress":
            try await seekStress(controller: controller, player: player)
        case "subtitles":
            try await measureSubtitleSwitches(controller: controller, player: player)
        case "devices":
            let devices = player.getAudioDevices()
            for (index, device) in devices.enumerated() where device.name.hasPrefix("coreaudio/") {
                player.selectAudioDevice(name: device.name)
                try await Task.sleep(for: .seconds(2))
                sample(phase: "deviceChanged", controller: controller, deviceIndex: index)
                try await assertAdvancing(player)
                try await seekStress(controller: controller, player: player, count: 2)
            }
            player.selectAudioDevice(name: "auto")
            try await assertAdvancing(player)
        case "displays":
            for (index, screen) in NSScreen.screens.enumerated() {
                let frame = screen.visibleFrame
                controller.window.setFrameOrigin(NSPoint(
                    x: frame.midX - controller.window.frame.width / 2,
                    y: frame.midY - controller.window.frame.height / 2
                ))
                try await Task.sleep(for: .seconds(3))
                sample(phase: "displayChanged", controller: controller)
                try await assertAdvancing(player)
                try await seekStress(controller: controller, player: player, count: 2)
                sample(phase: "displaySettled\(index)", controller: controller)
                try await Task.sleep(for: .seconds(8))
            }
        default:
            break
        }
    }

    func seekStress(
        controller: PlayerWindowController, player: MpvPlayerController, count: Int = 12
    ) async throws {
        let duration = player.duration
        guard duration > 8 else { throw ProbeError.didNotLoad }
        for index in 0..<count {
            let target = min(duration - 5, duration * Double((index * 7) % 19 + 1) / 22)
            player.seek(to: target)
            try await waitForSeek(player, target: target)
            let subtitles = player.tracks.filter { $0.type == "sub" }
            if !subtitles.isEmpty {
                player.selectSubtitleTrack(id: subtitles[index % subtitles.count].id)
            }
            try await assertAdvancing(player)
            sample(phase: "seekSettled\(index)", controller: controller)
        }
        player.setPause(true)
        try await Task.sleep(for: .milliseconds(300))
        let pausedPosition = player.timePos
        sample(phase: "pauseSettling", controller: controller)
        try await Task.sleep(for: .seconds(1))
        sample(phase: "pauseObserved", controller: controller)
        guard player.isPaused, abs(player.timePos - pausedPosition) < 0.05 else {
            throw ProbeError.didNotAdvance
        }
        player.setPause(false)
        try await assertAdvancing(player)
        sample(phase: "resumeObserved", controller: controller)
        player.seek(to: 1)
        try await waitForSeek(player, target: 1)
        try await assertAdvancing(player)
        sample(phase: "returnSeekObserved", controller: controller)
    }

    private func waitForSeek(_ player: MpvPlayerController, target: Double) async throws {
        for _ in 0..<100 {
            if abs(player.timePos - target) < 2,
               player.client.getPropertyString(name: "seeking") == "no" { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw ProbeError.seekDidNotSettle
    }

    func assertAdvancing(_ player: MpvPlayerController) async throws {
        let before = player.timePos
        try await Task.sleep(for: .seconds(1))
        guard !player.isPaused, !player.isLoading, player.timePos > before + 0.3 else {
            throw ProbeError.didNotAdvance
        }
    }

    func sample(phase: String, controller: PlayerWindowController, deviceIndex: Int? = nil) {
        guard let player = controller.player else { return }
        let screen = controller.window.screen
        let sample = PlaybackSample(
            phase: phase,
            position: player.timePos,
            videoPTS: player.client.getPropertyString(name: "video-pts"),
            audioPTS: player.client.getPropertyString(name: "audio-pts"),
            audioOutput: player.client.getPropertyString(name: "current-ao"),
            paused: player.isPaused,
            buffering: player.isBuffering,
            seeking: player.client.getPropertyString(name: "seeking"),
            windowID: controller.window.windowNumber,
            screenIndex: screen.flatMap { NSScreen.screens.firstIndex(of: $0) },
            displayID: (screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
                as? NSNumber)?.uint32Value,
            hdr: player.isHdrContent,
            layerEDR: controller.hostView.metalLayer.wantsExtendedDynamicRangeContent,
            headroom: screen.map { Double($0.maximumExtendedDynamicRangeColorComponentValue) },
            deviceIndex: deviceIndex
        )
        let data = try? JSONEncoder().encode(sample)
        if let data { FileHandle.standardOutput.write(data + Data("\n".utf8)) }
    }
}

let application = NSApplication.shared
application.setActivationPolicy(.regular)
Task { @MainActor in
    do {
        let probe = try PlaybackProbe(arguments: Array(CommandLine.arguments.dropFirst()))
        try await probe.run()
        application.stop(nil)
        exit(0)
    } catch {
        let message = "Playback probe failed: \(String(describing: error))\n"
        FileHandle.standardError.write(Data(message.utf8))
        exit(1)
    }
}
application.run()
