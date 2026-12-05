import LightWeaverPlayer
import AppKit
import SwiftUI
import Testing

@testable import LightWeaverUI

@Suite("Drawn sliders")
@MainActor
struct DrawnSliderTests {
    private let plainTrack = SliderTrackGeometry(
        width: 200, thumbDiameter: 0, range: 0...1, step: 0
    )
    private let volumeTrack = SliderTrackGeometry(
        width: 80, thumbDiameter: 10, range: 0...100, step: 1
    )

    @Test("A press maps to the value under the pointer")
    func pressMapsToValue() {
        #expect(plainTrack.value(atX: 0) == 0)
        #expect(plainTrack.value(atX: 50) == 0.25)
        #expect(plainTrack.value(atX: 200) == 1)
    }

    @Test("The thumb is centred under the pointer across the whole track")
    func thumbCentresUnderThePointer() {
        #expect(volumeTrack.value(atX: 5) == 0)
        #expect(volumeTrack.value(atX: 40) == 50)
        #expect(volumeTrack.value(atX: 75) == 100)
        for x in stride(from: 5.0, through: 75.0, by: 5.0) {
            let value = volumeTrack.value(atX: x)
            #expect(abs(volumeTrack.thumbCenterX(for: value) - x) <= volumeTrack.step * 70 / 100)
        }
    }

    @Test("Positions beyond either end clamp, so a drag can leave the track")
    func positionsClamp() {
        #expect(volumeTrack.value(atX: -300) == 0)
        #expect(volumeTrack.value(atX: 4_000) == 100)
        #expect(plainTrack.value(atX: -1) == 0)
        #expect(plainTrack.value(atX: 201) == 1)
    }

    @Test("Values snap to the step and stay inside the range")
    func valuesSnap() {
        let scale = SliderTrackGeometry(width: 110, thumbDiameter: 10, range: 0.5...2, step: 0.1)
        #expect(abs(scale.value(atX: 55) - 1.3) < 1e-9)
        #expect(scale.snapped(9) == 2)
        #expect(scale.snapped(-9) == 0.5)
        #expect(abs(scale.snapped(1.04) - 1.0) < 1e-9)
    }

    @Test("A zero-width track has no travel and cannot divide by zero")
    func degenerateTrack() {
        let empty = SliderTrackGeometry(width: 0, thumbDiameter: 10, range: 0...100, step: 1)
        #expect(empty.value(atX: 30) == 0)
        #expect(empty.thumbCenterX(for: 100) == 5)
    }

    @Test("Adjusting steps the value and clamps at the ends")
    func adjustingClamps() {
        #expect(volumeTrack.adjusted(98, by: 5) == 100)
        #expect(volumeTrack.adjusted(3, by: -5) == 0)
        #expect(volumeTrack.adjusted(50, by: 5) == 55)
    }

    @Test("A press begins the drag and reports its value, and the same press keeps dragging")
    func pressContinuesAsDrag() {
        var events: [String] = []
        let actions = SliderActions(
            begin: { events.append("begin") },
            change: { events.append("change \($0)") },
            end: { events.append("end") }
        )
        var session = SliderDragSession()

        session.drag(atX: 40, in: volumeTrack, actions: actions)
        #expect(events == ["begin", "change 50.0"])

        session.drag(atX: 75, in: volumeTrack, actions: actions)
        session.drag(atX: 500, in: volumeTrack, actions: actions)
        session.release(actions: actions)
        #expect(events == ["begin", "change 50.0", "change 100.0", "change 100.0", "end"])

        session.release(actions: actions)
        #expect(events.count == 5)
    }

    @Test("A new press after a release begins a new drag")
    func secondPressBeginsAgain() {
        var begins = 0
        let actions = SliderActions(begin: { begins += 1 }, change: { _ in })
        var session = SliderDragSession()
        session.drag(atX: 10, in: volumeTrack, actions: actions)
        session.release(actions: actions)
        session.drag(atX: 60, in: volumeTrack, actions: actions)
        #expect(begins == 2)
    }

    @Test("A zero-width track ignores presses")
    func zeroWidthIgnoresPresses() {
        var changes = 0
        let actions = SliderActions(change: { _ in changes += 1 })
        var session = SliderDragSession()
        session.drag(
            atX: 5,
            in: SliderTrackGeometry(width: 0, thumbDiameter: 0, range: 0...1, step: 0),
            actions: actions
        )
        #expect(changes == 0)
        #expect(!session.isActive)
    }

    @Test("The volume slider sets the level from the press, then follows the drag")
    func volumeWiring() {
        let model = PlayerOsdModel()
        var session = SliderDragSession()

        session.drag(atX: 20, in: volumeTrack, actions: model.volumeSliderActions)
        #expect(model.volume == 21)

        session.drag(atX: 60, in: volumeTrack, actions: model.volumeSliderActions)
        #expect(model.volume == 79)
        session.release(actions: model.volumeSliderActions)
        #expect(model.volume == 79)
    }

    @Test("The scrub bar tracks the preview and commits the displayed position on release")
    func scrubWiring() throws {
        let windowController = PlayerWindowController()
        defer { windowController.close() }
        let player = try windowController.startPlayer()
        let model = PlayerOsdModel()
        model.attach(player: player)
        player.onDurationChanged?(100)
        player.onPositionChanged?(10)

        var session = SliderDragSession()
        session.drag(atX: 100, in: plainTrack, actions: model.scrubSliderActions)
        #expect(model.isScrubbing)
        #expect(model.displayedPosition == 50)
        #expect(model.timePos == 10)

        session.drag(atX: 150, in: plainTrack, actions: model.scrubSliderActions)
        #expect(model.displayedPosition == 75)

        session.release(actions: model.scrubSliderActions)
        #expect(!model.isScrubbing)
        #expect(model.timePos == 75)
    }

    @Test("Adjusting the volume steps by the accessibility step and clamps at the ends")
    func volumeAdjustPath() {
        let model = PlayerOsdModel()
        let actions = model.volumeSliderActions

        actions.apply(volumeTrack.snapped(98 + 5), from: 98)
        #expect(model.volume == 100)

        actions.apply(volumeTrack.snapped(100 - 5), from: 100)
        #expect(model.volume == 95)

        actions.apply(95, from: 95)
        #expect(model.volume == 95)
    }

    @Test("Adjusting a slider with a custom adjust action reports the direction only")
    func customAdjustReportsDirection() {
        var directions: [AccessibilityAdjustmentDirection] = []
        var changes = 0
        let actions = SliderActions(
            change: { _ in changes += 1 },
            adjust: { directions.append($0) }
        )

        actions.apply(0.6, from: 0.5)
        actions.apply(0.4, from: 0.5)
        actions.apply(0.5, from: 0.5)

        #expect(directions == [.increment, .decrement])
        #expect(changes == 0)
    }

    @Test("A plain adjust runs as one complete gesture")
    func plainAdjustIsOneGesture() {
        var events: [String] = []
        let actions = SliderActions(
            begin: { events.append("begin") },
            change: { events.append("change \($0)") },
            end: { events.append("end") }
        )
        actions.apply(70, from: 65)
        #expect(events == ["begin", "change 70.0", "end"])
    }

    @Test("The drawn slider builds no AppKit control, including its accessibility slider")
    func drawnSliderHasNoAppKitControls() {
        let hosting = NSHostingView(
            rootView: DrawnSlider(
                value: 40,
                range: 0...100,
                step: 1,
                adjustStep: 5,
                label: "Volume",
                valueDescription: "40 percent",
                actions: SliderActions(change: { _ in })
            )
            .frame(width: 80, height: 16)
        )
        hosting.frame = NSRect(x: 0, y: 0, width: 80, height: 16)
        hosting.layoutSubtreeIfNeeded()
        _ = hosting.accessibilityChildren()

        func descendants(of view: NSView) -> [NSView] {
            view.subviews + view.subviews.flatMap(descendants(of:))
        }
        let all = descendants(of: hosting)
        #expect(!all.contains { $0 is NSSlider })
        #expect(!all.contains { $0 is NSProgressIndicator })
    }

    @Test("A press on a bar with no duration does not begin a scrub or seek")
    func zeroDurationBarIsInert() {
        let model = PlayerOsdModel()
        var seeks: [Double] = []
        model.seekInterceptor = { seeks.append($0) }
        var session = SliderDragSession()

        session.drag(atX: 100, in: plainTrack, actions: model.scrubSliderActions)
        session.release(actions: model.scrubSliderActions)

        #expect(!model.isScrubbing)
        #expect(seeks.isEmpty)
    }

    @Test("The first move of a scrub seeks at once and the release seeks exactly")
    func liveSeekThenExactRelease() throws {
        let windowController = PlayerWindowController()
        defer { windowController.close() }
        let player = try windowController.startPlayer()
        let model = PlayerOsdModel()
        model.attach(player: player)
        player.onDurationChanged?(100)
        var seeks: [Double] = []
        model.seekInterceptor = { seeks.append($0) }

        var session = SliderDragSession()
        session.drag(atX: 100, in: plainTrack, actions: model.scrubSliderActions)
        #expect(seeks == [50])

        session.drag(atX: 101, in: plainTrack, actions: model.scrubSliderActions)
        session.drag(atX: 102, in: plainTrack, actions: model.scrubSliderActions)
        #expect(seeks == [50])

        session.drag(atX: 150, in: plainTrack, actions: model.scrubSliderActions)
        session.release(actions: model.scrubSliderActions)
        #expect(seeks.last == 75)
    }

    @Test("A move swallowed by the throttle is sent once the interval has passed")
    func trailingSeekDeliversTheLastPosition() async throws {
        let windowController = PlayerWindowController()
        defer { windowController.close() }
        let player = try windowController.startPlayer()
        let model = PlayerOsdModel()
        model.attach(player: player)
        player.onDurationChanged?(100)
        var seeks: [Double] = []
        model.seekInterceptor = { seeks.append($0) }

        var session = SliderDragSession()
        session.drag(atX: 40, in: plainTrack, actions: model.scrubSliderActions)
        session.drag(atX: 180, in: plainTrack, actions: model.scrubSliderActions)
        #expect(seeks == [20])

        let deadline = ContinuousClock.now + .seconds(5)
        while seeks.count < 2, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(seeks == [20, 90])

        session.release(actions: model.scrubSliderActions)
        #expect(seeks == [20, 90, 90])
    }

    @Test("An admitted seek replaces pending work before the next trailing position")
    func admittedSeekRearmsTheTrailingPosition() async throws {
        let windowController = PlayerWindowController()
        defer { windowController.close() }
        let player = try windowController.startPlayer()
        let model = PlayerOsdModel()
        model.attach(player: player)
        player.onDurationChanged?(100)
        var seeks: [Double] = []
        model.seekInterceptor = { seeks.append($0) }

        model.beginScrub()
        model.updateScrub(fraction: 0.1)
        model.updateScrub(fraction: 0.2)
        #expect(model.trailingSeekTask != nil)

        model.scrubSeekThrottle.reset()
        let admitted = model.scrubSeekThrottle.admit(position: 10, at: .now - .seconds(1))
        #expect(admitted)
        model.updateScrub(fraction: 0.3)
        #expect(seeks == [10, 30])
        #expect(model.trailingSeekTask == nil)
        model.updateScrub(fraction: 0.4)

        let deadline = ContinuousClock.now + .seconds(5)
        while seeks.count < 3, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(seeks == [10, 30, 40])
        #expect(model.scrubPosition == 40)
        #expect(model.trailingSeekTask == nil)
        model.endScrub()
        #expect(seeks == [10, 30, 40, 40])
    }

    @Test("Releasing before the trailing seek fires sends only the exact release seek")
    func releaseCancelsTheTrailingSeek() async throws {
        let windowController = PlayerWindowController()
        defer { windowController.close() }
        let player = try windowController.startPlayer()
        let model = PlayerOsdModel()
        model.attach(player: player)
        player.onDurationChanged?(100)
        var seeks: [Double] = []
        model.seekInterceptor = { seeks.append($0) }

        var session = SliderDragSession()
        session.drag(atX: 40, in: plainTrack, actions: model.scrubSliderActions)
        session.drag(atX: 180, in: plainTrack, actions: model.scrubSliderActions)
        session.release(actions: model.scrubSliderActions)
        try await Task.sleep(for: .milliseconds(400))

        #expect(seeks == [20, 90])
    }

    @Test("Seeks during a drag are spaced by the throttle interval")
    func throttleSpacesSeeks() {
        var throttle = ScrubSeekThrottle(interval: .milliseconds(100))
        let start = ContinuousClock.now

        let admitted = [
            (10.0, 0), (11.0, 40), (12.0, 99), (13.0, 100), (14.0, 150), (15.0, 210),
        ].map { position, milliseconds in
            throttle.admit(position: position, at: start + .milliseconds(milliseconds))
        }
        #expect(admitted == [true, false, false, true, false, true])
    }

    @Test("The throttle skips a repeated position and starts fresh after a reset")
    func throttleSkipsRepeatsAndResets() {
        var throttle = ScrubSeekThrottle(interval: .milliseconds(100))
        let start = ContinuousClock.now

        let first = throttle.admit(position: 10, at: start)
        let repeated = throttle.admit(position: 10, at: start + .seconds(5))
        throttle.reset()
        let afterReset = throttle.admit(position: 10, at: start + .milliseconds(1))
        #expect([first, repeated, afterReset] == [true, false, true])
    }
}
