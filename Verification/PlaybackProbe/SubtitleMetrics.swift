import Foundation
import LightWeaverPlayer

struct SubtitleMetric: Codable {
    let iteration: Int
    let trackIndex: Int
    let cueLatencyMilliseconds: Double
    let position: Double
    let windowID: Int
}

extension PlaybackProbe {
    func measureSubtitleSwitches(
        controller: PlayerWindowController, player: MpvPlayerController
    ) async throws {
        let tracks = player.tracks.filter { $0.type == "sub" }
        guard tracks.count == 2 else { throw ProbeError.arguments }
        player.seek(to: 5)
        try await Task.sleep(for: .seconds(1))
        player.selectSubtitleTrack(id: tracks[1].id)
        for _ in 0..<1000 {
            if player.client.getPropertyString(name: "sub-text") == "German verification subtitle" {
                break
            }
            try await Task.sleep(for: .milliseconds(5))
        }
        guard player.client.getPropertyString(name: "sub-text") == "German verification subtitle"
        else { throw ProbeError.didNotLoad }
        for index in 0..<12 {
            let trackIndex = index % tracks.count
            let expected = trackIndex == 0
                ? "English verification subtitle" : "German verification subtitle"
            let began = ContinuousClock.now
            player.selectSubtitleTrack(id: tracks[trackIndex].id)
            for _ in 0..<1000 {
                if player.client.getPropertyString(name: "sub-text") == expected { break }
                try await Task.sleep(for: .milliseconds(5))
            }
            guard player.client.getPropertyString(name: "sub-text") == expected else {
                sample(phase: "subtitleCueTimeout\(index)", controller: controller)
                let selected = player.client.getPropertyString(name: "sid") ?? "unavailable"
                let cue = player.client.getPropertyString(name: "sub-text") ?? ""
                FileHandle.standardError.write(Data(
                    "Subtitle cue mismatch: selected=\(selected) empty=\(cue.isEmpty)\n".utf8
                ))
                throw ProbeError.didNotLoad
            }
            let latency = began.duration(to: .now).components
            let metric = SubtitleMetric(
                iteration: index,
                trackIndex: trackIndex,
                cueLatencyMilliseconds: Double(latency.seconds) * 1000
                    + Double(latency.attoseconds) / 1e15,
                position: player.timePos,
                windowID: controller.window.windowNumber
            )
            let data = try JSONEncoder().encode(metric)
            FileHandle.standardOutput.write(data + Data("\n".utf8))
            try await assertAdvancing(player)
            sample(phase: "subtitleSwitch\(index)", controller: controller)
            try await Task.sleep(for: .seconds(3))
        }
        try await seekStress(controller: controller, player: player)
    }
}
