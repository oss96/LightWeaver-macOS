import Foundation
import Libmpv

public protocol MpvStreamReader: AnyObject, Sendable {
    var totalSize: Int64? { get }
    func read(upToCount count: Int) throws -> Data
    func seek(to offset: Int64) throws -> Int64
    func cancel()
    func close()
}

final class MpvStreamRegistration: @unchecked Sendable {
    private let lock = NSLock()
    private let factory: @Sendable () throws -> any MpvStreamReader
    private var readers: [ObjectIdentifier: any MpvStreamReader] = [:]
    private var cancelled = false

    init(factory: @escaping @Sendable () throws -> any MpvStreamReader) { self.factory = factory }

    func open() throws -> MpvStreamCookie {
        let reader = try factory()
        lock.lock()
        defer { lock.unlock() }
        if cancelled {
            reader.close()
            throw CocoaError(.userCancelled)
        }
        readers[ObjectIdentifier(reader)] = reader
        return MpvStreamCookie(reader: reader, registration: self)
    }

    func remove(_ reader: any MpvStreamReader) {
        lock.withLock { _ = readers.removeValue(forKey: ObjectIdentifier(reader)) }
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let active = Array(readers.values)
        lock.unlock()
        active.forEach { $0.cancel() }
    }
}

final class MpvStreamCookie: Sendable {
    let reader: any MpvStreamReader
    let registration: MpvStreamRegistration

    init(reader: any MpvStreamReader, registration: MpvStreamRegistration) {
        self.reader = reader
        self.registration = registration
    }
}

func openMpvStream(
    context: UnsafeMutableRawPointer?,
    uri: UnsafeMutablePointer<CChar>?,
    info: UnsafeMutablePointer<mpv_stream_cb_info>?
) -> Int32 {
    guard let context, let info else { return MPV_ERROR_LOADING_FAILED.rawValue }
    let registration = Unmanaged<MpvStreamRegistration>.fromOpaque(context).takeUnretainedValue()
    do {
        let cookie = try registration.open()
        info.pointee.cookie = Unmanaged.passRetained(cookie).toOpaque()
        info.pointee.read_fn = { context, buffer, size in
            guard let context, let buffer else { return -1 }
            let cookie = Unmanaged<MpvStreamCookie>.fromOpaque(context).takeUnretainedValue()
            do {
                let data = try cookie.reader.read(upToCount: Int(min(size, 1_048_576)))
                data.withUnsafeBytes { bytes in
                    if let source = bytes.baseAddress { memcpy(buffer, source, bytes.count) }
                }
                return Int64(data.count)
            } catch { return -1 }
        }
        info.pointee.seek_fn = { context, offset in
            guard let context else { return Int64(MPV_ERROR_GENERIC.rawValue) }
            let cookie = Unmanaged<MpvStreamCookie>.fromOpaque(context).takeUnretainedValue()
            return (try? cookie.reader.seek(to: offset)) ?? Int64(MPV_ERROR_GENERIC.rawValue)
        }
        info.pointee.size_fn = { context in
            guard let context else { return Int64(MPV_ERROR_UNSUPPORTED.rawValue) }
            let cookie = Unmanaged<MpvStreamCookie>.fromOpaque(context).takeUnretainedValue()
            return cookie.reader.totalSize ?? Int64(MPV_ERROR_UNSUPPORTED.rawValue)
        }
        info.pointee.cancel_fn = { context in
            guard let context else { return }
            Unmanaged<MpvStreamCookie>.fromOpaque(context).takeUnretainedValue().reader.cancel()
        }
        info.pointee.close_fn = { context in
            guard let context else { return }
            let cookie = Unmanaged<MpvStreamCookie>.fromOpaque(context).takeRetainedValue()
            cookie.reader.close()
            cookie.registration.remove(cookie.reader)
        }
        return 0
    } catch { return MPV_ERROR_LOADING_FAILED.rawValue }
}
