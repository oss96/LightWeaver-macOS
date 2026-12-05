import Foundation

final class SyncPlayFixtureServer {
    let process: Process
    let directory: URL
    let baseURL: URL

    init(serverTimeOffset: TimeInterval = 0) throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let process = Process()
        self.process = process
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [
            "python3", "-u", "-c",
            """
            import importlib.util, sys, wave
            from pathlib import Path
            sys.path.insert(0, sys.argv[1])
            script = Path(sys.argv[1]) / "jellyfin-fixture.py"
            spec = importlib.util.spec_from_file_location("fixture", script)
            module = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(module)
            directory = Path(sys.argv[2])
            for name in ["full.mp4", "compact.mp4"]:
                with wave.open(str(directory / name), "wb") as output:
                    output.setnchannels(1)
                    output.setsampwidth(2)
                    output.setframerate(8000)
                    output.writeframes(bytes(45 * 8000 * 2))
            server = module.ThreadingHTTPServer(("127.0.0.1", 0), module.Handler)
            server.fixture = module.Fixture(directory, 2)
            server.fixture.syncplay.time_offset = float(sys.argv[3])
            server.fixture.controls["downloadDelay"] = 0
            print(server.server_port, flush=True)
            server.serve_forever()
            """,
            root.appendingPathComponent("Scripts").path,
            directory.path,
            String(serverTimeOffset),
        ]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.availableData
        guard let text = String(data: data, encoding: .utf8),
            let port = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)),
            let url = URL(string: "http://127.0.0.1:\(port)")
        else {
            process.terminate()
            throw URLError(.cannotConnectToHost)
        }
        baseURL = url
    }

    func stop() {
        if process.isRunning {
            process.terminate()
            process.waitUntilExit()
        }
        try? FileManager.default.removeItem(at: directory)
    }
}
