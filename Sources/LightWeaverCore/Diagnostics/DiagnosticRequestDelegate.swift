import Foundation
import Get

struct DiagnosticRequestDelegate: APIClientDelegate, Sendable {
    let store: DiagnosticLogStore

    func client(_ client: APIClient, willSendRequest request: inout URLRequest) async throws {
        store.record(.network, .request, .start, fields: fields(request), level: .debug)
    }

    func client(
        _ client: APIClient,
        validateResponse response: HTTPURLResponse,
        data: Data,
        task: URLSessionTask
    ) throws {
        let success = (200..<300).contains(response.statusCode)
        var details = fields(task.originalRequest)
        details[.code] = .integer(response.statusCode)
        details[.bytes] = .integer(data.count)
        store.record(
            .network,
            .request,
            success ? .finish : .fail,
            fields: details,
            level: success ? .debug : .warning
        )
        if !success { throw APIError.unacceptableStatusCode(response.statusCode) }
    }

    func client(
        _ client: APIClient,
        shouldRetry task: URLSessionTask,
        error: any Error,
        attempts: Int
    ) async throws -> Bool {
        var details = fields(task.originalRequest)
        details[.code] = .integer((error as NSError).code)
        store.record(.network, .request, .fail, fields: details, level: .warning)
        return false
    }

    private func fields(_ request: URLRequest?) -> [DiagnosticField: DiagnosticValue] {
        [
            .operation: .operation(DiagnosticRequestKind.classify(request)),
            .method: .method(
                DiagnosticRequestMethod(rawValue: request?.httpMethod ?? "") ?? .other
            ),
        ]
    }
}
