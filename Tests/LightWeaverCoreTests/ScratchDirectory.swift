import Foundation

struct ScratchDirectory {
    let url: URL

    var settingsURL: URL {
        url.appendingPathComponent("settings.json")
    }

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("lw-settings-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func setPermissions(_ mode: Int, at target: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: target.path)
    }

    func remove() {
        try? setPermissions(0o700, at: url)
        try? setPermissions(0o600, at: settingsURL)
        try? FileManager.default.removeItem(at: url)
    }
}
