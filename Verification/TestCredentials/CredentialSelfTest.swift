import Foundation
import LightWeaverCore

#if DEBUG
enum CredentialSelfTest {
    static func run(_ arguments: [String]) throws {
        guard arguments.count == 1 else { throw VerificationAccountError.invalidInput }
        try SignatureValidation.ownPersistentIdentity()
        try verifyBoundedInput()
        try verifyAppTrustRefusal()
        try verifyNonAppleCertificateRefusal()
        GuestKeychainUnlock.unlockIfNeeded()
        let profile = "fixture-\(UUID().uuidString)"
        let keychain = try VerificationAccountKeychain(profile: profile)
        let value = try VerificationTestAccount(
            serverURL: "https://fixture.invalid",
            username: "fixture-user",
            password: "fixture-password"
        )
        try keychain.store(value, trustedExecutable: nil)
        defer { try? keychain.delete() }
        guard try keychain.read() == value else { throw VerificationAccountError.invalidInput }
        let missing = try VerificationAccountKeychain(profile: "fixture-\(UUID().uuidString)")
        guard try missing.read() == nil else { throw VerificationAccountError.invalidInput }
        let ownPath = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL.path
        guard try launch(ownPath, arguments: ["self-test-read", profile]) == 0 else {
            throw VerificationAccountError.invalidSignature
        }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let untrusted = directory.appendingPathComponent("untrusted-credential-reader")
        try FileManager.default.copyItem(at: URL(fileURLWithPath: ownPath), to: untrusted)
        guard try launch("/usr/bin/codesign", arguments: [
            "--force", "--sign", "-", "--identifier", "invalid.fixture.reader", untrusted.path,
        ]) == 0 else { throw VerificationAccountError.invalidSignature }
        guard try launch(untrusted.path, arguments: ["self-test-read", profile]) != 0 else {
            throw VerificationAccountError.invalidSignature
        }
        try keychain.delete()
        guard try keychain.read() == nil else { throw VerificationAccountError.invalidInput }
        print("PASS: bounded import, item round-trip, process trust, refusal, isolation, deletion.")
        print("PASS: valid non-Apple certificate with injected Team ID is refused.")
    }

    private static func verifyAppTrustRefusal() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        do {
            _ = try SignatureValidation.verificationApp("/tmp/InvalidApp")
            throw VerificationAccountError.invalidInput
        } catch VerificationAccountError.invalidInput { }

        let fakeApp = directory.appendingPathComponent("LightWeaverVerification.app")
        let macosDir = fakeApp.appendingPathComponent("Contents/MacOS")
        try FileManager.default.createDirectory(at: macosDir, withIntermediateDirectories: true)
        let binary = macosDir.appendingPathComponent("LightWeaverVerification")
        let ownPath = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
        try FileManager.default.copyItem(at: ownPath, to: binary)
        let infoPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>CFBundleExecutable</key>
            <string>LightWeaverVerification</string>
            <key>CFBundleIdentifier</key>
            <string>com.ossalali.LightWeaver.UIVerification</string>
        </dict>
        </plist>
        """
        try infoPlist.write(
            to: fakeApp.appendingPathComponent("Contents/Info.plist"),
            atomically: true,
            encoding: .utf8
        )
        guard try launch("/usr/bin/codesign", arguments: [
            "--force", "--sign", "-", "--identifier",
            "com.ossalali.LightWeaver.UIVerification", fakeApp.path,
        ]) == 0 else { throw VerificationAccountError.invalidSignature }
        guard try launch("/usr/bin/codesign", arguments: [
            "--verify", "--deep", "--strict", fakeApp.path,
        ]) == 0 else { throw VerificationAccountError.invalidSignature }

        do {
            _ = try SignatureValidation.verificationApp(fakeApp.path)
            throw VerificationAccountError.invalidInput
        } catch VerificationAccountError.invalidSignature { }
    }

    private static func verifyBoundedInput() throws {
        let data = Data("fixture".utf8)
        guard try readPipe(data) == data else {
            throw VerificationAccountError.invalidInput
        }
        do {
            _ = try readPipe(Data(repeating: 65, count: 32_769))
        } catch VerificationAccountError.invalidInput {
            return
        }
        throw VerificationAccountError.invalidInput
    }

    private static func readPipe(_ data: Data) throws -> Data {
        let pipe = Pipe()
        let writer = pipe.fileHandleForWriting
        DispatchQueue.global().async {
            try? writer.write(contentsOf: data)
            try? writer.close()
        }
        defer { try? pipe.fileHandleForReading.close() }
        return try CredentialInput.read(pipe.fileHandleForReading)
    }

    static func importFixture(_ arguments: [String]) throws {
        guard arguments.count == 1 else { throw VerificationAccountError.invalidInput }
        try SignatureValidation.ownPersistentIdentity()
        let value = try VerificationTestAccount.decode(
            CredentialInput.read(FileHandle.standardInput)
        )
        guard value.serverURL == "https://fixture.invalid", value.username == "fixture-user",
              value.password == "fixture-password"
        else { throw VerificationAccountError.invalidInput }
        print("PASS: bounded private stdin fixture import.")
    }

    static func read(_ arguments: [String]) throws {
        guard arguments.count == 2, arguments[1].hasPrefix("fixture-") else {
            throw VerificationAccountError.invalidInput
        }
        GuestKeychainUnlock.unlockIfNeeded()
        guard let value = try VerificationAccountKeychain(profile: arguments[1]).read(),
              value.serverURL == "https://fixture.invalid"
        else { throw VerificationAccountError.invalidInput }
    }

    private static func launch(_ path: String, arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }
}
#endif
