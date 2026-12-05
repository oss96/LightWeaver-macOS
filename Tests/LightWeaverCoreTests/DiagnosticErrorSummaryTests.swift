import Foundation
import Get
import Testing

@testable import LightWeaverCore

@Suite("Safe diagnostic error summaries")
struct DiagnosticErrorSummaryTests {
    @Test("Network errors keep the code without their failing URL or description")
    func networkFailure() throws {
        let url = try #require(URL(string: "https://secret.invalid/PrivateTitle?api_key=SECRET"))
        let error = URLError(.cannotConnectToHost, userInfo: [
            NSURLErrorFailingURLErrorKey: url,
            NSLocalizedDescriptionKey: "PrivateTitle /Users/secret/PrivateFile SECRET",
        ])
        #expect(DiagnosticErrorSummary.describe(error) == "URLError -1004")
        #expect(JellyfinService.searchFailureSummary(error) == "URLError -1004")
    }

    @Test("HTTP failures keep their status and unknown errors omit payloads")
    func otherFailures() {
        #expect(DiagnosticErrorSummary.describe(APIError.unacceptableStatusCode(451)) == "HTTP 451")
        let error = NSError(domain: "https://secret.invalid/PrivateTitle", code: 42, userInfo: [
            NSLocalizedDescriptionKey: "/Users/secret/PrivateFile?api_key=SECRET",
        ])
        #expect(DiagnosticErrorSummary.describe(error) == "NSError 42")
        #expect(!JellyfinError.userFacingMessage(for: error).contains("PrivateFile"))
        #expect(DiagnosticErrorSummary.describe(KeychainError.unhandled(-25293))
                    == "Keychain -25293")
    }

    @Test("Credential read failures reach diagnostic storage without error payloads")
    func credentialFailureDestination() {
        struct PrivateFailureStorage: CredentialStorage {
            func read() throws -> Data? {
                throw NSError(domain: "https://private.invalid/PrivateTitle", code: 42, userInfo: [
                    NSLocalizedDescriptionKey: "/Users/secret/PrivateFile?api_key=SECRET",
                ])
            }
            func write(_ data: Data) throws {}
            func delete() throws {}
        }
        #expect(CredentialStore(storage: PrivateFailureStorage()).loadProfiles() == .empty)
        let entry = DiagnosticLogStore.shared.entries(category: "Jellyfin")
            .first { $0.message.hasPrefix("Stored credentials read failed: NSError 42") }
        #expect(entry?.message == "Stored credentials read failed: NSError 42")
        let export = DiagnosticLogStore.shared.exportRedactedText()
        #expect(!export.contains("PrivateTitle"))
        #expect(!export.contains("PrivateFile"))
        #expect(!export.contains("SECRET"))
    }
}
