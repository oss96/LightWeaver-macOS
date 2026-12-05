import Darwin
import Foundation
import os

public enum ProcessExitDiagnostics {
    private static let logger = Logger(subsystem: "com.lightweaver", category: "lifecycle")
    private static let state = OSAllocatedUnfairLock(initialState: State())

    private struct State: @unchecked Sendable {
        var isInstalled = false
        var isTerminationExpected = false
        var sources: [any DispatchSourceSignal] = []
        var terminate: @Sendable () -> Void = {}
    }

    public static let ignoredSignals: [Int32] = [SIGHUP, SIGPIPE]
    public static let terminatingSignals: [Int32] = [SIGTERM, SIGINT]

    public static func install(terminate: @escaping @Sendable () -> Void) {
        let firstInstall = state.withLock { state -> Bool in
            guard !state.isInstalled else { return false }
            state.isInstalled = true
            state.terminate = terminate
            return true
        }
        guard firstInstall else { return }

        atexit { ProcessExitDiagnostics.logExit() }
        for signalNumber in ignoredSignals + terminatingSignals {
            signal(signalNumber, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .main)
            source.setEventHandler { handle(signalNumber) }
            source.resume()
            state.withLock { $0.sources.append(source) }
        }
        DiagnosticLogStore.shared.log("Exit diagnostics installed", category: "Lifecycle")
    }

    public static func markExpectedTermination() {
        state.withLock { $0.isTerminationExpected = true }
    }

    public static func isIgnored(_ signalNumber: Int32) -> Bool {
        var action = sigaction()
        sigaction(signalNumber, nil, &action)
        return unsafeBitCast(action.__sigaction_u.__sa_handler, to: Int.self)
            == unsafeBitCast(SIG_IGN, to: Int.self)
    }

    private static func handle(_ signalNumber: Int32) {
        let name = signalName(signalNumber)
        if terminatingSignals.contains(signalNumber) {
            logger.fault("Received \(name, privacy: .public); terminating")
            DiagnosticLogStore.shared.log(
                "Received \(name); terminating", level: .error, category: "Lifecycle"
            )
            markExpectedTermination()
            state.withLock { $0.terminate }()
        } else {
            logger.fault("Received \(name, privacy: .public); ignored, still running")
            DiagnosticLogStore.shared.log(
                "Received \(name); ignored", level: .error, category: "Lifecycle"
            )
        }
    }

    private static func logExit() {
        let expected = state.withLock { $0.isTerminationExpected }
        if expected {
            logger.info("Process exiting after an expected termination")
            return
        }
        let backtrace = Thread.callStackSymbols.joined(separator: "\n")
        logger.fault(
            "exit() called without a termination request:\n\(backtrace, privacy: .public)"
        )
    }

    private static func signalName(_ signalNumber: Int32) -> String {
        switch signalNumber {
        case SIGHUP: "SIGHUP"
        case SIGPIPE: "SIGPIPE"
        case SIGTERM: "SIGTERM"
        case SIGINT: "SIGINT"
        default: "signal \(signalNumber)"
        }
    }
}
