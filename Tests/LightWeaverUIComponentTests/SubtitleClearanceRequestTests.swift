import CoreGraphics
import LightWeaverPlayer
import Testing

@testable import LightWeaverUI

@Suite("Subtitle clearance request")
struct SubtitleClearanceRequestTests {
    @Test("Without a flyout the bar decides, with the bar's floor")
    func barOnly() {
        let request = SubtitleClearanceRequest(bottomInset: 96, obstacles: [], surfaceHeight: 720)
        #expect(request.coveredHeight == 96)
        #expect(request.minimumPercent == SubtitleClearance.minimumPercent)
    }

    @Test("A flyout reaching above the bar covers down from its top edge, with a lower floor")
    func flyoutAboveBar() {
        let request = SubtitleClearanceRequest(
            bottomInset: 96,
            obstacles: [CGRect(x: 700, y: 300, width: 400, height: 300)],
            surfaceHeight: 720
        )
        #expect(request.coveredHeight == 420)
        #expect(request.minimumPercent == SubtitleClearance.flyoutMinimumPercent)
    }

    @Test("A flyout lower than the bar's top changes nothing")
    func flyoutBelowBar() {
        let request = SubtitleClearanceRequest(
            bottomInset: 200,
            obstacles: [CGRect(x: 700, y: 600, width: 400, height: 80)],
            surfaceHeight: 720
        )
        #expect(request.coveredHeight == 200)
        #expect(request.minimumPercent == SubtitleClearance.minimumPercent)
    }
}
