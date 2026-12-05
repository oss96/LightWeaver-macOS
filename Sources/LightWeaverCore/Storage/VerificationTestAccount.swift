import Darwin
import Foundation
import LocalAuthentication
import Security

#if DEBUG
public struct VerificationTestAccount: Codable, Equatable, Sendable, CustomStringConvertible,
    CustomDebugStringConvertible {
    public let serverURL: String
    public let username: String
    public let password: String
    public var description: String { "VerificationTestAccount(redacted)" }
    public var debugDescription: String { description }

    public init(serverURL: String, username: String, password: String) throws {
        guard let url = URL(string: serverURL), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !password.isEmpty, username.count <= 1_024, password.count <= 8_192
        else { throw VerificationAccountError.invalidInput }
        self.serverURL = url.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        self.username = username
        self.password = password
    }

    public static func decode(_ data: Data) throws -> Self {
        guard data.count <= 32_768 else { throw VerificationAccountError.invalidInput }
        let value = try JSONDecoder().decode(Self.self, from: data)
        return try Self(
            serverURL: value.serverURL, username: value.username, password: value.password
        )
    }
}

public enum VerificationAccountError: Error, Sendable {
    case invalidInput
    case unavailablePolicy
    case keychain(OSStatus)
    case invalidSignature
    case untrustedContext
}

public enum VerificationAccountContext {
    public static func profile(
        environment: [String: String], bundleIdentifier: String?, machineModel: String
    ) -> String? {
        guard environment["LIGHTWEAVER_TEST_ACCOUNT"] == "1",
              bundleIdentifier == "com.ossalali.LightWeaver.UIVerification",
              isVirtualMachineModel(machineModel),
              let root = environment["LIGHTWEAVER_TEST_STORAGE"], root.hasPrefix("/tmp/"),
              !root.split(separator: "/").contains(".."),
              isTemporaryRoot(root),
              let runtimeProfile = environment["LIGHTWEAVER_TEST_PROFILE"],
              validProfile(runtimeProfile)
        else { return nil }
        if let accountProfile = environment["LIGHTWEAVER_TEST_ACCOUNT_PROFILE"] {
            return validProfile(accountProfile) ? accountProfile : nil
        }
        return runtimeProfile
    }

    private static func isTemporaryRoot(_ root: String) -> Bool {
        var candidate = URL(fileURLWithPath: root)
        while candidate.path != "/" {
            if let resolved = realpath(candidate.path, nil) {
                defer { free(resolved) }
                let path = String(cString: resolved)
                return path == "/private/tmp" || path.hasPrefix("/private/tmp/")
            }
            var information = stat()
            if lstat(candidate.path, &information) == 0 || errno != ENOENT { return false }
            candidate.deleteLastPathComponent()
        }
        return false
    }

    public static func isVirtualMachineModel(_ model: String) -> Bool {
        model.hasPrefix("VirtualMac") || model.hasPrefix("AppleVirtualMachine")
    }

    public static func validProfile(_ profile: String) -> Bool {
        !profile.isEmpty && profile.count <= 100
            && profile.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }

    public static var machineModel: String {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return "" }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &bytes, &size, nil, 0) == 0 else { return "" }
        let value = bytes.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(bytes: value, encoding: .utf8) ?? ""
    }
}

public struct VerificationAccountKeychain {
    public static let service = "com.ossalali.LightWeaver.dedicated-test-account"
    private let account: String

    public init(profile: String? = nil) throws {
        if let profile {
            guard VerificationAccountContext.validProfile(profile) else {
                throw VerificationAccountError.invalidInput
            }
            account = "guest-\(profile)"
        } else {
            account = "host"
        }
    }

    public func read() throws -> VerificationTestAccount? {
        try Self.withoutInteraction { failPolicy in
            let context = LAContext()
            context.interactionNotAllowed = true
            var query = selector
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
            query[kSecUseAuthenticationContext as String] = context
            query[kSecUseAuthenticationUI as String] = failPolicy
            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            if status == errSecItemNotFound { return nil }
            guard status == errSecSuccess else { throw VerificationAccountError.keychain(status) }
            guard let data = result as? Data else { throw VerificationAccountError.invalidInput }
            return try VerificationTestAccount.decode(data)
        }
    }

    public func store(
        _ credentials: VerificationTestAccount,
        trustedExecutable: String?,
        interactive: Bool = false
    ) throws {
        if interactive {
            try storeItem(credentials, trustedExecutable: trustedExecutable)
        } else {
            try Self.withoutInteraction { _ in
                try storeItem(credentials, trustedExecutable: trustedExecutable)
            }
        }
    }

    private func storeItem(
        _ credentials: VerificationTestAccount, trustedExecutable: String?
    ) throws {
        let access = try Self.access(trustedExecutable: trustedExecutable)
        let values: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(credentials),
            kSecAttrAccess as String: access,
        ]
        var item = selector
        item.merge(values) { _, new in new }
        let status = SecItemAdd(item as CFDictionary, nil)
        if status == errSecDuplicateItem {
            try Self.check(SecItemUpdate(selector as CFDictionary, values as CFDictionary))
        } else {
            try Self.check(status)
        }
    }

    public func delete() throws {
        try Self.withoutInteraction { _ in
            let status = SecItemDelete(selector as CFDictionary)
            if status != errSecItemNotFound { try Self.check(status) }
        }
    }

    private var selector: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: account,
        ]
    }

    private static func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw VerificationAccountError.keychain(status) }
    }

    private static func withoutInteraction<Value>(
        _ operation: (CFString) throws -> Value
    ) throws -> Value {
        guard let handle = dlopen(nil, RTLD_LAZY) else {
            throw VerificationAccountError.unavailablePolicy
        }
        defer { dlclose(handle) }
        guard let setter = dlsym(handle, "SecKeychainSetUserInteractionAllowed"),
              let getter = dlsym(handle, "SecKeychainGetUserInteractionAllowed"),
              let policy = dlsym(handle, "kSecUseAuthenticationUIFail")
        else { throw VerificationAccountError.unavailablePolicy }
        typealias Setter = @convention(c) (UInt8) -> OSStatus
        typealias Getter = @convention(c) (UnsafeMutablePointer<UInt8>) -> OSStatus
        let setInteraction = unsafeBitCast(setter, to: Setter.self)
        let getInteraction = unsafeBitCast(getter, to: Getter.self)
        var original: UInt8 = 1
        try check(getInteraction(&original))
        try check(setInteraction(0))
        let outcome: Result<Value, any Error> = Result {
            var allowed: UInt8 = 1
            try check(getInteraction(&allowed))
            guard allowed == 0 else { throw VerificationAccountError.unavailablePolicy }
            return try operation(policy.assumingMemoryBound(to: CFString.self).pointee)
        }
        try check(setInteraction(original))
        return try outcome.get()
    }

    private static func access(trustedExecutable: String?) throws -> CFTypeRef {
        guard let handle = dlopen(nil, RTLD_LAZY) else {
            throw VerificationAccountError.unavailablePolicy
        }
        defer { dlclose(handle) }
        guard let createTrusted = dlsym(handle, "SecTrustedApplicationCreateFromPath"),
              let createAccess = dlsym(handle, "SecAccessCreate")
        else { throw VerificationAccountError.unavailablePolicy }
        typealias Trusted = @convention(c) (
            UnsafePointer<CChar>?, UnsafeMutablePointer<CFTypeRef?>
        ) -> OSStatus
        typealias Access = @convention(c) (
            CFString, CFArray, UnsafeMutablePointer<CFTypeRef?>
        ) -> OSStatus
        let create = unsafeBitCast(createTrusted, to: Trusted.self)
        var own: CFTypeRef?
        try check(create(nil, &own))
        guard let own else { throw VerificationAccountError.unavailablePolicy }
        var trusted = [own]
        if let trustedExecutable {
            var application: CFTypeRef?
            try trustedExecutable.withCString { try check(create($0, &application)) }
            guard let application else { throw VerificationAccountError.unavailablePolicy }
            trusted.append(application)
        }
        var access: CFTypeRef?
        try check(unsafeBitCast(createAccess, to: Access.self)(
            "LightWeaver dedicated test account" as CFString, trusted as CFArray, &access
        ))
        guard let access else { throw VerificationAccountError.unavailablePolicy }
        return access
    }
}
#endif
