import Foundation
import LightWeaverCore
import Testing

@testable import LightWeaverPlayer
@testable import LightWeaverUI

@Suite("Player presenter sticky subtitles")
@MainActor
struct PlayerPresenterStickySubtitleTests {
    private let sample = URL(fileURLWithPath: "/tmp/lightweaver-nonexistent.mkv")

    @Test("A remembered subtitle choice is carried into the next prepared player")
    func stickySubtitleSurvivesPreparingTheNextPlayer() throws {
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        #expect(presenter.stickySubtitle == nil)

        let firstController = try presenter.prepare(url: sample)
        let first = try #require(firstController.player)
        first.updateTracks([
            MpvTrack(id: 1, type: "sub", title: "English", lang: "eng"),
            MpvTrack(id: 2, type: "sub", title: "English (SDH)", lang: "eng"),
        ])
        first.userSelectSubtitleTrack(id: 2)

        let expected = StickySubtitleDescriptor(
            lang: "eng",
            title: "English (SDH)",
            isForced: false
        )
        #expect(presenter.stickySubtitle == expected)

        let secondController = try presenter.prepare(url: sample)
        let second = try #require(secondController.player)
        #expect(second !== first)
        #expect(second.stickySubtitle == expected)
    }

    @Test("An explicit subtitle pick from the detail page stops the sticky match resolving again")
    func explicitSubtitleSelectionLatchesTheStickyMatch() throws {
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        let controller = try presenter.prepare(url: sample)
        let player = try #require(controller.player)
        player.stickySubtitle = StickySubtitleDescriptor(
            lang: "eng",
            title: "English SDH",
            isForced: false
        )
        player.fileLoadedForSubs = true
        let streams = MediaSourceStreams(
            sourceID: nil,
            video: [],
            audio: [],
            subtitles: [
                MediaStreamChoice(
                    index: 4,
                    typeOrdinal: 0,
                    display: "English",
                    language: "eng",
                    title: "English",
                    isDefault: false,
                    isExternal: false
                ),
            ],
            summary: []
        )

        PendingPlaybackSelection(subtitleStreamIndex: 4).apply(to: player, streams: streams)
        #expect(player.stickySubApplied)
        #expect(player.client.getPropertyString(name: "sid") == "1")

        let embedded = MpvTrack(id: 1, type: "sub", title: "English", lang: "eng")
        let external = MpvTrack(id: 2, type: "sub", title: "English SDH", lang: "eng")
        player.updateTracks([embedded, external])
        #expect(player.client.getPropertyString(name: "sid") == "1")
    }
}
