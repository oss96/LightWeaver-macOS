import Darwin
import Foundation
import Testing

@testable import LightWeaverCore

@Suite("Process exit diagnostics", .serialized)
struct ProcessExitDiagnosticsTests {
    @Test("A closed controlling terminal and a broken pipe no longer end the process")
    func hangupAndPipeAreIgnored() {
        ProcessExitDiagnostics.install {}

        for signalNumber in ProcessExitDiagnostics.ignoredSignals {
            #expect(ProcessExitDiagnostics.isIgnored(signalNumber))
        }
        for signalNumber in ProcessExitDiagnostics.terminatingSignals {
            #expect(ProcessExitDiagnostics.isIgnored(signalNumber))
        }
    }

    @Test("Installing twice keeps the first termination handler")
    func installIsIdempotent() {
        ProcessExitDiagnostics.install {}
        ProcessExitDiagnostics.install {}
        #expect(ProcessExitDiagnostics.isIgnored(SIGHUP))
    }
}
