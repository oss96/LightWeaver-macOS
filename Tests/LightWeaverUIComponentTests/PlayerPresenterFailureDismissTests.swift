import Foundation
import Testing

@testable import LightWeaverUI

@Suite("Dismissing a playback failure")
@MainActor
struct PlayerPresenterFailureDismissTests {
    private let sample = URL(fileURLWithPath: "/tmp/lightweaver-nonexistent.mkv")

    @Test("Dismiss closes the failed player, so the page shows its preview again")
    func dismissClosesThePlayer() throws {
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        try presenter.prepare(url: sample)
        let model = try #require(presenter.osdModel)
        model.playbackError = "Playback could not continue."
        #expect(presenter.isPresenting)

        model.dismissPlaybackFailure()

        #expect(!presenter.isPresenting)
        #expect(presenter.osdModel == nil)
    }

    @Test("Esc with only a failure up closes the failed player")
    func escapeClosesThePlayer() throws {
        let presenter = PlayerPresenter()
        defer { presenter.dismiss() }
        try presenter.prepare(url: sample)
        let model = try #require(presenter.osdModel)
        model.playbackError = "Playback could not continue."

        #expect(model.dismissInnermostLayer())
        #expect(!presenter.isPresenting)
    }
}
