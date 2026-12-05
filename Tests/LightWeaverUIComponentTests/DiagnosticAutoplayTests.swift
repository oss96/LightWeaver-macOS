import Foundation
import Testing

@testable import LightWeaverUI

@Suite("Diagnostic autoplay hatch")
struct DiagnosticAutoplayTests {
    private let key = DiagnosticAutoplay.environmentKey

    private func url(
        _ environment: [String: String],
        readable: @escaping (String) -> Bool = { _ in true }
    ) -> URL? {
        DiagnosticAutoplay.requestedURL(environment: environment, isReadableFile: readable)
    }

    @Test("An absent variable asks for nothing")
    func absentVariable() {
        #expect(url([:]) == nil)
    }

    @Test("A readable path is opened")
    func readablePathIsOpened() {
        #expect(url([key: "/tmp/clip.mkv"])?.path == "/tmp/clip.mkv")
    }

    @Test("Surrounding whitespace is trimmed, because shells and copy-paste add it")
    func whitespaceIsTrimmed() {
        #expect(url([key: "  /tmp/clip.mkv\n"])?.path == "/tmp/clip.mkv")
    }

    @Test("A blank value asks for nothing rather than opening the current directory")
    func blankValues() {
        #expect(url([key: ""]) == nil)
        #expect(url([key: "   \t\n"]) == nil)
    }

    @Test("An unreadable path is declined, so a stale profile entry cannot block launch")
    func unreadablePathIsDeclined() {
        #expect(url([key: "/tmp/gone.mkv"], readable: { _ in false }) == nil)
    }

    @Test("Readability is judged on the trimmed path, not the raw value")
    func readabilityUsesTrimmedPath() {
        var probed: [String] = []
        _ = url([key: " /tmp/clip.mkv "], readable: { path in
            probed.append(path)
            return true
        })
        #expect(probed == ["/tmp/clip.mkv"])
    }
}
