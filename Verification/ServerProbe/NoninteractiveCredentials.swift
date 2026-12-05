import Foundation
import Darwin
import LightWeaverCore
import LocalAuthentication
import Security

#if DEBUG
struct NoninteractiveCredentials: CredentialStorage {
    static func suppressInteraction() throws -> CFString {
        guard let handle = dlopen(nil, RTLD_LAZY) else {
            throw ProbeFailure.keychainPolicyUnavailable
        }
        defer { dlclose(handle) }
        guard let setter = dlsym(handle, "SecKeychainSetUserInteractionAllowed"),
              let getter = dlsym(handle, "SecKeychainGetUserInteractionAllowed"),
              let policy = dlsym(handle, "kSecUseAuthenticationUIFail")
        else { throw ProbeFailure.keychainPolicyUnavailable }
        typealias SetInteraction = @convention(c) (UInt8) -> OSStatus
        typealias GetInteraction = @convention(c) (UnsafeMutablePointer<UInt8>) -> OSStatus
        let setInteraction = unsafeBitCast(setter, to: SetInteraction.self)
        let getInteraction = unsafeBitCast(getter, to: GetInteraction.self)
        let status = setInteraction(0)
        guard status == errSecSuccess else { throw KeychainError.unhandled(status) }
        var allowed: UInt8 = 1
        let readStatus = getInteraction(&allowed)
        guard readStatus == errSecSuccess else { throw KeychainError.unhandled(readStatus) }
        guard allowed == 0 else { throw ProbeFailure.keychainPolicyUnavailable }
        return policy.assumingMemoryBound(to: CFString.self).pointee
    }

    func read() throws -> Data? {
        let context = LAContext()
        context.interactionNotAllowed = true
        for account in ["profiles.v2", "profiles"] {
            let authenticationUIFail = try Self.suppressInteraction()
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "\(LightWeaver.bundleIdentifier).credentials",
                kSecAttrAccount as String: account,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne,
                kSecUseAuthenticationContext as String: context,
                kSecUseAuthenticationUI as String: authenticationUIFail,
            ]
            var result: CFTypeRef?
            alarm(10)
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            alarm(0)
            if status == errSecSuccess { return result as? Data }
            if status != errSecItemNotFound { throw KeychainError.unhandled(status) }
        }
        return nil
    }

    func write(_ data: Data) throws { throw ProbeFailure.readOnlyStorage }
    func delete() throws { throw ProbeFailure.readOnlyStorage }
}
#endif
