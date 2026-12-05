import Foundation
import LightWeaverCore
import LightWeaverPlayer
import MpvCore
import Testing
import os

private final class DecodeRangeProtocol: URLProtocol, @unchecked Sendable {
    static let media = OSAllocatedUnfairLock(initialState: Data())
    static let requests = OSAllocatedUnfairLock(initialState: [ClosedRange<Int>]())
    static let chunkDelay = OSAllocatedUnfairLock(initialState: TimeInterval(0))
    private let stopped = OSAllocatedUnfairLock(initialState: false)
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let header = request.value(forHTTPHeaderField: "Range") else {
            return
        }
        let bounds = header.dropFirst(6).split(separator: "-").compactMap { Int($0) }
        guard bounds.count == 2 else { return }
        let range = bounds[0]...bounds[1]
        Self.requests.withLock { $0.append(range) }
        let data = Self.media.withLock { $0 }
        let response = HTTPURLResponse(
            url: url,
            statusCode: 206,
            httpVersion: nil,
            headerFields: [
                "Content-Range": "bytes \(range.lowerBound)-\(range.upperBound)/\(data.count)",
                "Content-Length": "\(range.count)", "ETag": "\"decode-fixture\"",
            ]
        )
        if let response {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        }
        var offset = range.lowerBound
        while offset <= range.upperBound {
            guard !stopped.withLock({ $0 }) else { return }
            if offset > range.lowerBound {
                let deadline = Date().addingTimeInterval(Self.chunkDelay.withLock { $0 })
                while Date() < deadline {
                    guard !stopped.withLock({ $0 }) else { return }
                    Thread.sleep(forTimeInterval: 0.01)
                }
            }
            let end = min(offset + 65536, range.upperBound + 1)
            client?.urlProtocol(self, didLoad: data.subdata(in: offset..<end))
            offset = end
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() { stopped.withLock { $0 = true } }
}

@Suite("Vendored progressive download decoding", .serialized) struct ProgressiveDecodeTests {
    private func generate(at url: URL, fastStart: Bool) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
        process.arguments =
            [
                "-v", "error", "-y", "-f", "lavfi", "-i", "testsrc2=size=320x180:rate=10", "-t",
                "20", "-c:v", "libx264", "-preset", "ultrafast", "-b:v", "1M", "-g", "10",
                "-pix_fmt", "yuv420p",
            ] + (fastStart ? ["-movflags", "+faststart"] : []) + [url.path]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        return try Data(contentsOf: url)
    }

    private func referenceFrame(at url: URL, seconds: Double) throws -> Data {
        let client = try MpvClient.create()
        defer { client.terminateDestroy() }
        for (name, value) in [
            ("vo", "libmpv"), ("ao", "null"), ("hwdec", "no"), ("osd-level", "0"),
            ("pause", "yes"), ("start", "\(seconds)"),
        ] {
            try client.setOptionString(name: name, value: value)
        }
        try client.initialize()
        let renderer = try client.makeSoftwareRenderer()
        defer { renderer.close() }
        try client.command(["loadfile", url.path])
        var frame: Data?
        let decoded = waitFor(
            {
                if let next = try? renderer.nextFrame(), Set(next).count > 32 { frame = next }
                return frame != nil && (client.getPropertyDouble(name: "time-pos") ?? 0) >= seconds
            }, client: client)
        try #require(decoded)
        return try #require(frame)
    }

    private func waitFor(_ condition: () -> Bool, client: MpvClient, timeout: TimeInterval = 8)
        -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            let event = client.waitEvent(timeout: 0.02)
            if case .logMessage(let message) = event.payload {
                FileHandle.standardError.write(Data("progressive decode: \(message.text)".utf8))
            }
        }
        return condition()
    }

    private func chapteredMedia(at url: URL) throws -> Data {
        let chapters = url.deletingLastPathComponent().appendingPathComponent("chapters.txt")
        try """
        ;FFMETADATA1
        [CHAPTER]
        TIMEBASE=1/1000
        START=0
        END=10000
        title=First
        [CHAPTER]
        TIMEBASE=1/1000
        START=10000
        END=20000
        title=Second
        """.write(to: chapters, atomically: true, encoding: .utf8)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
        process.arguments = [
            "-v", "error", "-y", "-f", "lavfi", "-i", "testsrc2=size=320x180:rate=10",
            "-f", "lavfi", "-i", "sine=sample_rate=48000", "-i", chapters.path,
            "-t", "20", "-map", "0:v", "-map", "1:a", "-map_chapters", "2",
            "-c:v", "libx264", "-preset", "ultrafast", "-b:v", "2M", "-minrate", "2M",
            "-maxrate", "2M", "-bufsize", "2M", "-x264-params", "nal-hrd=cbr:filler=1",
            "-g", "10", "-pix_fmt", "yuv420p", "-c:a", "aac", "-movflags", "+faststart",
            url.path,
        ]
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
        return try Data(contentsOf: url)
    }

    @Test(
        "A paused seek skips slow intervening bytes in chaptered MP4",
        arguments: ["no", "auto", "yes"]
    )
    func slowChapteredSeek(cache: String) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString
        )
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let full = directory.appendingPathComponent("source.mp4")
        let data = try chapteredMedia(at: full)
        DecodeRangeProtocol.media.withLock { $0 = data }
        DecodeRangeProtocol.requests.withLock { $0 = [] }
        DecodeRangeProtocol.chunkDelay.withLock { $0 = 0.2 }
        defer { DecodeRangeProtocol.chunkDelay.withLock { $0 = 0 } }
        var item = DownloadItem(
            itemID: "movie",
            title: "Movie",
            remoteURL: try #require(URL(string: "https://decode.invalid/media")),
            ownerScope: "owner",
            localFilePath: directory.appendingPathComponent("download.mp4").path,
            bytesDownloaded: 262144,
            totalBytes: Int64(data.count),
            status: .paused
        )
        item.entityTag = "\"decode-fixture\""
        try data.prefix(Int(item.bytesDownloaded)).write(
            to: URL(fileURLWithPath: item.partFilePath)
        )
        let state = ProgressiveDownloadState(item: item)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DecodeRangeProtocol.self]
        let source = ProgressiveDownloadSource(
            state: state,
            remoteURL: item.remoteURL,
            authorization: "token",
            configuration: configuration
        )
        let client = try MpvClient.create()
        defer {
            state.invalidate()
            client.terminateDestroy()
        }
        for (name, value) in [
            ("vo", "libmpv"), ("ao", "null"), ("hwdec", "no"), ("osd-level", "0"),
            ("cache", cache), ("cache-secs", "3600"), ("pause", "yes"), ("idle", "yes"),
        ] {
            try client.setOptionString(name: name, value: value)
        }
        try client.initialize()
        let renderer = try client.makeSoftwareRenderer()
        defer { renderer.close() }
        let stream = try client.registerStream { try source.makeReader() }
        try client.command(["loadfile", stream.absoluteString])
        var frame: Data?
        try #require(
            waitFor(
                {
                    if let next = try? renderer.nextFrame(), Set(next).count > 32 { frame = next }
                    return frame != nil
                }, client: client))
        let initial = try #require(frame)
        let reference = try referenceFrame(at: full, seconds: 15)
        try #require(initial != reference)
        try client.setPropertyDouble(name: "time-pos", value: 15)
        #expect(
            waitFor(
                {
                    if let next = try? renderer.nextFrame() { frame = next }
                    return frame == reference
                }, client: client))
        #expect(client.getPropertyFlag(name: "pause") == true)
        #expect(
            DecodeRangeProtocol.requests.withLock {
                $0.contains { $0.lowerBound > data.count / 2 }
                    && $0.allSatisfy { $0.count <= 1_048_576 }
            })
    }

    @Test(
        "Partial MP4s render paused seeks with and without demux caching and survive completion",
        arguments: [false, true]
    ) func decode(cacheEnabled: Bool) throws {
        for fastStart in [true, false] {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
                UUID().uuidString
            )
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
            defer { try? FileManager.default.removeItem(at: directory) }
            let full = directory.appendingPathComponent("source.mp4")
            let data = try generate(at: full, fastStart: fastStart)
            DecodeRangeProtocol.media.withLock { $0 = data }
            DecodeRangeProtocol.requests.withLock { $0 = [] }
            DecodeRangeProtocol.chunkDelay.withLock { $0 = 0 }
            var item = DownloadItem(
                itemID: "movie",
                title: "Movie",
                remoteURL: try #require(URL(string: "https://decode.invalid/media")),
                ownerScope: "owner",
                localFilePath: directory.appendingPathComponent("download.mp4").path,
                bytesDownloaded: 262144,
                totalBytes: Int64(data.count),
                status: .paused
            )
            item.entityTag = "\"decode-fixture\""
            try data.prefix(Int(item.bytesDownloaded)).write(
                to: URL(fileURLWithPath: item.partFilePath)
            )
            let state = ProgressiveDownloadState(item: item)
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [DecodeRangeProtocol.self]
            let source = ProgressiveDownloadSource(
                state: state,
                remoteURL: item.remoteURL,
                authorization: "token",
                configuration: configuration
            )
            let client = try MpvClient.create()
            defer {
                state.invalidate()
                client.terminateDestroy()
            }
            try client.setOptionString(name: "vo", value: "libmpv")
            try client.setOptionString(name: "ao", value: "null")
            try client.setOptionString(name: "cache", value: cacheEnabled ? "yes" : "no")
            try client.setOptionString(name: "osd-level", value: "0")
            try client.setOptionString(name: "hwdec", value: "no")
            try client.setOptionString(name: "idle", value: "yes")
            try client.initialize()
            try client.requestLogMessages(minLevel: "warn")
            let renderer = try client.makeSoftwareRenderer()
            defer { renderer.close() }
            var frames: [Data] = []
            func render() -> Bool {
                if let frame = try? renderer.nextFrame(), frame != frames.last {
                    frames.append(frame)
                }
                return frames.contains { Set($0).count > 32 }
            }
            let readers = OSAllocatedUnfairLock(initialState: [ProgressiveDownloadReader]())
            let url = try client.registerStream {
                let reader = try source.makeReader()
                readers.withLock { $0.append(reader) }
                return reader
            }
            try client.command(["loadfile", url.absoluteString])
            #expect(waitFor({ render() }, client: client))
            #expect(readers.withLock { $0.reduce(0) { $0 + $1.localBytesRead } } > 0)
            if !fastStart { #expect(!DecodeRangeProtocol.requests.withLock { $0 }.isEmpty) }
            try client.setPropertyFlag(name: "pause", value: true)
            let time = client.getPropertyDouble(name: "time-pos") ?? -1
            Thread.sleep(forTimeInterval: 0.1)
            #expect(abs((client.getPropertyDouble(name: "time-pos") ?? -2) - time) < 0.15)
            let beforeSeek = frames.count
            let reference = try referenceFrame(at: full, seconds: 15)
            try client.setPropertyDouble(name: "time-pos", value: 15)
            #expect(
                waitFor(
                    {
                        _ = render()
                        return frames.count > beforeSeek
                            && frames.last == reference
                    }, client: client)
            )
            #expect(
                DecodeRangeProtocol.requests.withLock { $0.allSatisfy { $0.count <= 1_048_576 } }
            )
            #expect(client.getPropertyFlag(name: "pause") == true)
            try client.setPropertyFlag(name: "pause", value: false)
            let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: item.partFilePath))
            try handle.seekToEnd()
            try handle.write(contentsOf: data.dropFirst(Int(item.bytesDownloaded)))
            try handle.close()
            try FileManager.default.moveItem(atPath: item.partFilePath, toPath: item.localFilePath)
            item.bytesDownloaded = Int64(data.count)
            item.status = .completed
            state.update(item)
            let count = frames.count
            let requestCount = DecodeRangeProtocol.requests.withLock { $0.count }
            try client.command(["seek", "2", "absolute+exact"])
            #expect(
                waitFor(
                    {
                        _ = render()
                        return frames.count > count + 1
                    },
                    client: client
                )
            )
            #expect(DecodeRangeProtocol.requests.withLock { $0.count } == requestCount)
            if !cacheEnabled {
                #expect(readers.withLock { $0.reduce(0) { $0 + $1.localBytesRead } } > 262144)
            }
            #expect(frames.contains { Set($0).count > 32 })
            let before = Date()
            state.invalidate()
            renderer.close()
            client.terminateDestroy()
            #expect(Date().timeIntervalSince(before) < 2)
        }
    }
}
