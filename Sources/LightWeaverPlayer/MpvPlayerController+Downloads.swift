import Foundation
import LightWeaverCore
import MpvCore

extension ProgressiveDownloadReader: MpvStreamReader {}

extension MpvPlayerController {
    public func register(download: ProgressiveDownloadSource) throws -> URL {
        try client.registerStream { try download.makeReader() }
    }
}
