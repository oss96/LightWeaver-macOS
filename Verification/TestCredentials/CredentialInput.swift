import Foundation
import LightWeaverCore

#if DEBUG
enum CredentialInput {
    static func read(_ handle: FileHandle) throws -> Data {
        var data = Data()
        while data.count <= 32_768 {
            let limit = min(4_096, 32_769 - data.count)
            guard let next = try handle.read(upToCount: limit), !next.isEmpty else { return data }
            data.append(next)
        }
        throw VerificationAccountError.invalidInput
    }
}
#endif
