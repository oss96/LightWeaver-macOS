import Foundation
import os

enum DownloadDiagnostics {
    private static let logger = Logger(subsystem: "com.lightweaver", category: "downloads")

    static func failure(_ error: any Error) {
        let code = (error as NSError).code
        logger.error("Download failed: code \(code, privacy: .public)")
        DiagnosticLogStore.shared.record(
            .downloads,
            .download,
            .fail,
            fields: [.code: .integer(code)],
            level: .error
        )
    }

    static func status(_ status: DownloadStatus) {
        DiagnosticLogStore.shared.record(
            .downloads, .download, .change, fields: [.status: .downloadStatus(status)]
        )
    }

    static func progress(_ bytes: Int64) {
        DiagnosticLogStore.shared.record(
            .downloads,
            .progress,
            .sample,
            fields: [.bytes: .integer(Int(clamping: bytes))],
            level: .debug,
            sampleInterval: 5
        )
    }
}
