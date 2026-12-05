import Foundation
import MpvCore

final class CoalescingBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var pendingPos: Double = 0
    private var isPosDispatchQueued = false

    private var pendingOsdMt: Int = 0
    private var pendingOsdMb: Int = 0
    private var pendingOsdHeight: Int = 0
    private var isOsdDispatchQueued = false

    private var _loadGeneration: Int = 0
    private var _isDisposed: Bool = false

    var isDisposed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _isDisposed
    }

    func markDisposed() {
        lock.lock()
        defer { lock.unlock() }
        _isDisposed = true
    }

    var currentLoadGeneration: Int {
        lock.lock()
        defer { lock.unlock() }
        return _loadGeneration
    }

    func incrementLoadGeneration() -> Int {
        lock.lock()
        defer { lock.unlock() }
        _loadGeneration += 1
        return _loadGeneration
    }

    func recordPosition(_ pos: Double) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        pendingPos = pos
        if isPosDispatchQueued { return false }
        isPosDispatchQueued = true
        return true
    }

    func extractPosition() -> Double {
        lock.lock()
        defer { lock.unlock() }
        isPosDispatchQueued = false
        return pendingPos
    }

    func recordOsdGeometry(marginTop: Int?, marginBottom: Int?, height: Int?) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if let marginTop { pendingOsdMt = marginTop }
        if let marginBottom { pendingOsdMb = marginBottom }
        if let height { pendingOsdHeight = height }
        if isOsdDispatchQueued { return false }
        isOsdDispatchQueued = true
        return true
    }

    func extractOsdGeometry() -> OsdGeometry {
        lock.lock()
        defer { lock.unlock() }
        isOsdDispatchQueued = false
        return OsdGeometry(
            marginTop: pendingOsdMt,
            marginBottom: pendingOsdMb,
            height: pendingOsdHeight
        )
    }
}
