import Foundation
import Libmpv

/// A safe Swift interface to `mpv_handle`.
///
/// `MpvClient` is `Sendable` and coordinates all interactions with the C API of `libmpv`.
/// It encapsulates handle lifecycle, option and property accessors, commands, and event polling.
public final class MpvClient: @unchecked Sendable {
    private var handle: OpaquePointer?
    private let lock = NSLock()
    private var isDestroyed = false
    private var inFlightCount: Int = 0
    private var streamRegistrations: [MpvStreamRegistration] = []

    private init(handle: OpaquePointer) {
        self.handle = handle
    }

    deinit {
        terminateDestroy()
    }

    /// Creates an uninitialized mpv client handle.
    public static func create() throws -> MpvClient {
        guard let handle = mpv_create() else {
            throw MpvError(code: MPV_ERROR_NOMEM.rawValue, context: "mpv_create")
        }
        return MpvClient(handle: handle)
    }

    private func withHandle<R>(_ body: (OpaquePointer) throws -> R) throws -> R {
        lock.lock()
        guard let handle, !isDestroyed else {
            lock.unlock()
            throw MpvError(
                code: MPV_ERROR_UNINITIALIZED.rawValue,
                context: "MpvClient is uninitialized or destroyed"
            )
        }
        inFlightCount += 1
        lock.unlock()

        defer {
            lock.lock()
            inFlightCount -= 1
            lock.unlock()
        }

        return try body(handle)
    }

    private func withHandleNonThrowing<R>(_ body: (OpaquePointer) -> R?) -> R? {
        lock.lock()
        guard let handle, !isDestroyed else {
            lock.unlock()
            return nil
        }
        inFlightCount += 1
        lock.unlock()

        defer {
            lock.lock()
            inFlightCount -= 1
            lock.unlock()
        }

        return body(handle)
    }

    /// Initializes the mpv core. Must be called after pre-init options are configured.
    public func initialize() throws {
        try withHandle { handle in
            let status = mpv_initialize(handle)
            if status < 0 {
                throw MpvError(code: status, context: "mpv_initialize")
            }
        }
    }

    /// Destroys and frees the mpv handle if not already destroyed.
    public func destroy() {
        lock.lock()
        guard let handle, !isDestroyed else {
            lock.unlock()
            return
        }
        isDestroyed = true
        self.handle = nil
        lock.unlock()

        cancelStreamReads()
        mpv_wakeup(handle)
        waitForInFlightDrain()
        mpv_destroy(handle)
    }

    /// Quits the player, waits for core shutdown, and frees the handle.
    public func terminateDestroy() {
        lock.lock()
        guard let handle, !isDestroyed else {
            lock.unlock()
            return
        }
        isDestroyed = true
        self.handle = nil
        lock.unlock()

        cancelStreamReads()
        mpv_wakeup(handle)
        waitForInFlightDrain()
        mpv_terminate_destroy(handle)
    }

    /// Bounded drain timeout (500 × 10 ms = 5.0 s) matching C# `MpvPlayer.cs:916-926` (`Join(5s)`).
    /// The handle is cleared under the lock before drain starts, preventing any new callers
    /// from entering `withHandle`.
    private func waitForInFlightDrain() {
        var waited = 0
        while waited < 500 {
            lock.lock()
            let count = inFlightCount
            lock.unlock()
            if count == 0 { break }
            Thread.sleep(forTimeInterval: 0.01)
            waited += 1
        }
    }

    public func makeSoftwareRenderer() throws -> MpvSoftwareRenderer {
        try withHandle { try MpvSoftwareRenderer(handle: $0) }
    }

    public func registerStream(
        factory: @escaping @Sendable () throws -> any MpvStreamReader
    ) throws -> URL {
        let registration = MpvStreamRegistration(factory: factory)
        let identifier = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let scheme = "lwdownload" + identifier
        try withHandle { handle in
            let context = Unmanaged.passUnretained(registration).toOpaque()
            let status = scheme.withCString { prefix in
                mpv_stream_cb_add_ro(handle, prefix, context, openMpvStream)
            }
            if status < 0 { throw MpvError(code: status, context: "register download stream") }
            lock.withLock { streamRegistrations.append(registration) }
        }
        guard let url = URL(string: "\(scheme)://media") else {
            throw MpvError(
                code: MPV_ERROR_INVALID_PARAMETER.rawValue,
                context: "download stream URL"
            )
        }
        return url
    }

    public func cancelStreamReads() {
        let registrations = lock.withLock { streamRegistrations }
        registrations.forEach { $0.cancel() }
    }

    // MARK: - Options

    public func setOptionString(name: String, value: String) throws {
        try withHandle { handle in
            let status = name.withCString { cName in
                value.withCString { cVal in
                    mpv_set_option_string(handle, cName, cVal)
                }
            }
            if status < 0 {
                throw MpvError(code: status, context: "setOptionString(\(name), \(value))")
            }
        }
    }

    public func setOptionInt64(name: String, value: Int64) throws {
        try withHandle { handle in
            var val = value
            let status = name.withCString { cName in
                mpv_set_option(handle, cName, MPV_FORMAT_INT64, &val)
            }
            if status < 0 {
                throw MpvError(code: status, context: "setOptionInt64(\(name), \(value))")
            }
        }
    }

    // MARK: - Properties

    public func setPropertyString(name: String, value: String) throws {
        try withHandle { handle in
            let status = name.withCString { cName in
                value.withCString { cVal in
                    mpv_set_property_string(handle, cName, cVal)
                }
            }
            if status < 0 {
                throw MpvError(code: status, context: "setPropertyString(\(name), \(value))")
            }
        }
    }

    public func setPropertyFlag(name: String, value: Bool) throws {
        try withHandle { handle in
            var val: Int32 = value ? 1 : 0
            let status = name.withCString { cName in
                mpv_set_property(handle, cName, MPV_FORMAT_FLAG, &val)
            }
            if status < 0 {
                throw MpvError(code: status, context: "setPropertyFlag(\(name), \(value))")
            }
        }
    }

    public func setPropertyDouble(name: String, value: Double) throws {
        try withHandle { handle in
            var val = value
            let status = name.withCString { cName in
                mpv_set_property(handle, cName, MPV_FORMAT_DOUBLE, &val)
            }
            if status < 0 {
                throw MpvError(code: status, context: "setPropertyDouble(\(name), \(value))")
            }
        }
    }

    public func setPropertyInt64(name: String, value: Int64) throws {
        try withHandle { handle in
            var val = value
            let status = name.withCString { cName in
                mpv_set_property(handle, cName, MPV_FORMAT_INT64, &val)
            }
            if status < 0 {
                throw MpvError(code: status, context: "setPropertyInt64(\(name), \(value))")
            }
        }
    }

    public func getPropertyString(name: String) -> String? {
        withHandleNonThrowing { handle in
            name.withCString { cName -> String? in
                guard let cStr = mpv_get_property_string(handle, cName) else {
                    return nil
                }
                defer { mpv_free(cStr) }
                return String(cString: cStr)
            }
        }
    }

    public func getPropertyDouble(name: String) -> Double? {
        withHandleNonThrowing { handle in
            var value: Double = 0
            let status = name.withCString { cName in
                mpv_get_property(handle, cName, MPV_FORMAT_DOUBLE, &value)
            }
            return status >= 0 ? value : nil
        }
    }

    public func getPropertyFlag(name: String) -> Bool {
        var flag = false
        _ = withHandleNonThrowing { handle in
            var value: Int32 = 0
            let status = name.withCString { cName in
                mpv_get_property(handle, cName, MPV_FORMAT_FLAG, &value)
            }
            flag = status >= 0 && (value != 0)
        }
        return flag
    }

    public func getPropertyInt64(name: String) -> Int64? {
        withHandleNonThrowing { handle in
            var value: Int64 = 0
            let status = name.withCString { cName in
                mpv_get_property(handle, cName, MPV_FORMAT_INT64, &value)
            }
            return status >= 0 ? value : nil
        }
    }

    public func observeProperty(id: UInt64, name: String, format: MpvFormat) throws {
        try withHandle { handle in
            let status = name.withCString { cName in
                mpv_observe_property(handle, id, cName, format.cFormat)
            }
            if status < 0 {
                throw MpvError(code: status, context: "observeProperty(\(name))")
            }
        }
    }

    public func unobserveProperty(id: UInt64) throws {
        try withHandle { handle in
            let status = mpv_unobserve_property(handle, id)
            if status < 0 {
                throw MpvError(code: status, context: "unobserveProperty(\(id))")
            }
        }
    }

    // MARK: - Commands

    public func command(_ args: [String]) throws {
        try withHandle { handle in
            let allocated = args.map { strdup($0) }
            defer {
                for ptr in allocated {
                    free(ptr)
                }
            }
            var cStrings: [UnsafePointer<CChar>?] = allocated.map { ptr in
                ptr.map { UnsafePointer($0) }
            }
            cStrings.append(nil)

            let status = cStrings.withUnsafeMutableBufferPointer { buf in
                mpv_command(handle, buf.baseAddress)
            }
            if status < 0 {
                throw MpvError(code: status, context: "command(\(args.joined(separator: " ")))")
            }
        }
    }

    public func commandString(_ command: String) throws {
        try withHandle { handle in
            let status = command.withCString { cStr in
                mpv_command_string(handle, cStr)
            }
            if status < 0 {
                throw MpvError(code: status, context: "commandString(\(command))")
            }
        }
    }

    public func commandAsync(id: UInt64, _ args: [String]) throws {
        try withHandle { handle in
            let allocated = args.map { strdup($0) }
            defer {
                for ptr in allocated {
                    free(ptr)
                }
            }
            var cStrings: [UnsafePointer<CChar>?] = allocated.map { ptr in
                ptr.map { UnsafePointer($0) }
            }
            cStrings.append(nil)

            let status = cStrings.withUnsafeMutableBufferPointer { buf in
                mpv_command_async(handle, id, buf.baseAddress)
            }
            if status < 0 {
                let cmdStr = args.joined(separator: " ")
                throw MpvError(code: status, context: "commandAsync(\(cmdStr))")
            }
        }
    }

    // MARK: - Logging & Events

    public func requestLogMessages(minLevel: String) throws {
        try withHandle { handle in
            let status = minLevel.withCString { cLevel in
                mpv_request_log_messages(handle, cLevel)
            }
            if status < 0 {
                throw MpvError(code: status, context: "requestLogMessages(\(minLevel))")
            }
        }
    }

    public func wakeup() {
        withHandleNonThrowing { handle in
            mpv_wakeup(handle)
        }
    }

    public func waitEvent(timeout: Double) -> MpvEvent {
        let result = withHandleNonThrowing { handle -> MpvEvent? in
            guard let rawEvent = mpv_wait_event(handle, timeout) else {
                return MpvEvent(id: .none, payload: .none)
            }
            return MpvEventParser.parse(rawEvent: rawEvent)
        }
        return result ?? MpvEvent(id: .shutdown, payload: .shutdown)
    }
}
