import Foundation

enum DownloadFiles {
    static func partFileSize(atPath path: String) -> Int64 {
        let fileManager = FileManager()
        guard fileManager.fileExists(atPath: path) else { return 0 }
        let attrs = try? fileManager.attributesOfItem(atPath: path)
        return (attrs?[.size] as? Int64) ?? 0
    }

    static func prepareFileHandle(
        partPath: String,
        isPartial: Bool,
        existingOffset: Int64
    ) throws -> FileHandle {
        let fileManager = FileManager()
        if !isPartial && existingOffset > 0 {
            try? fileManager.removeItem(atPath: partPath)
        }
        if !fileManager.fileExists(atPath: partPath) {
            fileManager.createFile(atPath: partPath, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: partPath))
        if isPartial && existingOffset > 0 {
            try handle.seekToEnd()
        } else {
            try handle.truncate(atOffset: 0)
        }
        return handle
    }

}
