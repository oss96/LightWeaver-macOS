import Foundation

public final class ProgressiveDownloadSource: @unchecked Sendable {
    public let state: ProgressiveDownloadState
    private let remoteURL: URL
    private let authorization: String?
    private let configuration: URLSessionConfiguration

    public init(
        state: ProgressiveDownloadState,
        remoteURL: URL,
        authorization: String?,
        configuration: URLSessionConfiguration = .ephemeral
    ) {
        self.state = state
        self.remoteURL = remoteURL
        self.authorization = authorization
        self.configuration = configuration.copy() as? URLSessionConfiguration ?? .ephemeral
    }

    public func makeReader() throws -> ProgressiveDownloadReader {
        guard state.isValid else { throw ProgressiveDownloadError.unavailable }
        return ProgressiveDownloadReader(
            state: state,
            remoteURL: remoteURL,
            authorization: authorization,
            configuration: configuration
        )
    }
}
