import Foundation

/// Inline playback of something on this Mac: a picked or downloaded file, or a download
/// still in progress that plays while it transfers.
public struct LocalPlaybackRoute: Hashable, Sendable {
    public enum Source: Hashable, Sendable {
        case file(URL)
        case download(id: String)
    }

    public let title: String
    public let source: Source

    public init(title: String, source: Source) {
        self.title = title
        self.source = source
    }

    var caption: String {
        switch source {
        case .file: "Playing from this Mac"
        case .download: "Playing while downloading"
        }
    }
}
