import Darwin
import Foundation
import LightWeaverCore

#if DEBUG
enum GuestKeychainUnlock {
    static func unlockIfNeeded() {
        guard VerificationAccountContext.isVirtualMachineModel(
            VerificationAccountContext.machineModel
        ),
        NSUserName() == "admin",
        getuid() == 501
        else { return }

        guard let handle = dlopen(nil, RTLD_LAZY) else { return }
        defer { dlclose(handle) }

        guard let unlockSym = dlsym(handle, "SecKeychainUnlock") else { return }
        typealias UnlockFn = @convention(c) (
            CFTypeRef?, UInt32, UnsafeRawPointer?, DarwinBoolean
        ) -> OSStatus
        let unlock = unsafeBitCast(unlockSym, to: UnlockFn.self)

        let password = "admin"
        let passLength = UInt32(password.utf8.count)

        if let openSym = dlsym(handle, "SecKeychainOpen") {
            typealias OpenFn = @convention(c) (
                UnsafePointer<CChar>, UnsafeMutablePointer<CFTypeRef?>
            ) -> OSStatus
            let open = unsafeBitCast(openSym, to: OpenFn.self)
            let path = ("~/Library/Keychains/login.keychain-db" as NSString).expandingTildeInPath
            var keychain: CFTypeRef?
            let openStatus = path.withCString { open($0, &keychain) }
            if openStatus == 0, let keychain {
                password.withCString { passPtr in
                    _ = unlock(keychain, passLength, passPtr, DarwinBoolean(true))
                }
                if let setDefaultSym = dlsym(handle, "SecKeychainSetDefault") {
                    typealias SetDefaultFn = @convention(c) (CFTypeRef?) -> OSStatus
                    let setDefault = unsafeBitCast(setDefaultSym, to: SetDefaultFn.self)
                    _ = setDefault(keychain)
                }
            }
        }

        password.withCString { passPtr in
            _ = unlock(nil, passLength, passPtr, DarwinBoolean(true))
        }
    }
}
#endif
