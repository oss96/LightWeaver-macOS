import Darwin
import Foundation
import LightWeaverCore
import Security

#if DEBUG
extension CredentialSelfTest {
    static func verifyNonAppleCertificateRefusal() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let identity = try nonAppleIdentity(in: directory)
        let app = try certificateFixtureApp(in: directory)
        try signCertificateFixture(app, identity: identity)
        try verifyCertificateFixtureMetadata(app)
        do {
            _ = try SignatureValidation.verificationApp(app.path)
        } catch VerificationAccountError.invalidSignature {
            return
        }
        throw VerificationAccountError.invalidSignature
    }

    private static func nonAppleIdentity(in directory: URL) throws -> CFTypeRef {
        let key = directory.appendingPathComponent("fixture.key")
        let certificate = directory.appendingPathComponent("fixture.crt")
        let archive = directory.appendingPathComponent("fixture.p12")
        let configuration = directory.appendingPathComponent("certificate.conf")
        try """
        [req]
        distinguished_name = subject
        [subject]
        [codesigning]
        basicConstraints = critical,CA:FALSE
        keyUsage = critical,digitalSignature
        extendedKeyUsage = codeSigning
        subjectKeyIdentifier = hash
        """.write(to: configuration, atomically: true, encoding: .utf8)
        try runFixtureOpenSSL([
            "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-sha256", "-days", "1",
            "-subj", "/CN=LightWeaver Untrusted Fixture/OU=8UC7U36F9N",
            "-config", configuration.path, "-extensions", "codesigning",
            "-keyout", key.path, "-out", certificate.path,
        ])
        try runFixtureOpenSSL([
            "pkcs12", "-export", "-inkey", key.path, "-in", certificate.path,
            "-out", archive.path, "-passout", "pass:fixture",
        ])
        let data = try Data(contentsOf: archive)
        let options: [String: Any] = [
            kSecImportExportPassphrase as String: "fixture",
            kSecImportToMemoryOnly as String: true,
        ]
        var items: CFArray?
        guard SecPKCS12Import(data as CFData, options as CFDictionary, &items) == errSecSuccess,
              let first = (items as? [[String: Any]])?.first,
              let identity = first[kSecImportItemIdentity as String]
        else { throw VerificationAccountError.invalidSignature }
        return identity as CFTypeRef
    }

    private static func certificateFixtureApp(in directory: URL) throws -> URL {
        let app = directory.appendingPathComponent("LightWeaverVerification.app")
        let contents = app.appendingPathComponent("Contents")
        let macos = contents.appendingPathComponent("MacOS")
        try FileManager.default.createDirectory(at: macos, withIntermediateDirectories: true)
        try FileManager.default.copyItem(
            at: URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL,
            to: macos.appendingPathComponent("LightWeaverVerification")
        )
        let plist: [String: String] = [
            "CFBundleExecutable": "LightWeaverVerification",
            "CFBundleIdentifier": "com.ossalali.LightWeaver.UIVerification",
        ]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
        return app
    }

    private static func signCertificateFixture(_ app: URL, identity: CFTypeRef) throws {
        guard let handle = dlopen(nil, RTLD_LAZY) else {
            throw VerificationAccountError.invalidSignature
        }
        defer { dlclose(handle) }
        guard let createSymbol = dlsym(handle, "SecCodeSignerCreate"),
              let addSymbol = dlsym(handle, "SecCodeSignerAddSignature")
        else { throw VerificationAccountError.invalidSignature }
        typealias CreateSigner = @convention(c) (
            CFDictionary, UInt32, UnsafeMutablePointer<CFTypeRef?>
        ) -> OSStatus
        typealias AddSignature = @convention(c) (CFTypeRef, SecStaticCode, UInt32) -> OSStatus
        let parameters: [String: Any] = [
            "signer": identity,
            "identifier": "com.ossalali.LightWeaver.UIVerification",
            "teamidentifier": "8UC7U36F9N",
        ]
        var signer: CFTypeRef?
        let create = unsafeBitCast(createSymbol, to: CreateSigner.self)
        let add = unsafeBitCast(addSymbol, to: AddSignature.self)
        var code: SecStaticCode?
        guard create(parameters as CFDictionary, 0, &signer) == errSecSuccess,
              SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess,
              let signer, let code, add(signer, code, 0) == errSecSuccess
        else { throw VerificationAccountError.invalidSignature }
    }

    private static func verifyCertificateFixtureMetadata(_ app: URL) throws {
        var code: SecStaticCode?
        var identifier: SecRequirement?
        let expression = "identifier \"com.ossalali.LightWeaver.UIVerification\""
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess,
              SecRequirementCreateWithString(expression as CFString, [], &identifier)
                == errSecSuccess,
              let code, let identifier
        else { throw VerificationAccountError.invalidSignature }
        guard SecStaticCodeCheckValidity(code, [], identifier) == errSecSuccess else {
            throw VerificationAccountError.invalidSignature
        }
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(
            code, SecCSFlags(rawValue: kSecCSSigningInformation), &information
        ) == errSecSuccess,
              let values = information as? [String: Any],
              values[kSecCodeInfoIdentifier as String] as? String
                == "com.ossalali.LightWeaver.UIVerification",
              values[kSecCodeInfoTeamIdentifier as String] as? String == "8UC7U36F9N",
              let certificates = values[kSecCodeInfoCertificates as String] as? [SecCertificate],
              !certificates.isEmpty
        else { throw VerificationAccountError.invalidSignature }
    }

    private static func runFixtureOpenSSL(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw VerificationAccountError.invalidSignature
        }
    }
}
#endif
