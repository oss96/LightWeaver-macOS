import Foundation
import Get

/// Describes a failure without request URLs, paths, or error payloads.
public enum DiagnosticErrorSummary {
    public static func describe(_ error: any Error) -> String {
        if let error = error as? URLError {
            return "URLError \(error.code.rawValue)"
        }
        if case let APIError.unacceptableStatusCode(status)? = error as? APIError {
            return "HTTP \(status)"
        }
        if case let KeychainError.unhandled(status)? = error as? KeychainError {
            return "Keychain \(status)"
        }
        if type(of: error) == NSError.self {
            return "NSError \((error as NSError).code)"
        }
        return String(describing: type(of: error))
    }
}
