import Foundation

public final class ProgressiveDownloadReader: @unchecked Sendable {
    public let state: ProgressiveDownloadState
    private let remoteURL: URL
    private let authorization: String?
    private let configuration: URLSessionConfiguration
    private let ioLock = NSLock()
    private let metricsLock = NSLock()
    private let cancellationLock = NSLock()
    private var cancelled = false
    private var request: ProgressiveRangeRequest?
    private var position: Int64 = 0
    private var file: FileHandle?
    private var rangeCache = Data()
    private var rangeOffset: Int64 = 0
    private var supportsRangeReads = true
    private var localReadCount: Int64 = 0
    private var rangeReadCount: Int64 = 0
    private var invalidationHandler: UUID?

    public init(
        state: ProgressiveDownloadState,
        remoteURL: URL,
        authorization: String?,
        configuration: URLSessionConfiguration = .ephemeral
    ) {
        self.state = state
        self.remoteURL = remoteURL
        self.authorization = authorization
        self.configuration = configuration.copy() as? URLSessionConfiguration ?? .ephemeral
        invalidationHandler = state.onInvalidation { [weak self] in self?.cancel() }
    }

    deinit {
        if let invalidationHandler { state.removeInvalidationHandler(invalidationHandler) }
        try? file?.close()
    }

    public var localBytesRead: Int64 { metricsLock.withLock { localReadCount } }
    public var rangeBytesRead: Int64 { metricsLock.withLock { rangeReadCount } }

    public var totalSize: Int64? {
        let snapshot = state.snapshot()
        if snapshot.total > 0 { return snapshot.total }
        return snapshot.status == .completed ? snapshot.available : nil
    }

    public func read(upToCount count: Int) throws -> Data {
        ioLock.lock()
        defer { ioLock.unlock() }
        let limit = min(1_048_576, max(0, count))
        if limit == 0 { return Data() }
        while true {
            let snapshot = state.snapshot()
            if let error = snapshot.error { throw error }
            if isCancelled { throw ProgressiveDownloadError.cancelled }
            if snapshot.total > 0, position >= snapshot.total { return Data() }
            if let data = try readAvailable(snapshot, limit: limit) { return data }
            if snapshot.status == .completed { return Data() }
            if position >= rangeOffset, position - rangeOffset < Int64(rangeCache.count) {
                let start = Int(position - rangeOffset)
                let length = min(limit, rangeCache.count - start)
                position += Int64(length)
                metricsLock.withLock { rangeReadCount += Int64(length) }
                return rangeCache.subdata(in: start..<start + length)
            }
            if supportsRangeReads, snapshot.total > 0, acceptsRangeReads,
                DownloadRepresentation.strongEntityTag(snapshot.entityTag) != nil {
                try loadRange(snapshot)
                continue
            }
            state.waitForChange(after: snapshot.revision) { self.isCancelled }
        }
    }

    private func readAvailable(_ snapshot: ProgressiveDownloadState.Snapshot, limit: Int) throws
        -> Data? {
        guard position < snapshot.available else { return nil }
        do { return try readLocal(snapshot, limit: limit) } catch {
            if state.snapshot().revision != snapshot.revision { return nil }
            throw ProgressiveDownloadError.unavailable
        }
    }

    private func readLocal(
        _ snapshot: ProgressiveDownloadState.Snapshot,
        limit: Int
    ) throws -> Data {
        let length = Int(min(Int64(limit), snapshot.available - position))
        if file == nil {
            do {
                file = try FileHandle(forReadingFrom: URL(fileURLWithPath: snapshot.path))
            } catch {
                file = try FileHandle(forReadingFrom: URL(fileURLWithPath: snapshot.completedPath))
            }
        }
        try file?.seek(toOffset: UInt64(position))
        let data = try file?.read(upToCount: length) ?? Data()
        guard !data.isEmpty else { throw ProgressiveDownloadError.unavailable }
        position += Int64(data.count)
        metricsLock.withLock { localReadCount += Int64(data.count) }
        return data
    }

    public func seek(to offset: Int64) throws -> Int64 {
        ioLock.lock()
        defer { ioLock.unlock() }
        let snapshot = state.snapshot()
        if let error = snapshot.error { throw error }
        guard !isCancelled, offset >= 0, snapshot.total <= 0 || offset <= snapshot.total else {
            throw ProgressiveDownloadError.unavailable
        }
        position = offset
        return offset
    }

    public func cancel() {
        cancellationLock.lock()
        cancelled = true
        let request = request
        cancellationLock.unlock()
        request?.cancel()
        state.wakeReaders()
    }

    public func close() {
        cancel()
        ioLock.lock()
        try? file?.close()
        file = nil
        ioLock.unlock()
        if let invalidationHandler { state.removeInvalidationHandler(invalidationHandler) }
    }

    private var isCancelled: Bool { cancellationLock.withLock { cancelled } }

    private var acceptsRangeReads: Bool {
        let query = URLComponents(url: remoteURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return !query.contains { $0.name.lowercased() == "static" && $0.value == "false" }
    }

    private func loadRange(_ snapshot: ProgressiveDownloadState.Snapshot) throws {
        let length = min(Int64(1_048_576), snapshot.total - position)
        let range = position...position + length - 1
        let request = ProgressiveRangeRequest(
            range: range,
            total: snapshot.total,
            entityTag: snapshot.entityTag,
            lastModified: snapshot.lastModified
        )
        cancellationLock.lock()
        self.request = request
        let shouldCancel = cancelled
        cancellationLock.unlock()
        defer { cancellationLock.withLock { self.request = nil } }
        if shouldCancel { throw ProgressiveDownloadError.cancelled }
        let result = try request.run(
            url: remoteURL,
            authorization: authorization,
            configuration: configuration
        )
        if isCancelled { throw ProgressiveDownloadError.cancelled }
        switch result {
        case .bytes(let data):
            rangeOffset = position
            rangeCache = data
        case .unsupported:
            supportsRangeReads = false
        }
    }
}
