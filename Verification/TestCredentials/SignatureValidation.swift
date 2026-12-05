import Foundation
import LightWeaverCore
import Security

#if DEBUG
enum SignatureValidation {
    static func ownPersistentIdentity() throws {
        var code: SecCode?
        try check(SecCodeCopySelf([], &code))
        guard let code else { throw VerificationAccountError.invalidSignature }
        try check(SecCodeCheckValidity(
            code, [], persistentRequirement(identifier: "com.ossalali.LightWeaver.TestCredentials")
        ))
        var staticCode: SecStaticCode?
        try check(SecCodeCopyStaticCode(code, [], &staticCode))
        guard let staticCode else { throw VerificationAccountError.invalidSignature }
        var information: CFDictionary?
        try check(SecCodeCopySigningInformation(
            staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &information
        ))
        guard let values = information as? [String: Any],
              values[kSecCodeInfoIdentifier as String] as? String
                == "com.ossalali.LightWeaver.TestCredentials",
              values[kSecCodeInfoTeamIdentifier as String] as? String == "8UC7U36F9N",
              let certificates = values[kSecCodeInfoCertificates as String] as? [SecCertificate],
              !certificates.isEmpty
        else { throw VerificationAccountError.invalidSignature }
    }

    static func verificationApp(_ path: String) throws -> String {
        guard path.hasPrefix("/"), path.hasSuffix("/LightWeaverVerification.app") else {
            throw VerificationAccountError.invalidInput
        }
        let url = URL(fileURLWithPath: path)
        var code: SecStaticCode?
        try check(SecStaticCodeCreateWithPath(url as CFURL, [], &code))
        guard let code else { throw VerificationAccountError.invalidSignature }
        try check(SecStaticCodeCheckValidity(
            code, [], persistentRequirement(identifier: "com.ossalali.LightWeaver.UIVerification")
        ))
        var information: CFDictionary?
        try check(SecCodeCopySigningInformation(
            code, SecCSFlags(rawValue: kSecCSSigningInformation), &information
        ))
        guard let values = information as? [String: Any],
              values[kSecCodeInfoIdentifier as String] as? String
                == "com.ossalali.LightWeaver.UIVerification",
              values[kSecCodeInfoTeamIdentifier as String] as? String == "8UC7U36F9N",
              let certificates = values[kSecCodeInfoCertificates as String] as? [SecCertificate],
              !certificates.isEmpty
        else { throw VerificationAccountError.invalidSignature }
        let binary = url.appendingPathComponent("Contents/MacOS/LightWeaverVerification")
        guard FileManager.default.isExecutableFile(atPath: binary.path) else {
            throw VerificationAccountError.invalidSignature
        }
        return url.path
    }

    private static func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw VerificationAccountError.invalidSignature }
    }

    private static func persistentRequirement(identifier: String) throws -> SecRequirement {
        let expression = "identifier \"\(identifier)\" and anchor apple generic "
            + "and certificate leaf[subject.OU] = \"8UC7U36F9N\""
        var requirement: SecRequirement?
        try check(SecRequirementCreateWithString(expression as CFString, [], &requirement))
        guard let requirement else { throw VerificationAccountError.invalidSignature }
        return requirement
    }
}
#endif
