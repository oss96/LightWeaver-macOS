import Foundation

public enum StreamURLValidationError: Error, Equatable, Sendable, LocalizedError {
    case empty
    case notAbsoluteHTTPURL

    public var errorDescription: String? {
        switch self {
        case .empty:
            "Enter a URL to stream."
        case .notAbsoluteHTTPURL:
            "Enter an absolute http:// or https:// address."
        }
    }
}

public struct StreamURLRequest: Hashable, Sendable {
    public static let acceptedSchemes: Set<String> = ["http", "https"]

    public let url: URL
    public let displayName: String

    public init(parsing text: String) throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw StreamURLValidationError.empty }
        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              Self.acceptedSchemes.contains(scheme),
              let host = components.host, !host.isEmpty,
              let url = components.url
        else {
            throw StreamURLValidationError.notAbsoluteHTTPURL
        }
        self.url = url
        displayName = Self.displayName(host: host, path: components.path)
    }

    static func displayName(host: String, path: String) -> String {
        let trailingSlashTrimmed = path.hasSuffix("/") && path.count > 1
            ? String(path.dropLast())
            : path
        return trailingSlashTrimmed == "/" || trailingSlashTrimmed.isEmpty
            ? host
            : host + trailingSlashTrimmed
    }
}
