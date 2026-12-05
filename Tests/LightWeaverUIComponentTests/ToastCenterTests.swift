import Foundation
import Testing

@testable import LightWeaverUI

@MainActor
private final class VideoProbe {
    var isShowing = true
    var notices: [String] = []
}

@MainActor
@Suite("Toasts")
struct ToastCenterTests {
    @Test("Info and success last 4 s, 6 s with an action; errors stay")
    func lifetimes() async {
        let time = ManualToastTime()
        let center = time.center()
        center.show(.info, "Info")
        center.show(.success, "Deleted", action: ToastAction("Undo") {})
        center.show(.error, "Failed", action: ToastAction("Retry") {})
        await time.settle()
        #expect(time.requested == [.seconds(4), .seconds(6)])
        await time.advance(by: .milliseconds(3_900))
        #expect(center.toasts.map(\.message) == ["Info", "Deleted", "Failed"])
        await time.advance(by: .milliseconds(100))
        #expect(center.toasts.map(\.message) == ["Deleted", "Failed"])
        await time.advance(by: .seconds(2))
        #expect(center.toasts.map(\.message) == ["Failed"])
        await time.advance(by: .seconds(600))
        #expect(center.toasts.map(\.message) == ["Failed"])
    }

    @Test("A fourth toast drops the oldest, which counts as dismissed")
    func limit() async {
        let time = ManualToastTime()
        let center = time.center()
        var dismissed: [String] = []
        for name in ["A", "B", "C", "D"] {
            center.show(.error, name, onDismiss: { dismissed.append(name) })
        }
        #expect(center.toasts.map(\.message) == ["B", "C", "D"])
        #expect(dismissed == ["A"])
    }

    @Test("Hovering pauses the timer and leaving resumes it with what was left")
    func hoverPauses() async throws {
        let time = ManualToastTime()
        let center = time.center()
        let id = try #require(center.show(.info, "Paused"))
        await time.settle()
        await time.advance(by: .seconds(1))
        center.setHovering(true, over: id)
        await time.advance(by: .seconds(30))
        #expect(center.toasts.map(\.id) == [id])
        center.setHovering(false, over: id)
        await time.settle()
        #expect(time.requested.last == .seconds(3))
        await time.advance(by: .milliseconds(2_900))
        #expect(center.toasts.map(\.id) == [id])
        await time.advance(by: .milliseconds(100))
        #expect(center.toasts.isEmpty)
    }

    @Test("The action runs without the dismissal; closing runs only the dismissal")
    func actionAndClose() async throws {
        let center = ManualToastTime().center()
        var events: [String] = []
        let undo = center.show(
            .success,
            "Deleted",
            action: ToastAction("Undo") { events.append("undo") },
            onDismiss: { events.append("dismiss") }
        )
        center.performAction(try #require(undo))
        let closed = center.show(
            .success,
            "Deleted",
            action: ToastAction("Undo") { events.append("undo") },
            onDismiss: { events.append("dismiss") }
        )
        center.close(try #require(closed))
        #expect(events == ["undo", "dismiss"])
        #expect(center.toasts.isEmpty)
    }

    @Test("A toast with the same key replaces the one showing")
    func keyedReplacement() {
        let center = ManualToastTime().center()
        center.show(.error, "First", key: "browse")
        center.show(.info, "Other")
        center.show(.error, "Second", key: "browse")
        #expect(center.toasts.map(\.message) == ["Other", "Second"])
        center.close(key: "browse")
        #expect(center.toasts.map(\.message) == ["Other"])
        center.closeAll()
    }

    @Test("Over video a toast becomes the player's notice and drops its action")
    func overVideo() {
        var announced: [String] = []
        let center = ManualToastTime().center { announced.append($0) }
        let video = VideoProbe()
        center.overVideo = { message in
            guard video.isShowing else { return false }
            video.notices.append(message)
            return true
        }
        var dismissed = false
        let id = center.show(
            .success,
            "Deleted",
            action: ToastAction("Undo") {},
            onDismiss: { dismissed = true }
        )
        #expect(id == nil)
        #expect(center.toasts.isEmpty)
        #expect(video.notices == ["Deleted"])
        #expect(dismissed)
        video.isShowing = false
        center.show(.error, "Failed")
        #expect(center.toasts.map(\.message) == ["Failed"])
        #expect(announced == ["Failed"])
    }
}
