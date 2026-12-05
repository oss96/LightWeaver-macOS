import Foundation

enum ProgressiveRangeResult {
    case bytes(Data)
    case unsupported
}

final class ProgressiveRangeRequest: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let condition = NSCondition()
    private let expected: ClosedRange<Int64>
    private let total: Int64
    private let entityTag: String?
    private let lastModified: String?
    private var buffer = Data()
    private var outcome: Result<ProgressiveRangeResult, ProgressiveDownloadError>?
    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var cancelled = false

    init(range: ClosedRange<Int64>, total: Int64, entityTag: String?, lastModified: String?) {
        expected = range
        self.total = total
        self.entityTag = entityTag
        self.lastModified = lastModified
    }

    func run(url: URL, authorization: String?, configuration: URLSessionConfiguration) throws
        -> ProgressiveRangeResult {
        guard let validator = DownloadRepresentation.strongEntityTag(entityTag) else {
            throw ProgressiveDownloadError.invalidRange
        }
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        request.setValue(
            "bytes=\(expected.lowerBound)-\(expected.upperBound)",
            forHTTPHeaderField: "Range"
        )
        request.setValue(validator, forHTTPHeaderField: "If-Range")
        let task = session.dataTask(with: request)
        condition.lock()
        self.session = session
        self.task = task
        let shouldCancel = cancelled
        condition.unlock()
        if shouldCancel { cancel() } else { task.resume() }
        condition.lock()
        while outcome == nil { condition.wait() }
        let result = outcome ?? .failure(.cancelled)
        self.session = nil
        self.task = nil
        condition.unlock()
        return try result.get()
    }

    func cancel() {
        condition.lock()
        cancelled = true
        if outcome == nil { outcome = .failure(.cancelled) }
        let task = task
        condition.broadcast()
        condition.unlock()
        task?.cancel()
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        if let http = response as? HTTPURLResponse, http.statusCode == 200 {
            finish(.success(.unsupported))
            completionHandler(.cancel)
            return
        }
        guard let http = response as? HTTPURLResponse, accepts(http) else {
            finish(.failure(.invalidRange))
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        condition.lock()
        guard outcome == nil else {
            condition.unlock()
            return
        }
        let length = Int(expected.upperBound - expected.lowerBound + 1)
        if data.count > length - buffer.count {
            outcome = .failure(.invalidRange)
            condition.broadcast()
            condition.unlock()
            dataTask.cancel()
            return
        }
        buffer.append(data)
        condition.unlock()
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: (any Error)?
    ) {
        condition.lock()
        defer { condition.unlock() }
        guard outcome == nil else { return }
        let length = Int(expected.upperBound - expected.lowerBound + 1)
        let complete = error == nil && buffer.count == length
        outcome = complete ? .success(.bytes(buffer)) : .failure(.invalidRange)
        condition.broadcast()
    }

    private func accepts(_ response: HTTPURLResponse) -> Bool {
        guard response.statusCode == 206,
            response.value(forHTTPHeaderField: "Content-Range")
                == "bytes \(expected.lowerBound)-\(expected.upperBound)/\(total)"
        else { return false }
        if let entityTag, response.value(forHTTPHeaderField: "ETag") != entityTag { return false }
        if let lastModified, response.value(forHTTPHeaderField: "Last-Modified") != lastModified {
            return false
        }
        if let length = response.value(forHTTPHeaderField: "Content-Length"),
            Int64(length) != expected.upperBound - expected.lowerBound + 1 {
            return false
        }
        return true
    }

    private func finish(_ result: Result<ProgressiveRangeResult, ProgressiveDownloadError>) {
        condition.lock()
        if outcome == nil { outcome = result }
        condition.broadcast()
        condition.unlock()
    }
}
