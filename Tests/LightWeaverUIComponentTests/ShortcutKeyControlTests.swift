import AppKit
import LightWeaverCore
import SwiftUI
import Testing

@testable import LightWeaverUI

@MainActor
@Suite("Shortcut key control")
struct ShortcutKeyControlTests {
    private func width<V: View>(_ view: V) -> CGFloat {
        let host = NSHostingView(rootView: view)
        host.layoutSubtreeIfNeeded()
        return host.fittingSize.width
    }

    private func control(recording: Bool) -> ShortcutKeyControl {
        ShortcutKeyControl(
            action: .playPause,
            isRecording: recording,
            display: "Space",
            canClear: true,
            canReset: true,
            onChange: {},
            onClear: {},
            onReset: {}
        )
    }

    @Test("While recording, the row shows the dashed prompt and Esc to cancel, nothing else")
    func recordingShowsCancelHint() {
        let prompt = width(
            Text("Press new shortcut…").font(.system(size: 12)).padding(.horizontal, 10)
        )
        let hint = width(Text("Esc to cancel").font(.system(size: 12)).padding(.horizontal, 8))
        #expect(abs(width(control(recording: true)) - (prompt + 4 + hint)) <= 1)
    }
}
