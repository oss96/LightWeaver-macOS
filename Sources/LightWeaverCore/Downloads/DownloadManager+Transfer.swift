import Foundation

extension DownloadManager {
    func runDownload(itemID: String) async {
        defer {
            activeTasks.removeValue(forKey: itemID)
            Task { await processQueue() }
        }
        guard var item = await store.item(id: itemID), item.status == .downloading else { return }

        do {
            try Task.checkCancellation()
            try DownloadResponse.ensureParentDirectoryExists(for: item.localFilePath)
            let existingOffset = DownloadFiles.partFileSize(atPath: item.partFilePath)
            let requestOffset = DownloadRepresentation.strongEntityTag(item.entityTag) == nil
                ? 0 : existingOffset
            let request = prepareRequest(for: item, offset: requestOffset)

            let (asyncBytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }

            try Task.checkCancellation()
            let alreadyComplete = try DownloadResponse.validate(http, offset: requestOffset)
            if alreadyComplete {
                try validateRepresentationLength(requestOffset, item: item)
                try await finalizeDownload(item: &item, totalBytes: requestOffset)
                return
            }

            let isPartial = (http.statusCode == 206)
            if !isPartial, existingOffset > 0 {
                invalidateProgressive(id: itemID, error: .restarted)
            }
            if isPartial,
                DownloadRepresentation.strongEntityTag(item.entityTag) == nil
                    || item.entityTag != http.value(forHTTPHeaderField: "ETag")
                    || item.lastModified != nil
                        && item.lastModified != http.value(forHTTPHeaderField: "Last-Modified") {
                invalidateProgressive(id: itemID, error: .restarted)
                throw URLError(.badServerResponse)
            }
            item.entityTag = http.value(forHTTPHeaderField: "ETag")
            item.lastModified = http.value(forHTTPHeaderField: "Last-Modified")
            progressiveStates[itemID]?.updateResponse(http)
            let totalBytes = DownloadResponse.totalBytes(
                http: http,
                existingOffset: requestOffset,
                isPartial: isPartial
            )
            if isPartial { try validateRepresentationLength(totalBytes, item: item) }
            item.totalBytes = totalBytes

            let handle = try DownloadFiles.prepareFileHandle(
                partPath: item.partFilePath,
                isPartial: isPartial,
                existingOffset: requestOffset
            )
            defer { try? handle.close() }

            let downloaded = try await pumpStream(
                asyncBytes: asyncBytes,
                fileHandle: handle,
                item: &item,
                initialOffset: isPartial ? requestOffset : 0
            )

            try Task.checkCancellation()
            guard totalBytes == 0 || downloaded == totalBytes else {
                throw URLError(.networkConnectionLost)
            }
            try await finalizeDownload(item: &item, totalBytes: downloaded)
        } catch {
            if Task.isCancelled { return }
            await recordFailure(error, itemID: itemID)
        }
    }

    /// Marks a running transfer failed, remembering when the server could not be reached.
    private func recordFailure(_ error: any Error, itemID: String) async {
        DownloadDiagnostics.failure(error)
        guard var current = await store.item(id: itemID), current.status == .downloading
        else { return }
        current.status = .failed
        current.errorMessage = error.localizedDescription
        if ServerReachability.isUnreachable(error) { networkInterrupted.insert(itemID) }
        await store.upsert(current)
        postStatusNotification(for: current)
    }

    private func validateRepresentationLength(_ length: Int64, item: DownloadItem) throws {
        guard item.totalBytes > 0, item.totalBytes != length else { return }
        invalidateProgressive(id: item.id, error: .restarted)
        throw URLError(.badServerResponse)
    }

    private func prepareRequest(for item: DownloadItem, offset: Int64) -> URLRequest {
        var request = URLRequest(url: item.remoteURL)
        request.timeoutInterval = 60
        if let auth = item.authHeader, !auth.isEmpty {
            request.setValue(auth, forHTTPHeaderField: "Authorization")
        }
        if offset > 0 {
            request.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range")
            let validator = DownloadRepresentation.strongEntityTag(item.entityTag)
            request.setValue(validator, forHTTPHeaderField: "If-Range")
        }
        return request
    }

    private func pumpStream(
        asyncBytes: URLSession.AsyncBytes,
        fileHandle: FileHandle,
        item: inout DownloadItem,
        initialOffset: Int64
    ) async throws -> Int64 {
        var downloaded = initialOffset
        item.bytesDownloaded = downloaded
        await store.upsert(item)
        progressiveStates[item.id]?.update(item)

        var buffer = Data()
        buffer.reserveCapacity(65536)
        var lastProgressTime = Date()

        for try await byte in asyncBytes {
            if Task.isCancelled {
                try? fileHandle.write(contentsOf: buffer)
                throw CancellationError()
            }
            buffer.append(byte)
            if buffer.count >= 65536 {
                try fileHandle.write(contentsOf: buffer)
                downloaded += Int64(buffer.count)
                buffer.removeAll(keepingCapacity: true)
                var progress = item
                progress.bytesDownloaded = downloaded
                progressiveStates[item.id]?.update(progress)

                let now = Date()
                if now.timeIntervalSince(lastProgressTime) >= 0.25 {
                    lastProgressTime = now
                    if var current = await store.item(id: item.id), current.status == .downloading {
                        current.bytesDownloaded = downloaded
                        await store.upsert(current)
                        postProgressNotification(for: current)
                    }
                }
            }
        }

        if !buffer.isEmpty {
            try fileHandle.write(contentsOf: buffer)
            downloaded += Int64(buffer.count)
        }
        return downloaded
    }

    private func finalizeDownload(item: inout DownloadItem, totalBytes: Int64) async throws {
        try Task.checkCancellation()
        let partURL = URL(fileURLWithPath: item.partFilePath)
        let destURL = URL(fileURLWithPath: item.localFilePath)

        if fileManager.fileExists(atPath: destURL.path) {
            _ = try fileManager.replaceItemAt(destURL, withItemAt: partURL)
        } else {
            try fileManager.moveItem(at: partURL, to: destURL)
        }

        item.bytesDownloaded = totalBytes
        item.totalBytes = totalBytes
        item.status = .completed
        item.completedAt = Date()
        item.errorMessage = nil
        let finished = item
        await store.upsert(finished)
        postStatusNotification(for: finished)
    }

}
