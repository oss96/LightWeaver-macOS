import AppKit
import XCTest

struct DownloadVerificationRecord: Decodable {
    let id: String
    let bytesDownloaded: Int64
    let totalBytes: Int64
    let status: String
    let localFilePath: String
}

@MainActor
final class DownloadVerificationFixture {
    let mediaDirectory: URL
    private let process = Process()
    private let outputURL: URL
    private var output: FileHandle?
    private(set) var url: URL?

    init(storage: URL) {
        mediaDirectory = storage.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("media", isDirectory: true)
        outputURL = storage.appendingPathComponent("download-fixture.log")
    }

    func start() async throws {
        try FileManager.default.createDirectory(
            at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        FileManager.default.createFile(atPath: outputURL.path, contents: nil)
        output = try FileHandle(forWritingTo: outputURL)
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = [
            repository.appendingPathComponent("Scripts/jellyfin-fixture.py").path,
            "--port", "0", "--directory", mediaDirectory.path,
        ]
        process.environment = ProcessInfo.processInfo.environment.merging(
            ["PYTHONDONTWRITEBYTECODE": "1"], uniquingKeysWith: { _, value in value }
        )
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline, process.isRunning {
            let text = try String(contentsOf: outputURL, encoding: .utf8)
            if let line = text.split(separator: "\n").last(where: {
                $0.hasPrefix("Jellyfin fixture ready at ")
            }), let candidate = URL(string: String(line.dropFirst(26))),
               candidate.host == "127.0.0.1", candidate.port != nil {
                url = candidate
                return
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        stop()
        throw UIVerificationError.timedOut("Download fixture startup")
    }

    func stop() {
        if process.isRunning { process.terminate() }
        try? output?.close()
        output = nil
    }

    func stopAndWait() async throws {
        stop()
        let deadline = Date().addingTimeInterval(5)
        while process.isRunning, Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertFalse(process.isRunning, "The owned fixture must stop before offline playback")
        guard !process.isRunning else {
            throw UIVerificationError.timedOut("Download fixture termination")
        }
    }
}

@MainActor
extension DownloadFlowTests {
    func savedDownloads() throws -> [DownloadVerificationRecord] {
        let index = storage.appendingPathComponent("support/downloads/index.json")
        guard FileManager.default.fileExists(atPath: index.path) else { return [] }
        return try JSONDecoder().decode(
            [DownloadVerificationRecord].self, from: Data(contentsOf: index)
        )
    }

    func waitForDownload(
        timeout: TimeInterval = 20,
        matching predicate: (DownloadVerificationRecord) -> Bool
    ) async throws -> DownloadVerificationRecord {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let record = try savedDownloads().first(where: predicate) { return record }
            try await Task.sleep(for: .milliseconds(100))
        }
        attachScreenshot("Download state timeout")
        throw UIVerificationError.timedOut("Download state")
    }

    var downloadPlayerWindow: XCUIElement {
        app.windows.matching(identifier: "player.window").firstMatch
    }

    func revealDownloadTransport() throws {
        let window = downloadPlayerWindow
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.4)).hover()
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.4)).hover()
        try waitForHittable("player.transport.playPause")
    }

    func seekDownload(fraction: CGFloat) throws {
        try revealDownloadTransport()
        let scrubber = element("player.transport.scrubBar")
        XCTAssertTrue(scrubber.waitForExistence(timeout: 10))
        scrubber.coordinate(withNormalizedOffset: CGVector(dx: fraction, dy: 0.5)).click()
    }

    func downloadVideoSamples() throws -> [Int] {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            data: downloadPlayerWindow.screenshot().pngRepresentation
        ))
        guard bitmap.pixelsWide > 100, bitmap.pixelsHigh > 100 else {
            throw UIVerificationError.invalidScreenshot
        }
        var samples: [Int] = []
        for row in 20...70 {
            for column in 10...90 {
                let color = try XCTUnwrap(bitmap.colorAt(
                    x: bitmap.pixelsWide * column / 100,
                    y: bitmap.pixelsHigh * row / 100
                )?.usingColorSpace(.deviceRGB))
                samples.append(
                    Int(color.redComponent * 31) * 1024
                        + Int(color.greenComponent * 31) * 32 + Int(color.blueComponent * 31)
                )
            }
        }
        XCTAssertGreaterThan(Set(samples).count, 8, "Download playback must show decoded video")
        return samples
    }

    func verifyDownloadPictureChanges() async throws {
        try revealDownloadTransport()
        try await Task.sleep(for: .seconds(1))
        let first = try downloadVideoSamples()
        try await waitForDownloadPictureChange(from: first)
    }

    func waitForDownloadPictureChange(from first: [Int]) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(15))
        while ContinuousClock.now < deadline {
            try await Task.sleep(for: .seconds(1))
            let current = try downloadVideoSamples()
            if zip(first, current).filter({ $0 != $1 }).count > 5 { return }
        }
        attachScreenshot("Downloaded picture did not change")
        let attachment = XCTAttachment(
            data: try await request(path: "/__requests"), uniformTypeIdentifier: "public.json"
        )
        attachment.name = "Download request journal at frozen picture"
        attachment.lifetime = .keepAlways
        add(attachment)
        try require(false, "Downloaded media playback must change decoded picture pixels")
    }

    func closeDownloadPlayer() throws {
        app.activate()
        let window = downloadPlayerWindow
        window.click()
        window.typeKey("w", modifierFlags: .command)
        try waitForDisappearance("player.transport.playPause")
    }
}
